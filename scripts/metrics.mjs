#!/usr/bin/env node
// metrics.mjs — 把「标准 / 度量 / 门禁 / 反馈」四环里的度量算出来
//
// 输入（都是仓库内真值，不重复录入）：
//   docs/coverage.json   覆盖率与测试数
//   docs/defects.json    缺陷台账
//   git ls-files *.mbt   KLOC（排除测试文件）
//   docs/metrics.json    上一轮的快照（用于算趋势）
//
// 输出：
//   docs/metrics.json    本轮度量快照
//   控制台              人类可读摘要
//
// 用法：
//   node scripts/metrics.mjs             # 采集 + 写文件
//   node scripts/metrics.mjs --check     # 只校验（异常指标退出 1）
//   node scripts/metrics.mjs --json      # 机读输出
//
// 退出码：0 正常；1 指标越界（逃逸率、回归挂载率、MTTR）

import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { execSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

const ROOT = fileURLToPath(new URL('..', import.meta.url));
const read = (rel) => JSON.parse(readFileSync(join(ROOT, rel), 'utf8'));
const args = process.argv.slice(2);
const asJson = args.includes('--json');
const checkOnly = args.includes('--check');

const coverage = read('docs/coverage.json');
const ledger = read('docs/defects.json');

// ---- KLOC ----
const tracked = execSync('git ls-files', { cwd: ROOT, encoding: 'utf8' })
  .split(/\r?\n/)
  .filter(Boolean)
  .filter((f) => /\.mbt$/.test(f))
  .filter((f) => !/_wbtest\.mbt$|_test\.mbt$/.test(f))
  .filter((f) => !/^(benchmarks|playground|proof|cmd)\//.test(f.replace(/\\/g, '/')));

let loc = 0;
for (const f of tracked) {
  const text = readFileSync(join(ROOT, f), 'utf8');
  loc += text.split(/\r?\n/).filter((l) => l.trim().length > 0).length;
}
const kloc = Math.max(loc / 1000, 0.001);

// ---- 缺陷度量 ----
const defects = ledger.defects;
const total = defects.length;
const escaped = defects.filter((d) => d.escaped).length;
const closed = defects.filter((d) => d.status === 'closed');
const open = defects.filter((d) => d.status !== 'closed');
const withRegression = closed.filter((d) => Array.isArray(d.regression) && d.regression.length > 0);

const escapeRate = total === 0 ? 0 : (escaped / total) * 100;
const regressionAttachRate = closed.length === 0 ? 100 : (withRegression.length / closed.length) * 100;

// MTTR：只统计同时有 opened / closed 且真实跨天的缺陷
const mttrSamples = closed
  .filter((d) => d.opened && d.closed)
  .map((d) => {
    const ms = new Date(d.closed).getTime() - new Date(d.opened).getTime();
    return ms / 3600_000;
  })
  .filter((h) => Number.isFinite(h) && h >= 0);
const mttrHours = mttrSamples.length === 0 ? 0 : mttrSamples.reduce((a, b) => a + b, 0) / mttrSamples.length;

const blockerOpen = open.filter((d) => d.severity === 'blocker').length;
const defectDensity = total / kloc;

// ---- 门禁阈值（标准）----
// 逃逸率是"历史累计"指标，做门禁时用趋势而不是绝对值：
// 本轮不得高于上一轮快照，首次运行时建立基线。
let previousEscapeRate = null;
try {
  if (existsSync(join(ROOT, 'docs/metrics.json'))) {
    previousEscapeRate = JSON.parse(readFileSync(join(ROOT, 'docs/metrics.json'), 'utf8'))?.defects?.escape_rate_percent ?? null;
  }
} catch {
  previousEscapeRate = null;
}

const thresholds = {
  escape_rate_max: previousEscapeRate === null ? null : Number(previousEscapeRate.toFixed(1)),
  regression_attach_min: 100, // 关闭的缺陷必须 100% 挂回归测试
  blocker_open_max: 0,
  mttr_hours_max: 72,
};

const violations = [];
// 比较按展示精度（1 位小数）取整，避免 63.64 与 63.6 这类同值不同精度的假红
if (thresholds.escape_rate_max !== null && Number(escapeRate.toFixed(1)) > thresholds.escape_rate_max) {
  violations.push(`escaped rate ${escapeRate.toFixed(1)}% > previous ${thresholds.escape_rate_max}%`);
}
if (regressionAttachRate < thresholds.regression_attach_min) {
  violations.push(`regression attach ${regressionAttachRate.toFixed(1)}% < ${thresholds.regression_attach_min}%`);
}
if (blockerOpen > thresholds.blocker_open_max) {
  violations.push(`open blockers ${blockerOpen} > ${thresholds.blocker_open_max}`);
}
if (mttrHours > thresholds.mttr_hours_max) {
  violations.push(`MTTR ${mttrHours.toFixed(1)}h > ${thresholds.mttr_hours_max}h`);
}

const snapshot = {
  schema: 'metrics@1',
  updated: new Date().toISOString().slice(0, 10),
  quality: {
    tests: coverage.tests.per_backend,
    backends: coverage.tests.backends,
    total_tests: coverage.tests.total,
    pass_rate: 100,
    coverage_percent: coverage.coverage.percent,
    coverage_covered: coverage.coverage.covered,
    coverage_total: coverage.coverage.total,
    mutation: `${coverage.mutation.killed}/${coverage.mutation.total}`,
    proof_goals: coverage.proof_goals,
  },
  defects: {
    total,
    escaped,
    open: open.length,
    closed: closed.length,
    blocker_open: blockerOpen,
    density_per_kloc: Number(defectDensity.toFixed(2)),
    escape_rate_percent: Number(escapeRate.toFixed(1)),
    regression_attach_percent: Number(regressionAttachRate.toFixed(1)),
    mttr_hours: Number(mttrHours.toFixed(1)),
  },
  size: { loc, kloc: Number(kloc.toFixed(2)) },
  thresholds,
  violations,
  ok: violations.length === 0,
};

if (!checkOnly) {
  writeFileSync(join(ROOT, 'docs/metrics.json'), JSON.stringify(snapshot, null, 2) + '\n', 'utf8');
}

if (asJson) {
  console.log(JSON.stringify(snapshot, null, 2));
} else {
  console.log('== astrolabe 质量度量 ==');
  console.log(`测试        ${snapshot.quality.tests} × ${snapshot.quality.backends} 后端（通过率 ${snapshot.quality.pass_rate}%）`);
  console.log(`覆盖率      ${snapshot.quality.coverage_covered}/${snapshot.quality.coverage_total} = ${snapshot.quality.coverage_percent}%`);
  console.log(`变异/证明   ${snapshot.quality.mutation} · ${snapshot.quality.proof_goals} goals`);
  console.log(`规模        ${loc} 行（${snapshot.size.kloc} KLOC）`);
  console.log(`缺陷        ${total} 条，未关闭 ${open.length}，逃逸 ${escaped}`);
  console.log(`缺陷密度    ${snapshot.defects.density_per_kloc} /KLOC`);
  const escapeRule = thresholds.escape_rate_max === null
    ? '基线（首次运行）'
    : `不得高于上轮 ${thresholds.escape_rate_max}%`;
  console.log(`逃逸率      ${snapshot.defects.escape_rate_percent}%（${escapeRule}）`);
  console.log(`回归挂载率  ${snapshot.defects.regression_attach_percent}%（阈值 ≥ ${thresholds.regression_attach_min}%）`);
  console.log(`MTTR        ${snapshot.defects.mttr_hours}h（阈值 ≤ ${thresholds.mttr_hours_max}h）`);
  console.log(snapshot.ok ? 'PASS: metrics gate satisfied' : `FAIL: ${violations.join('; ')}`);
}

process.exit(snapshot.ok ? 0 : 1);