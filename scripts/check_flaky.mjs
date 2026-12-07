#!/usr/bin/env node
// check_flaky.mjs — 不稳定用例（flaky）治理
//
// "不稳定用例比没有用例更糟"：它会训练团队忽略红灯。本脚本用重复运行同一份
// 测试集来识别跨轮次不一致的用例。
//
// 用法：
//   node scripts/check_flaky.mjs                 # 3 轮 native
//   node scripts/check_flaky.mjs --runs 5
//   node scripts/check_flaky.mjs --target wasm-gc
//   node scripts/check_flaky.mjs --json
//
// 退出码：0 全轮全绿；1 存在失败用例（无论是否 flaky）

import { execSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

const ROOT = fileURLToPath(new URL('..', import.meta.url));
const args = process.argv.slice(2);
const flag = (name, fallback) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : fallback;
};
const runs = Number(flag('--runs', '3'));
const target = flag('--target', 'native');
const asJson = args.includes('--json');

const failed = [];
for (let i = 1; i <= runs; i++) {
  let out = '';
  let code = 0;
  try {
    out = execSync(`moon test --target ${target}`, { cwd: ROOT, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  } catch (err) {
    code = 1;
    out = `${err.stdout ?? ''}\n${err.stderr ?? ''}`;
  }
  const names = new Set();
  for (const line of out.split(/\r?\n/)) {
    const m = line.match(/\((?:"([^"]+)")\)\s+failed/) || line.match(/test\s+"([^"]+)"\s+failed/);
    if (m) names.add(m[1]);
  }
  const total = out.match(/Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)/);
  console.log(`round ${i}: exit=${code} ${total ? `total=${total[1]} passed=${total[2]} failed=${total[3]}` : ''}`);
  if (names.size === 0 && code !== 0) names.add('<unknown failure>');
  failed.push({ round: i, exit: code, failures: [...names] });
}

// 轮次间不一致 = flaky
const perTest = new Map();
for (const r of failed) {
  for (const n of r.failures) {
    perTest.set(n, (perTest.get(n) ?? 0) + 1);
  }
}
const flaky = [...perTest.entries()]
  .filter(([, count]) => count > 0 && count < runs)
  .map(([name, count]) => ({ name, failed_rounds: count }));
const consistent = [...perTest.entries()]
  .filter(([, count]) => count === runs)
  .map(([name]) => name);

const report = {
  schema: 'flaky@1',
  target,
  runs,
  rounds: failed,
  flaky,
  consistent_failures: consistent,
  ok: perTest.size === 0,
};

writeFileSync(join(ROOT, 'docs/flaky.json'), JSON.stringify(report, null, 2) + '\n', 'utf8');

if (asJson) {
  console.log(JSON.stringify(report, null, 2));
} else if (perTest.size === 0) {
  console.log(`PASS: ${runs} 轮全绿（target=${target}）`);
} else {
  if (flaky.length > 0) {
    console.log('FLAKY:');
    for (const f of flaky) console.log(`  ${f.name}  (${f.failed_rounds}/${runs} 轮失败)`);
  }
  if (consistent.length > 0) {
    console.log('STABLE FAILURE:');
    for (const n of consistent) console.log(`  ${n}`);
  }
  console.log('FAIL: 存在失败用例');
}

process.exit(perTest.size === 0 ? 0 : 1);