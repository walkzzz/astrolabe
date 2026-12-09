#!/usr/bin/env node
// check_coverage_matrix.mjs — 四后端覆盖率矩阵门禁
//
// 为什么需要：check_coverage.mjs 只量 native。js / wasm / wasm-gc 的测试虽然都跑，
// 但"测试通过"不等于"代码行被执行到"——某个后端可能因为 GC 语义、数值或字符串表示差异
// 走进另一条分支，而那条分支恰恰没被测到。
//
// 做法：逐后端 `moon coverage clean` → `moon test --enable-coverage --target B`
// → `moon coverage report -f full_summary`，按与 check_coverage.mjs 相同的口径
// （排除 benchmarks/examples/cmd/proof/playground/_build）汇总 core 与 library。
//
// 用法：
//   node scripts/check_coverage_matrix.mjs                 # 四后端全跑（约 20-30 分钟）
//   node scripts/check_coverage_matrix.mjs --backends js,wasm
//   node scripts/check_coverage_matrix.mjs --json
//
// 门槛：每个后端 core = 100%、library = 100%。低于门槛即失败；后端之间的数值差异只报告不判红
// （不同后端的插桩粒度可能不同，判红会变成维护噪音）。

import { spawnSync } from 'node:child_process';
import { readFileSync, writeFileSync, existsSync, unlinkSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

const ROOT = fileURLToPath(new URL('..', import.meta.url));
const SUMMARY = join(ROOT, 'coverage_matrix_summary.txt');
const CORE_MIN = 100.0;
const LIB_MIN = 100.0;
const EXCLUDE = /benchmarks|examples|\bcmd\b|proof|playground|_build/i;

const args = process.argv.slice(2);
const asJson = args.includes('--json');
const backendsArg = args.includes('--backends')
  ? args[args.indexOf('--backends') + 1]
  : 'native,js,wasm,wasm-gc';
const backends = backendsArg.split(',').map((s) => s.trim()).filter(Boolean);

function run(cmd, { allowFail = false } = {}) {
  const r = spawnSync(cmd, {
    shell: true,
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
    cwd: ROOT,
  });
  if (r.status !== 0 && !allowFail) {
    console.error(`命令失败: ${cmd}\n${(r.stderr ?? '').slice(-2000)}`);
    process.exit(1);
  }
  return { out: `${r.stdout ?? ''}${r.stderr ?? ''}`, status: r.status };
}

function measure(backend) {
  run('moon coverage clean');
  const t = run(`moon test --enable-coverage --target ${backend}`);
  const tests = Number((t.out.match(/Total tests: (\d+)/) || [])[1] ?? 0);
  const failed = Number((t.out.match(/failed: (\d+)/) || [])[1] ?? 0);
  const rep = run('moon coverage report -f full_summary');
  writeFileSync(SUMMARY, rep.out, 'utf8');

  let core = 0;
  let coreTotal = 0;
  const files = [];
  for (const line of rep.out.split(/\r?\n/)) {
    const m = line.match(/^(.+\.mbt): (\d+)\/(\d+)$/);
    if (!m) continue;
    if (EXCLUDE.test(m[1])) continue;
    const c = Number(m[2]);
    const tt = Number(m[3]);
    core += c;
    coreTotal += tt;
    files.push({ file: m[1].replace(/\\/g, '/'), covered: c, total: tt });
  }
  const pct = coreTotal === 0 ? 0 : (core * 100) / coreTotal;
  return {
    backend,
    tests,
    failed,
    covered: core,
    total: coreTotal,
    percent: Number(pct.toFixed(2)),
    files,
  };
}

const results = [];
for (const backend of backends) {
  if (!asJson) console.log(`… ${backend}: moon test --enable-coverage / coverage report`);
  const r = measure(backend);
  const ok = r.failed === 0 && r.tests > 0 && r.percent >= CORE_MIN && r.percent >= LIB_MIN;
  results.push({ ...r, ok });
  if (!asJson) {
    console.log(
      `  ${ok ? 'ok  ' : 'FAIL'} ${backend}  tests=${r.tests} failed=${r.failed} core=${r.covered}/${r.total} = ${r.percent.toFixed(2)}%`,
    );
  }
}

if (existsSync(SUMMARY)) unlinkSync(SUMMARY);

// 后端之间是否一致：只报告，不判红。
const totals = new Set(results.map((r) => `${r.covered}/${r.total}`));
const consistent = totals.size === 1;

const truthPath = join(ROOT, 'docs', 'coverage-matrix.json');
const prev = existsSync(truthPath) ? JSON.parse(readFileSync(truthPath, 'utf8')) : {};
const report = {
  schema: 'coverage-matrix@1',
  updated: new Date().toISOString().slice(0, 10),
  backends: results.map((r) => ({
    backend: r.backend,
    tests: r.tests,
    failed: r.failed,
    covered: r.covered,
    total: r.total,
    percent: r.percent,
    ok: r.ok,
  })),
  consistent,
  thresholds: { core: CORE_MIN, library: LIB_MIN },
  note:
    '四后端行覆盖。口径与 check_coverage.mjs 一致（排除 benchmarks/examples/cmd/proof/playground）。' +
    '后端间数值差异只报告不判红：不同后端插桩粒度可能不同。',
  ...(prev.ok === false ? { previous_failure: prev.updated } : {}),
};
writeFileSync(truthPath, JSON.stringify(report, null, 2) + '\n', 'utf8');

if (asJson) {
  console.log(JSON.stringify(report, null, 2));
} else {
  console.log(
    `\n=== coverage matrix: ${results.every((r) => r.ok) ? 'PASS' : 'FAIL'} · ${results.length} 后端 · ` +
      `${consistent ? '四后端数值一致' : '后端数值不一致（见 docs/coverage-matrix.json）'} ===`,
  );
}
process.exit(results.every((r) => r.ok) ? 0 : 1);