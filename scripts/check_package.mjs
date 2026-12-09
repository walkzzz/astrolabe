#!/usr/bin/env node
// check_package.mjs — 打包门禁：验证 `moon package` 真能产出完整、自洽、无冗余的发布包。
//
// 为什么需要：check_release_ready 的 16 步里没有任何一步碰过打包。`moon test` 全绿只说明源码能跑，
// 不说明 registry 会接受这份包 —— moon.mod 的 metadata 字段、LICENSE/README 是否随包、
// 每个 .mbt 是否都进了 zip、包里有没有混进 _build 之类的垃圾，全都是发布当天才会暴露。
//
// 判据（PKG1–PKG9）：
//   PKG1 `moon package` 退出码 0（--reuse 时改为校验已有 zip 是否比所有源文件新）
//   PKG2 zip 可解析、条目数 > 0
//   PKG3 根目录有 moon.mod / LICENSE / README.md
//   PKG4 moon.mod 关键字段非空（name / version / readme / license / description）
//   PKG5 完整性：仓库里每个 .mbt 与 moon.pkg(/.json) 都出现在包里
//   PKG6 无 _build/、.git/、.cov/、node_modules/ 前缀
//   PKG7 体量上限（未压缩 ≤ 4 MiB、条目 ≤ 300），抓"误把大文件打进包"
//   PKG8 无 0 字节条目
//   PKG9 源文件无 UTF-8 BOM —— Windows 编辑器存盘带 BOM 时 `moon` 直接报
//        "Lexing error at 0..3"，且报错点看着像与内容无关，排起来很费时间
//
// 用法：
//   node scripts/check_package.mjs            # 跑 moon package 后校验（约 50 秒）
//   node scripts/check_package.mjs --reuse    # 只校验已有 zip（zip 比源文件旧时仍会重打）
//   node scripts/check_package.mjs --json     # 机读输出，不写 docs/package.json
//
// 调 moon 用 shell:false：Windows 上是 moon.exe，直接 spawn 可解析；shell:true 会触发 DEP0190。
import { spawnSync } from 'node:child_process';
import { readFileSync, writeFileSync, existsSync, statSync, readdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join, relative, sep } from 'node:path';

const ROOT = fileURLToPath(new URL('..', import.meta.url));
const ZIP_DIR = join(ROOT, '_build', 'publish');
const SNAPSHOT = join(ROOT, 'docs', 'package.json');

const MAX_UNCOMPRESSED = 4 * 1024 * 1024;
const MAX_ENTRIES = 300;
const FORBIDDEN_PREFIXES = ['_build/', '.git/', '.cov/', 'node_modules/'];

const argv = process.argv.slice(2);
const REUSE = argv.includes('--reuse');
const JSON_OUT = argv.includes('--json');
const MOON = 'moon'; // Windows 上是 moon.exe，直接 spawn 即可；shell:true 会触发 DEP0190 且参数不转义

function readMoonMod() {
  const text = readFileSync(join(ROOT, 'moon.mod'), 'utf8');
  const out = {};
  for (const line of text.split(/\r?\n/)) {
    const m = line.match(/^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*"(.*)"\s*$/);
    if (m) out[m[1]] = m[2];
  }
  return out;
}

