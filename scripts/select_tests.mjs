#!/usr/bin/env node
// select_tests.mjs — 风险驱动的变更影响分析与选测
//
// 测试资源有限时，先跑"被改动包 + 依赖它的包"，而不是无脑全量。
// 依赖方向：core <- char <- sequence <- branch <- 根包 <- examples
//
// 用法：
//   node scripts/select_tests.mjs                  # 对比 origin/main
//   node scripts/select_tests.mjs --base HEAD~2
//   node scripts/select_tests.mjs --run            # 直接执行选中的测试
//   node scripts/select_tests.mjs --json
//
// 退出码：0 正常

import { execSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

const ROOT = fileURLToPath(new URL('..', import.meta.url));
const args = process.argv.slice(2);
const flag = (name, fallback) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : fallback;
};
const asJson = args.includes('--json');
const doRun = args.includes('--run');

const tryRun = (cmd) => {
  try {
    return execSync(cmd, { cwd: ROOT, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  } catch {
    return '';
  }
};

let base = flag('--base', '');
if (!base) {
  base = tryRun('git rev-parse --verify origin/main').trim() ? 'origin/main' : 'HEAD';
}
const changed = tryRun(`git diff --name-only ${base}`)
  .split(/\r?\n/)
  .map((s) => s.replace(/\\/g, '/'))
  .filter(Boolean);

// 包依赖图：key 的测试需要重跑，当 value 中任一路径被改动
const ALL = ['walkzzz/astrolabe', 'walkzzz/astrolabe/core', 'walkzzz/astrolabe/char',
  'walkzzz/astrolabe/sequence', 'walkzzz/astrolabe/branch',
  'walkzzz/astrolabe/examples/json', 'walkzzz/astrolabe/examples/http',
  'walkzzz/astrolabe/examples/ini', 'walkzzz/astrolabe/examples/calc',
  'walkzzz/astrolabe/examples/uri', 'walkzzz/astrolabe/examples/csv_header',
  'walkzzz/astrolabe/examples/ext'];

const selected = new Set();
const reasons = [];

for (const f of changed) {
  if (f.endsWith('.md') || f.startsWith('docs/') || f.startsWith('.github/') || f.startsWith('scripts/')) continue;

  if (f.startsWith('core/')) {
    reasons.push(`${f}: core 是全部包的根依赖 → 全量`);
    for (const p of ALL) selected.add(p);
  } else if (f === 'astrolabe.mbt' || f === 'moon.pkg' || f === 'moon.mod') {
    reasons.push(`${f}: 模块/根入口 → 全量`);
    for (const p of ALL) selected.add(p);
  } else if (f.startsWith('char/')) {
    reasons.push(`${f}: char → char + 根包 + examples`);
    selected.add('walkzzz/astrolabe/char');
    selected.add('walkzzz/astrolabe');
    for (const p of ALL) if (p.includes('/examples/')) selected.add(p);
  } else if (f.startsWith('sequence/')) {
    reasons.push(`${f}: sequence → sequence + branch + 根包 + examples`);
    selected.add('walkzzz/astrolabe/sequence');
    selected.add('walkzzz/astrolabe/branch');
    selected.add('walkzzz/astrolabe');
    for (const p of ALL) if (p.includes('/examples/')) selected.add(p);
  } else if (f.startsWith('branch/')) {
    reasons.push(`${f}: branch → branch + 根包 + examples`);
    selected.add('walkzzz/astrolabe/branch');
    selected.add('walkzzz/astrolabe');
    for (const p of ALL) if (p.includes('/examples/')) selected.add(p);
  } else if (f.startsWith('examples/')) {
    const name = f.split('/')[1];
    reasons.push(`${f}: 示例包 ${name} → 自身`);
    selected.add(`walkzzz/astrolabe/examples/${name}`);
  }
}

const list = [...selected];
const report = {
  schema: 'test-selection@1',
  base,
  changed,
  selected: list,
  reasons,
  command: list.length === 0 ? 'moon test' : list.map((p) => `moon test -p ${p}`).join(' && '),
  full_run: list.length === 0,
};

if (asJson) {
  console.log(JSON.stringify(report, null, 2));
} else {
  console.log(`== 变更影响分析（base=${base}）==`);
  if (changed.length === 0) {
    console.log('  无代码改动');
  }
  for (const r of reasons) console.log('  · ' + r);
  console.log(list.length === 0 ? '  选测：无（可跳过）' : `  选测 ${list.length} 个包：`);
  for (const p of list) console.log('    - ' + p);
  console.log('  命令：' + report.command);
}

if (doRun) {
  const cmds = list.length === 0 ? ['moon test'] : list.map((p) => `moon test -p ${p}`);
  for (const cmd of cmds) {
    console.log('\n$ ' + cmd);
    execSync(cmd, { cwd: ROOT, stdio: 'inherit' });
  }
}