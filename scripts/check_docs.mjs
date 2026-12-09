#!/usr/bin/env node
// check_docs.mjs — 文档数字一致性自检（最小闭环 · flutter-ohos-expert 思想 ②⑥③）
//
// 为什么需要它：badge/文档的数字全部手抄，已发生过三次漂移（badge 147→190、
// image 6526→6574、proof 5→8）。断言化根治：任何一处手抄漂移，本脚本变红。
//
// 用法：node scripts/check_docs.mjs [--self-test]
// 退出码：全绿 0；任一断言失败 1。
// 三口径：①没跑过≠通过 ②分母不猜 ③每条断言的 evidence 可第三方复算（文件路径+取值）。

import { readFile, writeFile, mkdir, rm } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const ROOT = path.resolve(import.meta.dirname, '..');

// ---- 提取器（每条带 evidence：读到的原文片段） ----
function cap(re, text, file, what) {
  const m = text.match(re);
  if (!m) throw new Error(`${what}: not found in ${file}`);
  return { value: m[1], evidence: { file, pattern: String(re), matched: m[0] } };
}

async function read(rel, root) {
  return readFile(path.join(root, rel), 'utf8');
}

function extractVersion(text) {
  const m = text.match(/^version = "([^"]+)"/m);
  if (!m) throw new Error('version not found in moon.mod');
  return m[1];
}

