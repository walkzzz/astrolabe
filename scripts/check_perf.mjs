#!/usr/bin/env node
// check_perf.mjs — 性能回退门禁（机器无关的比值 + 数量级上限）
//
// 为什么不用"和某个绝对基线比"：本机跨轮极差能到 ±25%，GitHub Actions runner 又是另一台机器，
// 绝对时间直接比必然长期飘红，最后所有人都会去忽略它。所以这里只守三类**与机器速度无关**的性质：
//
//   1) 比值（ratio）：同一轮里两个基准的商。比如 `char_1000 / char_100` 应该≈10（线性）；
//      变成 40 说明出现了 O(n²)。机器慢了，分子分母一起慢，商不变。
//   2) 优势（min_ratio）：`alt_nocommit / alt_with_commit ≥ 8`——commit 的核心卖点（避免回溯爆炸）
//      不能悄悄消失。
//   3) 数量级上限（ceiling）：拿当前提交里的基线 × 10。只抓"某个改动把某一项搞坏 10 倍"这种灾难，
//      不承担"性能没退化"的承诺。
//
// 用法：
//   node scripts/check_perf.mjs                      # 跑基准 + 判门禁（约 3-6 分钟）
//   node scripts/check_perf.mjs --json
//   node scripts/check_perf.mjs --bench-out bench.txt # 复用已有输出，不重跑
//   node scripts/check_perf.mjs --update-ceilings     # 人工确认后重记基线（会改 docs/perf-budget.json）
//   node scripts/check_perf.mjs --self-test           # 用合成数据验证"门禁真的会红"
//
// 退出码：0 通过；1 有比值/上限越界或基准缺失。

import { spawnSync } from 'node:child_process';
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

const ROOT = fileURLToPath(new URL('..', import.meta.url));
const BUDGET = join(ROOT, 'docs', 'perf-budget.json');
const SNAPSHOT = join(ROOT, 'docs', 'perf-gate.json');

const args = process.argv.slice(2);
const asJson = args.includes('--json');
const selfTest = args.includes('--self-test');
const updateCeilings = args.includes('--update-ceilings');
const benchOutArg = args.includes('--bench-out') ? args[args.indexOf('--bench-out') + 1] : null;

const UNIT = { ns: 1, 'µs': 1e3, us: 1e3, ms: 1e6 };

// MoonBit bench 输出形如：
//   json_object_100  962.18 µs ±  77.18 µs   879.56 µs …   1.10 ms  in 10 ×     98 runs
const LINE = /^(\S+)\s+([\d.]+)\s*(ns|µs|us|ms)\s+±\s+([\d.]+)\s*(ns|µs|us|ms)?/;

function parseBench(text) {
  const out = new Map();
  for (const raw of text.split(/\r?\n/)) {
    const m = raw.trim().match(LINE);
    if (!m) continue;
    const mean = Number(m[2]) * UNIT[m[3]];
    if (Number.isFinite(mean) && mean > 0) out.set(m[1], { mean_ns: mean, raw: raw.trim() });
  }
  return out;
}

function evaluate(bench, budget) {
  const failures = [];
  const ratioRows = [];

  for (const r of budget.ratios ?? []) {
    const a = bench.get(r.numerator);
    const b = bench.get(r.denominator);
    if (!a || !b) {
      failures.push(`${r.id}: 基准缺失（${r.numerator} / ${r.denominator}）`);
      continue;
    }
    const value = a.mean_ns / b.mean_ns;
    const ok = value <= r.max;
    ratioRows.push({ id: r.id, value: Number(value.toFixed(2)), max: r.max, ok, why: r.why });
    if (!ok) failures.push(`${r.id}: ${value.toFixed(2)} > 上限 ${r.max}（${r.why}）`);
  }

  for (const r of budget.min_ratios ?? []) {
    const a = bench.get(r.numerator);
    const b = bench.get(r.denominator);
    if (!a || !b) {
      failures.push(`${r.id}: 基准缺失（${r.numerator} / ${r.denominator}）`);
      continue;
    }
    const value = a.mean_ns / b.mean_ns;
    const ok = value >= r.min;
    ratioRows.push({ id: r.id, value: Number(value.toFixed(2)), min: r.min, ok, why: r.why });
    if (!ok) failures.push(`${r.id}: ${value.toFixed(2)} < 下限 ${r.min}（${r.why}）`);
  }

  const ceilingRows = [];
  for (const c of budget.ceilings ?? []) {
    const a = bench.get(c.bench);
    if (!a) {
      failures.push(`ceiling ${c.bench}: 基准缺失`);
      continue;
    }
    const limit = c.baseline_ns * (c.factor ?? 10);
    const ok = a.mean_ns <= limit;
    ceilingRows.push({
      bench: c.bench,
      measured_ns: Math.round(a.mean_ns),
      limit_ns: Math.round(limit),
      factor: c.factor ?? 10,
      ok,
    });
    if (!ok) {
      failures.push(
        `ceiling ${c.bench}: ${(a.mean_ns / 1e6).toFixed(2)} ms > 上限 ${(limit / 1e6).toFixed(2)} ms` +
          `（基线 ${(c.baseline_ns / 1e6).toFixed(2)} ms × ${c.factor ?? 10}）`,
      );
    }
  }

  if (bench.size < (budget.min_benchmarks ?? 0)) {
    failures.push(`基准数量 ${bench.size} < 预期 ${budget.min_benchmarks}（有基准被删掉了？）`);
  }
  return { failures, ratioRows, ceilingRows };
}