// 极简 zip 中央目录解析：只需要条目名与未压缩大小，避免依赖外部 unzip。
function readZip(buf) {
  const EOCD = 0x06054b50;
  let eocd = -1;
  const floor = Math.max(0, buf.length - 65557);
  for (let i = buf.length - 22; i >= floor; i--) {
    if (buf.readUInt32LE(i) === EOCD) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw new Error('找不到 zip EOCD 记录，文件可能损坏');
  const count = buf.readUInt16LE(eocd + 10);
  let off = buf.readUInt32LE(eocd + 16);
  const entries = [];
  for (let i = 0; i < count; i++) {
    if (buf.readUInt32LE(off) !== 0x02014b50) throw new Error(`中央目录第 ${i} 项签名不对`);
    const uncompressed = buf.readUInt32LE(off + 24);
    const nameLen = buf.readUInt16LE(off + 28);
    const extraLen = buf.readUInt16LE(off + 30);
    const commentLen = buf.readUInt16LE(off + 32);
    const name = buf.toString('utf8', off + 46, off + 46 + nameLen);
    entries.push({ name, uncompressed });
    off += 46 + nameLen + extraLen + commentLen;
  }
  return entries;
}

function listSources() {
  const skipDirs = new Set(['_build', '.git', '.cov', '.mooncakes', 'node_modules', 'target']);
  const out = [];
  (function walk(dir) {
    for (const ent of readdirSync(dir, { withFileTypes: true })) {
      if (ent.isDirectory()) {
        if (!skipDirs.has(ent.name)) walk(join(dir, ent.name));
        continue;
      }
      if (/\.mbt$/.test(ent.name) || ent.name === 'moon.pkg' || ent.name === 'moon.pkg.json') {
        out.push(relative(ROOT, join(dir, ent.name)).split(sep).join('/'));
      }
    }
  })(ROOT);
  return out;
}

function newestMtime(files) {
  let t = 0;
  for (const f of files) {
    const m = statSync(join(ROOT, f)).mtimeMs;
    if (m > t) t = m;
  }
  return t;
}

// `moon` 的解析器不接受 UTF-8 BOM（实测 `moon add` 时报 "Lexing error at 0..3"），
// 而 Windows 编辑器很容易在存盘时加上它。这里把 moon.mod 与所有源文件都扫一遍。
function bomViolations() {
  const targets = ['moon.mod', ...listSources()];
  const bad = [];
  for (const f of targets) {
    const head = readFileSync(join(ROOT, f)).subarray(0, 3);
    if (head.length === 3 && head[0] === 0xef && head[1] === 0xbb && head[2] === 0xbf) bad.push(f);
  }
  return bad;
}

const mod = readMoonMod();
const results = [];
const add = (id, desc, ok, evidence) => results.push({ id, desc, ok, evidence });

const zipName = `${(mod.name || 'unknown').replace('/', '-')}-${mod.version || '0.0.0'}.zip`;
const zipPath = join(ZIP_DIR, zipName);
const sources = listSources();

// PKG2–PKG9 是纯函数：给定 zip 条目、源文件清单与 BOM 违例列表就能判定，
// 因此可以脱离 `moon package` 自测。
function evaluate(entries, sources, modMeta, bomViolations = []) {
  const out = [];
  const push = (id, desc, ok, evidence) => out.push({ id, desc, ok, evidence });
  const names = new Set(entries.map((e) => e.name));

  push('PKG2', 'zip 可解析且非空', entries.length > 0, { entries: entries.length });

  const needRoot = ['moon.mod', 'LICENSE', 'README.md'];
  push('PKG3', '根目录含 moon.mod / LICENSE / README.md', needRoot.every((n) => names.has(n)), {
    missing: needRoot.filter((n) => !names.has(n)),
  });

  const metaFields = ['name', 'version', 'readme', 'license', 'description'];
  const emptyFields = metaFields.filter((f) => !modMeta[f] || !modMeta[f].trim());
  push('PKG4', 'moon.mod 关键字段齐全（name/version/readme/license/description）', emptyFields.length === 0, {
    missing: emptyFields,
    name: modMeta.name,
    version: modMeta.version,
    license: modMeta.license,
  });

  const missing = sources.filter((s) => !names.has(s));
  push('PKG5', '仓库内 .mbt / moon.pkg 全部进包', missing.length === 0, {
    sources: sources.length,
    missingCount: missing.length,
    missing: missing.slice(0, 12),
  });

  const bad = entries.filter((e) => FORBIDDEN_PREFIXES.some((p) => e.name.startsWith(p)));
  push('PKG6', '包内无 _build/.git/.cov/node_modules', bad.length === 0, {
    offending: bad.slice(0, 8).map((e) => e.name),
  });

  const uncompressed = entries.reduce((a, e) => a + e.uncompressed, 0);
  push(
    'PKG7',
    `体量在预算内（未压缩 ≤ ${MAX_UNCOMPRESSED / 1024 / 1024} MiB，条目 ≤ ${MAX_ENTRIES}）`,
    uncompressed <= MAX_UNCOMPRESSED && entries.length <= MAX_ENTRIES,
    { uncompressed, entries: entries.length },
  );

  const zeros = entries.filter((e) => e.uncompressed === 0).map((e) => e.name);
  push('PKG8', '无 0 字节条目', zeros.length === 0, { zeroByte: zeros.slice(0, 8) });

  push('PKG9', '源文件无 UTF-8 BOM', bomViolations.length === 0, {
    offending: bomViolations.slice(0, 8),
  });
  return out;
}

// 自测：用合成条目验证每个判据真的会红。放在跑 `moon package` 之前，几秒内完成。
if (argv.includes('--self-test')) {
  const healthy = [
    { name: 'moon.mod', uncompressed: 645 },
    { name: 'LICENSE', uncompressed: 1070 },
    { name: 'README.md', uncompressed: 12000 },
    { name: 'core/core.mbt', uncompressed: 20000 },
  ];
  const srcs = ['core/core.mbt'];
  const meta = { name: 'walkzzz/astrolabe', version: '0.6.2', readme: 'README.md', license: 'MIT', description: 'x' };
  const cases = [
    ['healthy', healthy, srcs, meta, true],
    ['missing a source .mbt', healthy, ['core/core.mbt', 'char/char.mbt'], meta, false],
    ['ships _build junk', [...healthy, { name: '_build/publish/x.zip', uncompressed: 100 }], srcs, meta, false],
    ['missing LICENSE', healthy.filter((e) => e.name !== 'LICENSE'), srcs, meta, false],
    ['empty metadata', healthy, srcs, { ...meta, license: '' }, false],
    ['zero-byte entry', [...healthy, { name: 'char/char.mbt', uncompressed: 0 }], srcs, meta, false],
    ['bloated (> 4 MiB)', [...healthy, { name: 'docs/big.bin', uncompressed: MAX_UNCOMPRESSED + 1 }], srcs, meta, false],
    ['BOM in moon.mod', healthy, srcs, meta, false, ['moon.mod']],
  ];
  let bad = 0;
  for (const [label, entries, s, m, want, bom] of cases) {
    const res = evaluate(entries, s, m, bom ?? []);
    const got = res.every((r) => r.ok);
    const ok = got === want;
    if (!ok) bad++;
    console.log(`  ${ok ? 'ok  ' : 'FAIL'} self-test ${label.padEnd(24)} pass=${got} want=${want}`);
  }
  console.log(bad === 0 ? '\nPASS: package gate self-test' : `\nFAIL: ${bad} self-test case(s)`);
  process.exit(bad === 0 ? 0 : 1);
}

let ranPackage = false;
let pkgError = '';
const zipExists = existsSync(zipPath);
const zipIsFresh = zipExists && statSync(zipPath).mtimeMs >= newestMtime(sources);
if (!REUSE || !zipIsFresh) {
  const p = spawnSync(MOON, ['package'], { cwd: ROOT, encoding: 'utf8' });
  ranPackage = p.status === 0;
  if (!ranPackage) pkgError = `${(p.stdout || '') + (p.stderr || '') + (p.error ? p.error.message : '')}`.trim().slice(-800);
}

add('PKG1', 'moon package 成功（或复用一份比所有源文件都新的包）', ranPackage || zipIsFresh, {
  ranPackage,
  reused: !ranPackage && zipIsFresh,
  error: pkgError || undefined,
});

let zipInfo = null;
if (!existsSync(zipPath)) {
  add('PKG2', 'zip 可解析且非空', false, { zip: zipName, exists: false });
  finish();
} else {
  const buf = readFileSync(zipPath);
  let entries = [];
  let parseError = '';
  try {
    entries = readZip(buf);
  } catch (e) {
    parseError = e.message;
  }

  for (const r of evaluate(entries, sources, mod, bomViolations())) {
    if (r.id === 'PKG2') r.evidence = { ...r.evidence, zip: zipName, zipBytes: buf.length, error: parseError || undefined };
    results.push(r);
  }

  zipInfo = { buf, entries, uncompressed: entries.reduce((a, e) => a + e.uncompressed, 0) };
  finish();
}

function finish() {
  const failed = results.filter((r) => !r.ok);
  if (!JSON_OUT) {
    for (const r of results) {
      console.log(`  ${r.ok ? 'ok  ' : 'FAIL'} ${r.id.padEnd(5)} ${r.desc}`);
      if (!r.ok) console.log(`        ${JSON.stringify(r.evidence)}`);
    }
    if (zipInfo) {
      console.log(
        `  note  ${zipName}：${zipInfo.entries.length} 条目，`
          + `压缩后 ${(zipInfo.buf.length / 1024).toFixed(1)} KB，未压缩 ${(zipInfo.uncompressed / 1024).toFixed(1)} KB`,
      );
    }
    console.log(
      failed.length === 0
        ? '\n=== package gate: PASS ==='
        : `\n=== package gate: FAIL · ${failed.map((r) => r.id).join(', ')} ===`,
    );
  }

  const snapshot = {
    schema: 'package@1',
    updated: new Date().toISOString().slice(0, 10),
    name: mod.name || null,
    version: mod.version || null,
    license: mod.license || null,
    zip: zipName,
    zipBytes: zipInfo ? zipInfo.buf.length : null,
    entries: zipInfo ? zipInfo.entries.length : null,
    uncompressedBytes: zipInfo ? zipInfo.uncompressed : null,
    checks: results.map((r) => ({ id: r.id, ok: r.ok })),
    ok: failed.length === 0,
  };
  if (JSON_OUT) console.log(JSON.stringify({ snapshot, results }, null, 2));
  else writeFileSync(SNAPSHOT, `${JSON.stringify(snapshot, null, 2)}\n`, 'utf8');

  if (failed.length > 0) process.exitCode = 1;
}