// ---- 断言集（id/desc/run：throw 即失败，返回即通过并携带 evidence） ----
const ASSERTIONS = [
  {
    id: 'A1', desc: 'moon.mod version == README mooncakes badge version',
    async run(root) {
      const mod = extractVersion(await read('moon.mod', root));
      const readme = await read('README.md', root);
      const badge = cap(/mooncakes-([\d.]+)-orange/, readme, 'README.md', 'mooncakes badge').value;
      if (mod !== badge) throw new Error(`moon.mod=${mod} != README badge=${badge}`);
      return { moon_mod: mod, readme_badge: badge };
    },
  },
  {
    id: 'A2', desc: 'CHANGELOG 最新条目 == moon.mod version',
    async run(root) {
      const mod = extractVersion(await read('moon.mod', root));
      const cl = await read('CHANGELOG.md', root);
      // 允许顶层有 [Unreleased] 段（工具链/CI 改动先攒着，不为此专门升版本），
      // 但必须存在一个与 moon.mod 同号的条目，且 [Unreleased] 段不能是空的。
      const headings = [...cl.matchAll(/^## \[([^\]]+)\]/gm)].map((m) => m[1]);
      const hasUnreleased = headings[0] === 'Unreleased';
      const latest = hasUnreleased ? headings[1] : headings[0];
      if (!latest) throw new Error('CHANGELOG.md 里没有任何 [x.y.z] 条目');
      if (mod !== latest) throw new Error(`CHANGELOG latest=${latest} != moon.mod=${mod}`);
      if (hasUnreleased) {
        const body = cl.slice(cl.indexOf('## [Unreleased]'), cl.indexOf(`## [${latest}]`));
        if (body.replace(/## \[Unreleased\]/, '').trim().length < 20) {
          throw new Error('CHANGELOG 的 [Unreleased] 段是空的：要么写内容，要么删掉');
        }
      }
      return { moon_mod: mod, changelog_latest: latest, unreleased: hasUnreleased };
    },
  },
  {
    id: 'A3', desc: 'README badge 测试数 == AGENTS.md 元数据测试数（防手抄漂移）',
    async run(root) {
      const readme = await read('README.md', root);
      const agents = await read('AGENTS.md', root);
      const badge = cap(/tests-([\d_]+)/, readme, 'README.md', 'tests badge').value.replace(/_/g, '');
      const agentsN = cap(/(\d+) 测试 × 4 后端/, agents, 'AGENTS.md', 'agents tests').value;
      if (badge !== agentsN) throw new Error(`README badge=${badge} != AGENTS.md=${agentsN}`);
      return { readme_badge: badge, agents: agentsN };
    },
  },
  {
    id: 'A4', desc: 'README 文档表引用的 docs/*.md 全部存在（防死链）',
    async run(root) {
      const readme = await read('README.md', root);
      const links = [...readme.matchAll(/\]\((docs\/[\w.-]+\.md)\)/g)].map(m => m[1]);
      const missing = links.filter(f => !existsSync(path.join(root, f)));
      if (missing.length) throw new Error(`missing docs: ${missing.join(', ')}`);
      return { checked: links.length, files: links };
    },
  },
  {
    id: 'A5', desc: 'proof.mbt 证明函数数 == formal-spec 的 7 条属性表',
    async run(root) {
      const proof = await read('proof/proof.mbt', root);
      const n = (proof.match(/^pub fn/gm) || []).length;
      const spec = await read('docs/formal-spec.md', root);
      const rows = (spec.match(/^\| (?:P|I)\d/gm) || []).length;
      if (n !== 7) throw new Error(`proof/proof.mbt pub fn=${n} != 7`);
      if (rows !== 7) throw new Error(`formal-spec 属性行=${rows} != 7`);
      if (!spec.includes('seven proof functions')) throw new Error('formal-spec 缺少 "seven proof functions" 声明');
      if (spec.includes('178 tests')) throw new Error('formal-spec 残留旧测试数 178');
      return { proof_fns: n, spec_rows: rows };
    },
  },
  {
    id: 'A6', desc: '覆盖率门槛脚本存在（core 100%）且 CI 引用',
    async run(root) {
      const cov = await read('scripts/check_coverage.mjs', root);
      const min = cap(/const CORE_MIN = ([\d.]+)/, cov, 'scripts/check_coverage.mjs', 'CORE_MIN').value;
      if (min !== '100.0') throw new Error(`CORE_MIN=${min} != 100.0`);
      const ci = await read('.github/workflows/ci.yml', root);
      if (!ci.includes('node scripts/check_coverage.mjs')) throw new Error('CI 未引用 check_coverage.mjs');
      return { core_min: min };
    },
  },
  {
    id: 'A7', desc: '测试数三处一致（README badge / AGENTS / assessment）',
    async run(root) {
      const readme = await read('README.md', root);
      const agents = await read('AGENTS.md', root);
      const assess = await read('docs/assessment.md', root);
      const a = cap(/tests-([\d_]+)/, readme, 'README.md', 'tests badge').value.replace(/_/g, '');
      const b = cap(/(\d+) 测试 × 4 后端/, agents, 'AGENTS.md', 'agents tests').value;
      const c = cap(/(\d+) \/ (\d+) × 4 后端/, assess, 'docs/assessment.md', 'assessment tests').value;
      if (a !== b || b !== c) throw new Error(`README=${a} AGENTS=${b} assessment=${c}`);
      return { tests: a };
    },
  },
  {
    id: 'A8', desc: 'README mutation 徽章 == mutation_test.mjs 变异体数量（门禁资产防漂移）',
    async run(root) {
      const readme = await read('README.md', root);
      const script = await read('scripts/mutation_test.mjs', root);
      const raw = cap(/mutation-(\d+%2F\d+)%20KILLED/, readme, 'README.md', 'mutation badge').value;
      const [killed, total] = raw.split('%2F').map(Number);
      const cov = JSON.parse(await read('docs/coverage.json', root));
      const n = (script.match(/^    id: 'M\d+'/gm) || []).length;
      const truth = cov.mutation.total;
      if (killed !== n || total !== n) throw new Error(`README mutation=${killed}/${total} != mutants=${n}`);
      if (truth !== n) throw new Error(`coverage.json mutation.total=${truth} != mutants=${n}`);
      return { mutants: n, badge: raw };
    },
  },
  {
    id: 'A9', desc: 'README 正文测试数 == docs/coverage.json 真值（防正文手抄漂移）',
    async run(root) {
      const readme = await read('README.md', root);
      const cov = JSON.parse(await read('docs/coverage.json', root));
      const expected = String(cov.tests.per_backend);
      const prose = [...readme.matchAll(/(\d+) (?:项测试|tests)/g)].map((m) => m[1]);
      const bad = prose.filter((v) => v !== expected);
      if (!prose.length) throw new Error('README 正文未找到测试数声明');
      if (bad.length) throw new Error(`README 正文测试数 ${[...new Set(bad)].join(',')} != ${expected}`);
      return { tests: expected, occurrences: prose.length };
    },
  },
  {
    id: 'A10', desc: '新增质量脚本已接入 CI（metrics / diff coverage / flaky / oracles / 跨语言差分 / 规模）',
    async run(root) {
      const ci = await read('.github/workflows/ci.yml', root);
      const need = [
        'scripts/metrics.mjs',
        'scripts/check_diff_coverage.mjs',
        'scripts/check_flaky.mjs',
        'scripts/check_oracles.mjs',
        'scripts/cross_json_diff.mjs',
        'scripts/check_scale.mjs',
      ];
      const missing = need.filter((x) => !ci.includes(x));
      if (missing.length) throw new Error(`CI 未引用: ${missing.join(', ')}`);
      return { wired: need };
    },
  },
  {
    id: 'A11', desc: '覆盖率口径五处一致（README / assessment / test-control-system / testing-strategy / index.html == coverage.json）',
    async run(root) {
      const cov = JSON.parse(await read('docs/coverage.json', root));
      const want = `${cov.coverage.covered}/${cov.coverage.total}`;
      const files = [
        'README.md',
        'docs/assessment.md',
        'docs/test-control-system.md',
        'docs/testing-strategy.md',
        'docs/index.html',
      ];
      const missing = [];
      const hits = {};
      for (const file of files) {
        const text = await read(file, root);
        const n = text.split(want).length - 1;
        hits[file] = n;
        if (n === 0) missing.push(file);
      }
      if (missing.length) throw new Error(`覆盖率口径 ${want} 缺失于: ${missing.join(', ')}`);
      return { canonical: want, hits };
    },
  },
  {
    id: 'A12', desc: 'docs/index.html 三张统计卡（测试数 / 覆盖率 / 变异）== coverage.json 真值',
    async run(root) {
      const cov = JSON.parse(await read('docs/coverage.json', root));
      const html = await read('docs/index.html', root);
      const tests = String(cov.tests.per_backend);
      const want = `${cov.coverage.covered}/${cov.coverage.total}`;
      const killed = String(cov.mutation.killed);
      const total = String(cov.mutation.total);
      const checks = [
        ['测试统计卡', /<strong>(\d+) × 4<\/strong>/],
        ['覆盖率统计卡', /<span>覆盖率（(\d+\/\d+) 核心）<\/span>/],
        ['变异统计卡', /<strong>(\d+) \/ (\d+)<\/strong><span>变异点 KILLED/],
      ];
      const got = {};
      for (const [what, re] of checks) {
        const m = html.match(re);
        if (!m) throw new Error(`${what}: 未在 docs/index.html 找到`);
        got[what] = m.slice(1).join('/');
      }
      if (got['测试统计卡'] !== tests) throw new Error(`测试统计卡=${got['测试统计卡']} != ${tests}`);
      if (got['覆盖率统计卡'] !== want) throw new Error(`覆盖率统计卡=${got['覆盖率统计卡']} != ${want}`);
      if (got['变异统计卡'] !== `${killed}/${total}`) {
        throw new Error(`变异统计卡=${got['变异统计卡']} != ${killed}/${total}`);
      }
      return { tests, coverage: want, mutation: `${killed}/${total}` };
    },
  },

  {
    id: 'A13', desc: '打包/发布快照不落后于 moon.mod（docs/package.json / docs/published.json）',
    async run(root) {
      const mod = await read('moon.mod', root);
      const version = (mod.match(/^\s*version\s*=\s*"([^"]+)"/m) || [])[1];
      if (!version) throw new Error('moon.mod 里找不到 version');
      const seen = {};
      for (const file of ['docs/package.json', 'docs/published.json']) {
        let raw;
        try {
          raw = await read(file, root);
        } catch {
          seen[file] = 'absent';
          continue;
        }
        const snap = JSON.parse(raw);
        if (snap.ok !== true) {
          throw new Error(`${file}: ok=${snap.ok}（快照记着失败状态，说明生成它的门禁当时是红的）`);
        }
        if (snap.version !== version) {
          throw new Error(`${file}: version=${snap.version} != moon.mod ${version}（版本动了但快照没重生成）`);
        }
        seen[file] = snap.version;
      }
      return { moonMod: version, snapshots: seen };
    },
  },

];

// ---- 主流程 ----
async function runAssertions(root) {
  const results = [];
  for (const a of ASSERTIONS) {
    try {
      const evidence = await a.run(root);
      results.push({ id: a.id, desc: a.desc, ok: true, evidence });
    } catch (e) {
      results.push({ id: a.id, desc: a.desc, ok: false, fail: String(e.message) });
    }
  }
  const failed = results.filter(r => !r.ok).length;
  return { schema: 'check_docs@1', root, total: results.length, failed, results };
}

// ---- 负向自测（思想③：每条断言配"本应被拒绝"的 fixture，断言必须触发红） ----
async function selfTest() {
  const tmp = path.join(os.tmpdir(), `checkdocs-selftest-${Date.now()}`);
  await mkdir(path.join(tmp, 'docs'), { recursive: true });
  const out = [];
  const assertThrows = async (id, fixture, expectId) => {
    const r = await runAssertions(fixture);
    const hit = r.results.find(x => x.id === expectId);
    if (!hit || hit.ok !== false) throw new Error(`${id}: expected assertion ${expectId} to FAIL on fixture, but it passed`);
    out.push(`${id}: OK (${expectId} correctly failed: ${String(hit.fail).slice(0, 60)})`);
  };
  try {
    // fixture：版本不一致（moon.mod=0.9.9 vs badge=0.5.0）
    await writeFile(path.join(tmp, 'moon.mod'), 'name = "walkzzz/astrolabe"\n\nversion = "0.9.9"\n\nlicense = "MIT"\n');
    await writeFile(path.join(tmp, 'README.md'),
      '[![mooncakes.io](https://img.shields.io/badge/mooncakes-0.5.0-orange)](x)\n\n' +
      '[![tests](https://img.shields.io/badge/tests-190×4-green)]()\n\n' +
      '| [文档](docs/api.md) | x |\n');
    await writeFile(path.join(tmp, 'CHANGELOG.md'), '## [0.5.0] - 2026-11-13\n');
    await writeFile(path.join(tmp, 'AGENTS.md'), '196 测试 × 4 后端全绿\n');
    await mkdir(path.join(tmp, 'docs'), { recursive: true });
    await writeFile(path.join(tmp, 'docs', 'api.md'), '# api\n');
    await assertThrows('ST1', tmp, 'A1'); // 版本不一致 → A1 必须红
    await assertThrows('ST2', tmp, 'A2'); // CHANGELOG 0.5.0 != moon.mod 0.9.9 → A2 必须红

    // fixture：badge 测试数漂移（190 vs AGENTS 196）→ A3 必须红（本仓库曾真实发生的漂移类型）
    await writeFile(path.join(tmp, 'moon.mod'), 'name = "walkzzz/astrolabe"\n\nversion = "0.5.0"\n');
    await assertThrows('ST3', tmp, 'A3');

    // 正向：一致 fixture → A2 必须绿
    await writeFile(path.join(tmp, 'moon.mod'), 'name = "walkzzz/astrolabe"\n\nversion = "0.5.0"\n');
    const okRun = await runAssertions(tmp);
    const a2 = okRun.results.find(x => x.id === 'A2');
    if (!a2 || !a2.ok) throw new Error('ST4: expected A2 to PASS on consistent fixture');
    out.push('ST4: OK (A2 passed on consistent fixture)');

    // 负向：文档死链 → A4 必须红
    await writeFile(path.join(tmp, 'README.md'),
      '[![mooncakes.io](https://img.shields.io/badge/mooncakes-0.5.0-orange)](x)\n\n' +
      '[![tests](https://img.shields.io/badge/tests-190×4-green)]()\n\n' +
      '| [坏链](docs/ghost.md) | x |\n');
    await writeFile(path.join(tmp, 'AGENTS.md'), '190 测试 × 4 后端全绿\n');
    await assertThrows('ST5', tmp, 'A4');

    // 负向：覆盖率口径漂移（README 写 645/645，真值 655/655）→ A11 必须红
    await mkdir(path.join(tmp, 'docs'), { recursive: true });
    await writeFile(path.join(tmp, 'docs', 'coverage.json'), JSON.stringify({
      tests: { per_backend: 4, backends: 4, total: 16 },
      coverage: { covered: 655, total: 655 },
      mutation: { killed: 3, total: 3 },
    }));
    await writeFile(path.join(tmp, 'README.md'),
      '[![mooncakes.io](https://img.shields.io/badge/mooncakes-0.5.0-orange)](x)\n\n' +
      '[![tests](https://img.shields.io/badge/tests-4%20%C3%97%204%20backends-green)]()\n\n' +
      '覆盖率 100%（645/645）\n');
    await writeFile(path.join(tmp, 'docs', 'assessment.md'), '覆盖率 655/655\n');
    await writeFile(path.join(tmp, 'docs', 'test-control-system.md'), '655/655\n');
    await writeFile(path.join(tmp, 'docs', 'testing-strategy.md'), '655/655\n');
    await writeFile(path.join(tmp, 'docs', 'index.html'),
      '<strong>4 × 4</strong><span>覆盖率（655/655 核心）</span>' +
      '<strong>3 / 3</strong><span>变异点 KILLED</span>\n');
    await assertThrows('ST6', tmp, 'A11');

    // 负向：统计卡测试数漂移（386 vs 4）→ A12 必须红（A11 仍绿，证明两条断言互相独立）
    await writeFile(path.join(tmp, 'docs', 'index.html'),
      '<strong>386 × 4</strong><span>覆盖率（655/655 核心）</span>' +
      '<strong>3 / 3</strong><span>变异点 KILLED</span>\n');
    await assertThrows('ST7', tmp, 'A12');

    // 负向：[Unreleased] 段是空的 → A2 必须红（允许暂存，但不允许挂个空壳）
    await writeFile(path.join(tmp, 'moon.mod'), 'name = "walkzzz/astrolabe"\n\nversion = "0.5.0"\n');
    await writeFile(path.join(tmp, 'CHANGELOG.md'),
      '# Changelog\n\n## [Unreleased]\n\n## [0.5.0] - 2026-01-01\n\n- 已发布的内容\n');
    await assertThrows('ST8', tmp, 'A2');

    // 正向：[Unreleased] 有内容且下面有同号条目 → A2 必须绿
    await writeFile(path.join(tmp, 'CHANGELOG.md'),
      '# Changelog\n\n## [Unreleased]\n\n- 下一版待发布的内容（脚本/CI 改动先攒着）\n\n## [0.5.0] - 2026-01-01\n\n- 已发布的内容\n');
    const okRunU = await runAssertions(tmp);
    const a2u = okRunU.results.find((a) => a.id === 'A2');
    if (!a2u || !a2u.ok) throw new Error('ST9: expected A2 to PASS with a non-empty [Unreleased] section');
    out.push('ST9: OK (A2 accepted a non-empty [Unreleased] head)');

    // 负向：打包快照的版本落后于 moon.mod（0.4.0 vs 0.5.0）→ A13 必须红
    await writeFile(path.join(tmp, 'docs', 'package.json'),
      JSON.stringify({ schema: 'package@1', version: '0.4.0', ok: true }));
    await assertThrows('ST10', tmp, 'A13');

    // 正向：快照版本对齐、ok=true → A13 必须绿
    await writeFile(path.join(tmp, 'docs', 'package.json'),
      JSON.stringify({ schema: 'package@1', version: '0.5.0', ok: true }));
    const okRunP = await runAssertions(tmp);
    const a13 = okRunP.results.find((x) => x.id === 'A13');
    if (!a13 || !a13.ok) throw new Error('ST11: expected A13 to PASS on aligned snapshot');
    out.push('ST11: OK (A13 passed on aligned package snapshot)');
  } finally {
    await rm(tmp, { recursive: true, force: true });
  }
  return { schema: 'check_docs-selftest@1', assertions: out };
}

// ---- 入口 ----
const selftest = process.argv.includes('--self-test');
if (selftest) {
  const r = await selfTest().catch(e => { console.error(String(e.message)); process.exit(1); });
  console.log(JSON.stringify({ ok: true, ...r }, null, 2));
  process.exit(0);
} else {
  const r = await runAssertions(ROOT);
  console.log(JSON.stringify(r, null, 2));
  process.exit(r.failed === 0 ? 0 : 1);
}
