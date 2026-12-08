#!/usr/bin/env node
// 变异测试 — 逐条注入缺陷 → 跑全量测试 → KILLED/SURVIVED → 恢复 → 汇总。
// Mutation testing: mutate a source line, run the full suite, classify
// KILLED/SURVIVED, restore, then print the summary.
//
// 用法：node scripts/mutation_test.mjs
// 回归红线：killed == total（击杀率 100%）

import { spawnSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

const ROOT = fileURLToPath(new URL('..', import.meta.url));

const MUTATIONS = [
  {
    id: 'M01',
    file: 'char/char.mbt',
    old: "ch == expected",
    new: "ch != expected",
    desc: "char comparator inverted",
  },
  {
    id: 'M02',
    file: 'core/core.mbt',
    old: "offset >= self.chars.length()",
    new: "offset > self.chars.length()",
    desc: "EOF boundary loosened",
  },
  {
    id: 'M03',
    file: 'core/core.mbt',
    old: "String::from_array(chars[ctx_start:ctx_end])",
    new: "String::from_array(chars[ctx_start:ctx_start])",
    desc: "error snippet window collapsed",
  },
  {
    id: 'M04',
    file: 'branch/branch.mbt',
    old: "expected=\"any choice\"",
    new: "expected=\"any\"",
    desc: "empty choice label weakened",
  },
  {
    id: 'M05',
    file: 'branch/branch.mbt',
    old: "      @core.Failure(_) => {\n        state.offset = saved_offset\n        state.pos = saved_pos\n        @core.Success((), state)\n      }",
    new: "      @core.Failure(_) => @core.Failure(@core.ParseError::at(pos=state.pos, expected=label))",
    desc: "not_followed_by success branch removed",
  },
  {
    id: 'M06',
    file: 'sequence/sequence.mbt',
    old: "          @core.Success([], state)",
    new: "          @core.Failure(@core.ParseError::at(pos=state.pos, expected=\"sep_by\"))",
    desc: "sep_by zero-match success removed",
  },
  {
    id: 'M07',
    file: 'sequence/chain.mbt',
    old: "  if max_remaining <= 0 {",
    new: "  if max_remaining < -1 {",
    desc: "count_min_max upper bound removed",
  },
  {
    id: 'M08',
    file: 'core/parser_like.mbt',
    old: "        if err.committed() {\n          Failure(err)\n        } else {\n          Success(default, state)\n        }",
    new: "        Failure(err)",
    desc: "poption fallback removed",
  },
  {
    id: 'M09',
    file: 'astrolabe.mbt',
    old: "  p.parse_full_raise(input)",
    new: "  p.parse_raise(input)",
    desc: "facade parse_full_raise loses full-consumption",
  },
  {
    id: 'M10',
    file: 'core/core.mbt',
    old: "        Err(ParseError::at(pos=st.pos, expected=\"end of input\"))",
    new: "        Ok(value)",
    desc: "parse_full accepts trailing input",
  },
  {
    id: 'M11',
    file: 'core/core.mbt',
    old: "    if !out.contains(item) {",
    new: "    if true {",
    desc: "expected_joined deduplication removed",
  },
  {
    id: 'M12',
    file: 'core/core.mbt',
    old: "    Success(value, st) => Ok((value, String::from_array(st.chars[st.offset:])))",
    new: "    Success(value, st) => Ok((value, String::from_array(st.chars[0:])))",
    desc: "parse_prefix tail slice starts at 0",
  },
  {
    id: 'M13',
    file: 'sequence/sequence.mbt',
    old: "            state.offset = saved_offset\n            state.pos = saved_pos\n            @core.Success(acc, state)",
    new: "            @core.Success(acc, state)",
    desc: "sep_by keeps the dangling separator consumed",
  },
  {
    id: 'M14',
    file: 'sequence/sequence.mbt',
    old: "        many1_step(p, st, acc)\n      }\n    }\n    @core.Failure(err) =>\n      if err.committed() {\n        @core.Failure(err)",
    new: "        many1_step(p, st, acc)\n      }\n    }\n    @core.Failure(err) =>\n      if err.committed() {\n        @core.Success(acc, state)",
    desc: "many1 swallows committed failures mid-loop",
  },
  {
    id: 'M15',
    file: 'sequence/sequence.mbt',
    old: "            match (p3.run)(st2) {\n              @core.Failure(err) => @core.Failure(err.commit())\n              @core.Success(c, st3) => @core.Success((a, b, c), st3)",
    new: "            match (p3.run)(st2) {\n              @core.Failure(err) => @core.Failure(err)\n              @core.Success(c, st3) => @core.Success((a, b, c), st3)",
    desc: "seq3 third failure loses commitment",
  },
  {
    id: 'M16',
    file: 'sequence/chain.mbt',
    old: "        @core.Failure(err) => @core.Failure(err.commit())\n        @core.Success(rhs, st3) => chainl1_step(p, op, f(acc, rhs), st3)",
    new: "        @core.Failure(err) => @core.Failure(err)\n        @core.Success(rhs, st3) => chainl1_step(p, op, f(acc, rhs), st3)",
    desc: "chainl1 missing right operand stays uncommitted",
  },
  {
    id: 'M17',
    file: 'core/core.mbt',
    old: "  for i in start..<end {\n    if self.chars[i] == '\\n' {",
    new: "  for i in start..<end {\n    if self.chars[i] == '\\r' {",
    desc: "advance_by treats CR instead of LF as a line break",
  },
  {
    id: 'M18',
    file: 'core/core.mbt',
    old: "      line = line + 1\n      column = 1",
    new: "      line = line + 1\n      column = 0",
    desc: "advance_by resets column to 0 (1-based invariant broken)",
  },
  {
    id: 'M19',
    file: 'core/core.mbt',
    old: "  self.pos = { line, column, offset: end, }",
    new: "  self.pos = { line, column, offset: start, }",
    desc: "advance_by leaves pos.offset at the start of the range",
  },
  {
    id: 'M20',
    file: 'char/char.mbt',
    old: "    let mut matched = start + len <= total",
    new: "    let mut matched = start + len < total",
    desc: "string() rejects a literal ending exactly at EOF",
  },
  {
    id: 'M21',
    file: 'char/char.mbt',
    old: "          if state.chars[start + i] !=\n            expected.get_char(i).unwrap_or('\\u{FFFD}') {",
    new: "          if state.chars[start + i] !=\n            expected.get_char(0).unwrap_or('\\u{FFFD}') {",
    desc: "string() BMP fast path compares every position against code point 0",
  },
  {
    id: 'M22',
    file: 'char/char.mbt',
    old: "        matched = state.slice(start, start + len) == expected",
    new: "        matched = state.slice(start, start + len - 1) == expected",
    desc: "string() non-BMP fallback compares a truncated slice",
  },
  {
    id: 'M23',
    file: 'char/char.mbt',
    old: "  while i < total {\n    if pred(state.chars[i]) {",
    new: "  while i < total - 1 {\n    if pred(state.chars[i]) {",
    desc: "take_while_step drops the last character of a run",
  },
];

function run(cmd) {
  const r = spawnSync(cmd, {
    shell: true,
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
    cwd: ROOT,
  });
  return { code: r.status ?? 1, out: `${r.stdout ?? ''}${r.stderr ?? ''}` };
}

console.log('=== baseline ===');
const base = run('moon test --target native');
if (base.code !== 0) {
  console.error('baseline tests are red; fix before mutation testing');
  process.exit(1);
}

let killed = 0;
let survived = 0;
let skipped = 0;
const results = [];

for (const m of MUTATIONS) {
  const path = join(ROOT, m.file);
  const original = readFileSync(path, 'utf8');
  const hits = original.split(m.old).length - 1;
  if (hits !== 1) {
    skipped++;
    results.push(`${m.id}: SKIPPED (pattern occurrences=${hits}) — ${m.desc}`);
    continue;
  }
  writeFileSync(path, original.replace(m.old, m.new), 'utf8');
  const res = run('moon test --target native');
  writeFileSync(path, original, 'utf8');
  if (res.code === 0) {
    survived++;
    results.push(`${m.id}: SURVIVED — ${m.desc}`);
  } else {
    killed++;
    results.push(`${m.id}: KILLED — ${m.desc}`);
  }
}

const finalRes = run('moon test --target native');
for (const r of results) console.log(r);
console.log('=== mutation summary ===');
console.log(`killed=${killed} survived=${survived} skipped=${skipped} total=${MUTATIONS.length}`);
if (finalRes.code !== 0) {
  console.error('WARNING: baseline tests failing after restore — manual check needed');
  process.exit(1);
}
if (survived > 0 || skipped > 0) {
  console.error('FAIL: survived/skipped mutations above zero');
  process.exit(1);
}
console.log('PASS: all mutations killed');