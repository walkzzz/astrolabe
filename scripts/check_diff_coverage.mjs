#!/usr/bin/env node
// check_diff_coverage.mjs — 变更覆盖率（Diff Coverage）门禁
//
// 为什么不用全量覆盖率做门禁：全量覆盖率会被历史低覆盖文件稀释，
// 也无法回答"这次改动有没有被测到"。变更覆盖率只看本次新增/修改的可执行行。
//
// 流程：
//   1. git diff 取本次改动的 .mbt（排除测试文件）与新增行号
//   2. 生成/复用 coveralls 报告（行级命中信息）
//   3. 对每个改动文件，取"新增行 ∩ 可执行行"，算命中比例
//
// 用法：
//   node scripts/check_diff_coverage.mjs                 # 对比 origin/main（含工作区未提交）
//   node scripts/check_diff_coverage.mjs --base HEAD~3
//   node scripts/check_diff_coverage.mjs --refresh       # 强制重跑覆盖率采集
//   node scripts/check_diff_coverage.mjs --threshold 80
//
// 退出码：0 达标；1 未达标或有执行错误

import {
  readFileSync,
  writeFileSync,
  existsSync,
  mkdirSync,
  rmSync,
  statSync,
  readdirSync,
} from 'node:fs';
import { execSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { join, dirname } from 'node:path';

const ROOT = fileURLToPath(new URL('..', import.meta.url));
const args = process.argv.slice(2);
const flag = (name, fallback) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : fallback;
};
const threshold = Number(flag('--threshold', '80'));
const refresh = args.includes('--refresh');
const asJson = args.includes('--json');

const run = (cmd) => execSync(cmd, { cwd: ROOT, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
const tryRun = (cmd) => {
  try {
    return run(cmd);
  } catch {
    return '';
  }
};

// ---- 1. 选 base ----
let base = flag('--base', '');
if (!base) {
  base = tryRun('git rev-parse --verify origin/main').trim() ? 'origin/main' : 'HEAD';
}
const diffSpec = base === 'HEAD' ? '' : base;
const diff = tryRun(`git diff -U0 ${diffSpec} -- .`);

const normalize = (p) => p.replace(/\\/g, '/');
const isTest = (p) => /_wbtest\.mbt$|_test\.mbt$/.test(p);
const skipDir = (p) => /^(benchmarks|playground|proof|cmd)\//.test(p);

// 解析 unified diff：记录每个文件的新增行号
const changed = new Map(); // file -> Set<line>
let current = null;
for (const line of diff.split(/\r?\n/)) {
  if (line.startsWith('+++ b/')) {
    current = normalize(line.slice(6));
    if (isTest(current) || skipDir(current) || !current.endsWith('.mbt')) {
      current = null;
      continue;
    }
    if (!changed.has(current)) changed.set(current, new Set());
    continue;
  }
  if (!current) continue;
  const m = line.match(/^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@/);
  if (m) {
    const start = Number(m[1]);
    const count = m[2] === undefined ? 1 : Number(m[2]);
    for (let i = 0; i < count; i++) changed.get(current).add(start + i);
    continue;
  }
  if (line.startsWith('--- ')) current = current; // keep
}

// ---- 2. 覆盖率数据 ----
// 复用旧报告会给出假结论：2026-12-09 那次因为 .cov/coveralls.json 是两天前的，
// 报告里显示 80%（4/5），刷新后其实是 100%（22/22）。所以报告比任何 .mbt 旧就重采。
const covPath = join(ROOT, '.cov/coveralls.json');
const newestSourceMtime = (() => {
  let newest = 0;
  const skip = new Set(['.git', '.cov', '.moon', 'target', 'node_modules', '_build']);
  const walk = (dir) => {
    let entries;
    try {
      entries = readdirSync(dir, { withFileTypes: true });
    } catch {
      return;
    }
    for (const e of entries) {
      if (skip.has(e.name)) continue;
      const p = join(dir, e.name);
      if (e.isDirectory()) {
        walk(p);
      } else if (e.name.endsWith('.mbt')) {
        try {
          newest = Math.max(newest, statSync(p).mtimeMs);
        } catch {
          // ignore
        }
      }
    }
  };
  walk(ROOT);
  return newest;
})();
const staleReport = (() => {
  if (!existsSync(covPath)) return true;
  try {
    return statSync(covPath).mtimeMs < newestSourceMtime;
  } catch {
    return true;
  }
})();
if (staleReport && !refresh) console.log('覆盖率报告比源码旧，正在重新采集...');
if (refresh || staleReport) {
  // 采集会失败：2026-12-09 实测在四后端覆盖率矩阵刚跑完之后，直接采集失败过一次
  // （上一次的 trace 与本次插桩对不上）。清一次再重试一次，比让门禁随机飘红可靠。
  const collect = () => {
    tryRun('moon coverage clean');
    run('moon test --enable-coverage --target native');
    mkdirSync(dirname(covPath), { recursive: true });
    run(`moon coverage report -f coveralls -o "${covPath}"`);
  };
  try {
    collect();
  } catch {
    console.log('采集失败，清理 trace 后重试一次...');
    collect();
  }
}
const coveralls = JSON.parse(readFileSync(covPath, 'utf8'));
const byFile = new Map();
for (const f of coveralls.source_files ?? []) {
  byFile.set(normalize(f.name), f.coverage ?? []);
}

// ---- 3. 计算 ----
const rows = [];
let totalChanged = 0;
let totalCovered = 0;
for (const [file, lines] of changed) {
  const coverage = byFile.get(file);
  if (!coverage) {
    rows.push({ file, changed: lines.size, executable: 0, hit: 0, percent: null, note: 'no coverage data' });
    continue;
  }
  let executable = 0;
  let hit = 0;
  for (const line of lines) {
    const hits = coverage[line - 1];
    if (hits === null || hits === undefined) continue; // 非可执行行（注释/空行/声明）
    executable += 1;
    if (hits > 0) hit += 1;
  }
  totalChanged += executable;
  totalCovered += hit;
  rows.push({
    file,
    changed: lines.size,
    executable,
    hit,
    percent: executable === 0 ? null : Number(((hit / executable) * 100).toFixed(1)),
    note: executable === 0 ? 'no executable lines changed' : '',
  });
}

const diffCoverage = totalChanged === 0 ? 100 : Number(((totalCovered / totalChanged) * 100).toFixed(1));
const ok = diffCoverage >= threshold;

const report = {
  schema: 'diff-coverage@1',
  base,
  threshold,
  diff_coverage: diffCoverage,
  covered: totalCovered,
  executable: totalChanged,
  files: rows,
  ok,
};

writeFileSync(join(ROOT, 'docs/diff-coverage.json'), JSON.stringify(report, null, 2) + '\n', 'utf8');

if (asJson) {
  console.log(JSON.stringify(report, null, 2));
} else {
  console.log(`== 变更覆盖率（base=${base}）==`);
  for (const r of rows) {
    const pct = r.percent === null ? '  n/a' : `${String(r.percent).padStart(5)}%`;
    console.log(`  ${pct}  ${r.file}  (${r.hit}/${r.executable} 可执行行)${r.note ? ' — ' + r.note : ''}`);
  }
  console.log(`diff coverage: ${totalCovered}/${totalChanged} = ${diffCoverage}% (threshold ${threshold}%)`);
  console.log(ok ? 'PASS: diff coverage gate satisfied' : 'FAIL: diff coverage below threshold');
}

process.exit(ok ? 0 : 1);