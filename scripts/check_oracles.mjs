#!/usr/bin/env node
// check_oracles.mjs — 「测试预言（oracle）」门禁
//
// 差分测试、字节级模糊、代数律属性测试很容易在后续重构中被静默删除、
// 或者被改成「只跑 1 条用例」的样子，而普通覆盖率仍然 100%。
// 本脚本把它们的**存在性、规模、固定种子、参考实现依赖的作用域**钉死：
//   1. 每个 oracle 文件必须存在，且 test 数量不少于 docs/oracles.json 的登记值；
//   2. 固定种子必须仍在源码里（保证四后端/跨机器可复现）；
//   3. 参考实现（moonbitlang/core/json）只能出现在 wbtest 作用域，不能进生产依赖；
//   4. 方法论文档必须把这些 oracle 标为「已完成」，不能又退回「仍缺」。
//
// 用法：node scripts/check_oracles.mjs [--json]

import { readFileSync, existsSync, readdirSync, statSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const asJson = process.argv.includes('--json');
const failures = [];
const notes = [];

function read(rel) {
  return readFileSync(join(root, rel), 'utf8');
}

function fail(msg) {
  failures.push(msg);
}

const spec = JSON.parse(read('docs/oracles.json'));
if (spec.schema !== 'oracles@1') fail(`docs/oracles.json schema 必须是 oracles@1，实际 ${spec.schema}`);

for (const oracle of spec.oracles) {
  if (oracle.kind === 'script') {
    if (!existsSync(join(root, oracle.script))) {
      fail(`${oracle.id}: 缺少脚本 ${oracle.script}`);
      continue;
    }
    if (!existsSync(join(root, oracle.driver))) {
      fail(`${oracle.id}: 缺少驱动器 ${oracle.driver}`);
      continue;
    }
    const dsrc = read(oracle.driver);
    for (const seed of oracle.seeds ?? []) {
      if (!dsrc.includes(String(seed))) {
        fail(`${oracle.id}: 固定种子 ${seed} 不在 ${oracle.driver}`);
      }
    }
    const ssrc = read(oracle.script);
    if (oracle.id === 'cross-json') {
      if (!ssrc.includes('JSON.parse')) fail('cross-json: 脚本必须用 JSON.parse 做外部预言');
      if (!ssrc.includes('deepEqual')) fail('cross-json: 脚本缺少语义比较');
      if (!dsrc.includes(`${oracle.min_corpus}`) && !ssrc.includes(`${oracle.min_corpus}`)) {
        fail(`cross-json: 语料规模 ${oracle.min_corpus} 未登记`);
      }
    }
    if (oracle.id === 'complexity-scale') {
      if (!existsSync(join(root, 'docs/scale.json'))) fail('complexity-scale: 缺少 docs/scale.json');
    }
    notes.push(`${oracle.id}: script`);
    continue;
  }
  const path = join(root, oracle.file);
  if (!existsSync(path)) {
    fail(`${oracle.id}: 缺少文件 ${oracle.file}`);
    continue;
  }
  const src = read(oracle.file);
  const tests = (src.match(/^\s*test "/gm) ?? []).length;
  if (tests < oracle.tests) {
    fail(`${oracle.id}: 用例数 ${tests} < 登记值 ${oracle.tests}（oracle 被削弱了）`);
  }
  for (const seed of oracle.seeds ?? []) {
    if (!src.includes(String(seed))) {
      fail(`${oracle.id}: 固定种子 ${seed} 不在源码里（不可复现）`);
    }
  }
  notes.push(`${oracle.id}: ${tests} tests`);
}

// 参考实现只能是 test 作用域依赖
const jsonPkg = read('examples/json/moon.pkg');
if (!/"moonbitlang\/core\/json"/.test(jsonPkg)) {
  fail('examples/json/moon.pkg 不再引用 moonbitlang/core/json（差分测试失去参考实现）');
} else if (
  !/import\s*\{[^}]*"moonbitlang\/core\/json"[^}]*\}\s*for\s*"wbtest"/.test(jsonPkg)
) {
  fail('moonbitlang/core/json 必须只在 for "wbtest" 作用域引入，不能进生产依赖');
}

// @corejson 不得出现在非测试文件
function walk(rel) {
  for (const name of readdirSync(join(root, rel))) {
    if (name === '_build' || name === '.git' || name === 'node_modules' || name === '.cov') continue;
    const p = join(rel, name);
    const st = statSync(join(root, p));
    if (st.isDirectory()) walk(p);
    else if (name.endsWith('.mbt') && !/_(?:wb)?test\.mbt$/.test(name)) {
      if (read(p).includes('@corejson')) fail(`生产文件引用了 @corejson: ${p}`);
    }
  }
}
walk('.');

// 文档必须如实登记为已完成
const strategy = read('docs/testing-strategy.md');
for (const marker of [
  '外部差分测试（已完成）',
  '字节级模糊（已完成）',
  '文法级属性测试（已完成）',
  '跨语言差分（已完成）',
  'HTTP 状态机级模糊（已完成）',
  '复杂度上界（已完成）',
]) {
  if (!strategy.includes(marker)) fail(`docs/testing-strategy.md 缺少标记「${marker}」`);
}

if (asJson) {
  console.log(JSON.stringify({ ok: failures.length === 0, oracles: notes, failures }, null, 2));
} else {
  for (const n of notes) console.log(`  · ${n}`);
  if (failures.length) {
    console.error('\nFAIL: oracles gate');
    for (const f of failures) console.error(`  - ${f}`);
    process.exit(1);
  }
  console.log(`\nPASS: ${spec.oracles.length} 个 oracle 全部在线，参考实现仅 test 作用域`);
}