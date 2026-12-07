#!/usr/bin/env node
// cross_json_diff.mjs — 跨语言 JSON 差分：我们的解析器 vs Node 的 JSON.parse
//
// 依赖 `cmd/cross` 这个 MoonBit 程序输出语料：
//   <hex(utf8 input)> \t <OK|ERR> \t <hex(utf8 stringify) 或 ->
//
// 断言：
//   1. 接受/拒绝判定一致；
//   2. 双方都接受时，我们 stringify 的结果被 JSON.parse 接受，且与 JSON.parse(input) 深相等；
//   3. 任何分歧都打印输入、双方判定，并以退出码 1 结束。
//
// 用法：node scripts/cross_json_diff.mjs [--json]

import { spawnSync } from 'node:child_process';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const asJson = process.argv.includes('--json');
// 语料规模下限：发射器 220 份合法文档 + 160 份结构变异
const MIN_CORPUS = 380;

function runMoon() {
  const r = spawnSync('moon', ['run', 'cmd/cross', '--target', 'native'], {
    cwd: root,
    encoding: 'utf8',
    maxBuffer: 128 * 1024 * 1024,
    shell: process.platform === 'win32',
  });
  if (r.status !== 0) {
    console.error('moon run cmd/cross 失败');
    console.error((r.stderr || '').slice(-2000));
    process.exit(1);
  }
  return r.stdout || '';
}

function decode(hex) {
  return Buffer.from(hex, 'hex').toString('utf8');
}

function deepEqual(a, b) {
  if (typeof a === 'number' && typeof b === 'number') {
    if (a === b) return true;
    return Math.abs(a - b) <= 1e-9 * Math.max(1, Math.abs(a), Math.abs(b));
  }
  if (a === null || b === null) return a === b;
  if (Array.isArray(a) || Array.isArray(b)) {
    if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return false;
    return a.every((x, i) => deepEqual(x, b[i]));
  }
  if (typeof a === 'object' && typeof b === 'object') {
    const ka = Object.keys(a);
    const kb = Object.keys(b);
    if (ka.length !== kb.length) return false;
    return ka.every((k) => Object.prototype.hasOwnProperty.call(b, k) && deepEqual(a[k], b[k]));
  }
  return a === b;
}

const lines = runMoon()
  .split(/\r?\n/)
  .filter((l) => l.trim().length > 0);

let compared = 0;
let bothOk = 0;
let bothErr = 0;
const divergences = [];

for (const line of lines) {
  const parts = line.split('\t');
  if (parts.length !== 3) {
    divergences.push({ input: line, why: 'bad protocol line' });
    continue;
  }
  const [hexIn, verdict, hexOut] = parts;
  const input = decode(hexIn);

  let nodeVal;
  let nodeOk = true;
  try {
    nodeVal = JSON.parse(input);
  } catch {
    nodeOk = false;
  }
  const oursOk = verdict === 'OK';

  if (oursOk !== nodeOk) {
    divergences.push({
      input,
      why: oursOk ? 'we accept, JSON.parse rejects' : 'we reject, JSON.parse accepts',
      ours: verdict,
      node: nodeOk ? 'OK' : 'ERR',
    });
    continue;
  }
  compared++;
  if (!oursOk) {
    bothErr++;
    continue;
  }
  bothOk++;
  const oursText = decode(hexOut);
  let oursVal;
  try {
    oursVal = JSON.parse(oursText);
  } catch (e) {
    divergences.push({ input, why: `our output is not valid JSON: ${e.message}`, output: oursText });
    continue;
  }
  if (!deepEqual(oursVal, nodeVal)) {
    divergences.push({
      input,
      why: 'semantic mismatch',
      ours: oursText.slice(0, 200),
      node: JSON.stringify(nodeVal).slice(0, 200),
    });
  }
}

const report = {
  schema: 'cross-json-diff@1',
  corpus: lines.length,
  compared,
  both_ok: bothOk,
  both_err: bothErr,
  divergences: divergences.length,
  samples: divergences.slice(0, 10),
};

if (asJson) {
  console.log(JSON.stringify(report, null, 2));
} else {
  console.log(
    `跨语言差分：${report.corpus} 条 / 双方一致 ${report.compared}（OK ${bothOk} / ERR ${bothErr}）`,
  );
  if (divergences.length) {
    console.error('\nFAIL: 分歧如下');
    for (const d of report.samples) {
      console.error(`  - ${d.why}: ${JSON.stringify(d.input)}`);
      if (d.ours) console.error(`      ours: ${d.ours}`);
      if (d.node) console.error(`      node: ${d.node}`);
    }
  }
}

if (divergences.length > 0) process.exit(1);
if (lines.length < MIN_CORPUS) {
  console.error(`FAIL: 语料只有 ${lines.length} 条，少于登记下限 ${MIN_CORPUS}`);
  process.exit(1);
}
if (bothOk < 200 || bothErr < 100) {
  console.error(`FAIL: 语料规模异常（OK ${bothOk} / ERR ${bothErr}），疑似发射器被削弱`);
  process.exit(1);
}
if (!asJson) console.log('PASS: 与 Node JSON.parse 判定与语义一致');