#!/usr/bin/env node
// check_scale.mjs — 复杂度上界（advisory）
//
// 只做「同总字节、不同单文档规模」的对比：8KiB × 40 次 vs 32KiB × 10 次。
// 先测 reps=0 的进程基线（启动 + 造文档），再从总时长里扣掉，得到单次解析耗时。
// 4 倍输入若耗时接近 4 倍，说明是线性；显著超过则提示可能存在二次行为。
//
// 这是 advisory：结果写进 docs/scale.json 并打印，默认不阻断 CI。
// 加 --strict 时，比值 > 8 才失败（留足噪声余量）。

import { spawnSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const strict = process.argv.includes('--strict');

function runOnce(size, reps) {
  const t0 = process.hrtime.bigint();
  const r = spawnSync(
    'moon',
    ['run', 'cmd/scale', '--target', 'native', '--', String(size), String(reps)],
    { cwd: root, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024, shell: process.platform === 'win32' },
  );
  const ms = Number(process.hrtime.bigint() - t0) / 1e6;
  if (r.status !== 0 || !(r.stdout || '').includes('ok ')) {
    console.error(`cmd/scale 失败（size=${size} reps=${reps}）`);
    console.error((r.stderr || '').slice(-1500));
    process.exit(1);
  }
  return ms;
}

function best(size, reps, rounds = 3) {
  let b = Infinity;
  for (let i = 0; i < rounds; i++) b = Math.min(b, runOnce(size, reps));
  return b;
}

const base = best(8192, 0);
const small = best(8192, 40);
const large = best(32768, 10);

const perSmall = (small - base) / 40;
const perLarge = (large - base) / 10;
const ratio = perLarge / perSmall;

const report = {
  schema: 'scale@1',
  unit: 'ms per parse',
  baseline_ms: Math.round(base * 100) / 100,
  cases: [
    { bytes: 8195, reps: 40, total_ms: Math.round(small * 100) / 100, ms_per_parse: Math.round(perSmall * 1000) / 1000 },
    { bytes: 32771, reps: 10, total_ms: Math.round(large * 100) / 100, ms_per_parse: Math.round(perLarge * 1000) / 1000 },
  ],
  input_ratio: 4,
  time_ratio: Math.round(ratio * 100) / 100,
  bound: 8,
  verdict: ratio > 8 ? 'superlinear' : 'linear',
};

writeFileSync(resolve(root, 'docs/scale.json'), JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(
  `规模基准：8KiB ${report.cases[0].ms_per_parse}ms / 32KiB ${report.cases[1].ms_per_parse}ms，` +
    `输入 ×4 → 耗时 ×${report.time_ratio}（阈值 ${report.bound}）`,
);
if (ratio > 8) {
  console.error('WARN: 增长明显超线性，请检查解析器是否存在重复扫描');
  if (strict) process.exit(1);
}
if (strict) console.log('PASS: 增长未超过阈值');