const budget = existsSync(BUDGET)
  ? JSON.parse(readFileSync(BUDGET, 'utf8'))
  : { schema: 'perf-budget@1', ratios: [], min_ratios: [], ceilings: [] };

// ---- self-test：用合成数据证明门禁会红 ----
if (selfTest) {
  const fake = (map) =>
    new Map(Object.entries(map).map(([k, v]) => [k, { mean_ns: v, raw: '' }]));
  const cases = [];
  const healthy = fake(benchOrEmpty());
  function benchOrEmpty() {
    // 基准取自 docs/perf-budget 声明的名字，值全部设在"健康"水平。
    // 顺序要紧：ceilings 的名字可能和 ratio 分子重名（char_1000 两边都有），
    // 所以先铺 ceilings，再用 ratio 的 10:1 覆盖。
    const m = {};
    for (const c of budget.ceilings ?? []) m[c.bench] = 1000;
    for (const r of [...(budget.ratios ?? []), ...(budget.min_ratios ?? [])]) {
      m[r.numerator] = 10 * 1000;
      m[r.denominator] = 1 * 1000;
    }
    for (let i = 0; i < (budget.min_benchmarks ?? 0); i++) m[`filler_${i}`] = 1000;
    return m;
  }
  cases.push(['healthy', healthy, true]);

  const quadratic = fake({ ...benchOrEmpty(), char_1000: 40 * 1000, char_100: 1000 });
  cases.push(['char 退化成 O(n²)（40×）', quadratic, false]);

  const noCommitEdge = fake({ ...benchOrEmpty(), alt_nocommit: 11 * 1000, alt_with_commit: 10 * 1000 });
  cases.push(['commit 优势消失', noCommitEdge, false]);

  const blown = fake({ ...benchOrEmpty(), json_object_100: 100 * 1e6 });
  cases.push(['json_object_100 崩 100 倍', blown, false]);

  let bad = 0;
  for (const [name, map, wantPass] of cases) {
    const r = evaluate(map, budget);
    const pass = r.failures.length === 0;
    const ok = pass === wantPass;
    if (!ok) bad++;
    console.log(`  ${ok ? 'ok  ' : 'FAIL'} self-test ${name.padEnd(28)} pass=${pass} want=${wantPass}`);
  }
  console.log(bad === 0 ? '\nPASS: perf gate self-test' : `\nFAIL: perf gate self-test (${bad})`);
  process.exit(bad === 0 ? 0 : 1);
}

function benchText() {
  if (benchOutArg) return readFileSync(join(ROOT, benchOutArg), 'utf8');
  const r = spawnSync('moon bench --target native -p benchmarks', {
    shell: true,
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
    cwd: ROOT,
  });
  const text = `${r.stdout ?? ''}${r.stderr ?? ''}`;
  if (r.status !== 0) {
    console.error('FAIL: moon bench 失败');
    console.error(text.slice(-2000));
    process.exit(1);
  }
  return text;
}

const bench = parseBench(benchText());
if (bench.size === 0) {
  console.error('FAIL: 未能从 bench 输出解析出任何基准（输出格式变了？）');
  process.exit(1);
}

const { failures, ratioRows, ceilingRows } = evaluate(bench, budget);
const notes = [`解析到 ${bench.size} 个基准`];

if (updateCeilings) {
  const nextCeilings = (budget.ceilings ?? []).map((c) => {
    const a = bench.get(c.bench);
    return a ? { ...c, baseline_ns: Math.round(a.mean_ns) } : c;
  });
  writeFileSync(
    BUDGET,
    JSON.stringify({ ...budget, updated: new Date().toISOString().slice(0, 10), ceilings: nextCeilings }, null, 2) + '\n',
    'utf8',
  );
  notes.push('已用本轮实测重写 ceilings 基线（docs/perf-budget.json）');
}

const report = {
  schema: 'perf-gate@1',
  updated: new Date().toISOString().slice(0, 10),
  ok: failures.length === 0,
  benchmarks: bench.size,
  ratios: ratioRows,
  ceilings: ceilingRows,
  failures,
  notes,
  method:
    '机器无关比值（同轮相除，抵消机器速度）+ 优势下限 + 基线×10 的数量级上限。' +
    '不是"性能没退化"的承诺，是"没有 O(n²) 与 10 倍级崩塌"的守门。',
};
writeFileSync(SNAPSHOT, JSON.stringify(report, null, 2) + '\n', 'utf8');

if (asJson) {
  console.log(JSON.stringify(report, null, 2));
} else {
  for (const r of ratioRows) {
    const bound = r.max !== undefined ? `≤ ${r.max}` : `≥ ${r.min}`;
    console.log(`  ${r.ok ? 'ok  ' : 'FAIL'} ratio ${r.id.padEnd(30)} ${String(r.value).padStart(8)}  (${bound})`);
  }
  for (const c of ceilingRows) {
    console.log(
      `  ${c.ok ? 'ok  ' : 'FAIL'} ceil  ${c.bench.padEnd(30)} ${(c.measured_ns / 1e6).toFixed(3).padStart(8)} ms  (≤ ${(c.limit_ns / 1e6).toFixed(2)} ms)`,
    );
  }
  for (const n of notes) console.log(`  note  ${n}`);
  console.log(`\n=== perf gate: ${report.ok ? 'PASS' : `FAIL (${failures.length})`} · ${bench.size} 基准 ===`);
  for (const f of failures) console.log(`  FAIL ${f}`);
}
process.exit(report.ok ? 0 : 1);