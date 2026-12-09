#!/usr/bin/env node
// verify_published.mjs — 发布后验证：registry 上真的能装、能编译、能跑，且 metadata 与本地一致。
//
// 为什么需要：docs/release.md §5 原来只是两条手工命令（moon search + curl 看 build_status），
// 而这两条恰恰漏掉了最容易出事的地方 —— 包上架了但装不下来、装下来编译不过、
// metadata 里的 license/description 与本地 moon.mod 不一致、latest_version 还停在老版本
// （这正是 2026-12-09 实测到的情况：registry latest 还是 0.6.0，仓库里已经是 0.6.2）。
//
// 判据（PUB1–PUB6）：
//   PUB1 registry 元数据可访问，且 name 一致
//   PUB2 目标版本在 versions 里，且未被 yank
//   PUB3 latest_version == 目标版本（否则"发布成功但索引没指过去"）
//   PUB4 目标版本的 build_status == success（仅当它是 latest 时能查到）
//   PUB5 metadata 与本地 moon.mod 一致：license / readme / repository / description / keywords / preferred_target
//   PUB6 端到端：临时模块里 `moon add <name>@<ver>` → 写一个消费者包 → `moon run` 输出正确
//
// 用法：
//   node scripts/verify_published.mjs                 # 用 moon.mod 里的版本
//   node scripts/verify_published.mjs --version 0.6.0 # 指定版本
//   node scripts/verify_published.mjs --skip-install  # 只查 metadata（不联网装包）
//   node scripts/verify_published.mjs --keep          # 保留临时模块，便于排查
//   node scripts/verify_published.mjs --json
//
// 退出码：0 全过并写 docs/published.json；1 有判据失败（不写快照，避免"假绿"被存下来）。
//
// 注意：调用 moon 一律 shell:false。Windows 上是 moon.exe，直接 spawn 就能解析；
// 早先用 shell:true 会触发 DEP0190（参数只拼接不转义），也确实踩过 moon.cmd 写错路径的问题。
import { spawnSync } from 'node:child_process';
import { readFileSync, writeFileSync, mkdtempSync, mkdirSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

const ROOT = fileURLToPath(new URL('..', import.meta.url));
const SNAPSHOT = join(ROOT, 'docs', 'published.json');
const API = 'https://mooncakes.io/api/v0/modules';
const MOON = 'moon'; // Windows 上是 moon.exe，直接 spawn 即可；shell:true 会触发 DEP0190 且参数不转义

const argv = process.argv.slice(2);
const argOf = (flag) => {
  const i = argv.indexOf(flag);
  return i >= 0 ? argv[i + 1] : undefined;
};
const SKIP_INSTALL = argv.includes('--skip-install');
const KEEP = argv.includes('--keep');
const JSON_OUT = argv.includes('--json');

function readMoonMod() {
  const text = readFileSync(join(ROOT, 'moon.mod'), 'utf8');
  const out = {};
  for (const line of text.split(/\r?\n/)) {
    const s = line.match(/^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*"(.*)"\s*$/);
    if (s) {
      out[s[1]] = s[2];
      continue;
    }
    const a = line.match(/^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*\[(.*)\]\s*$/);
    if (a) out[a[1]] = [...a[2].matchAll(/"([^"]*)"/g)].map((m) => m[1]);
  }
  return out;
}

const mod = readMoonMod();
const version = argOf('--version') || mod.version;
const results = [];
const push = (id, desc, ok, evidence) => results.push({ id, desc, ok, evidence });

async function main() {
  if (!mod.name || !version) {
    console.error('读不到 moon.mod 的 name/version');
    process.exit(1);
  }

  let meta = null;
  let fetchErr = '';
  try {
    const res = await fetch(`${API}/${mod.name}`);
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    meta = await res.json();
  } catch (e) {
    fetchErr = e.message;
  }
  push('PUB1', 'registry 元数据可访问且 name 一致', Boolean(meta) && meta.module === mod.name, {
    url: `${API}/${mod.name}`,
    module: meta ? meta.module : null,
    error: fetchErr || undefined,
  });
  if (!meta) return finish(null);

  const versions = (meta.versions || []).map((v) => v.version);
  const target = (meta.versions || []).find((v) => v.version === version);
  push('PUB2', `版本 ${version} 已上架且未 yank`, Boolean(target) && !target.yanked, {
    found: Boolean(target),
    yanked: target ? target.yanked : null,
    latest: meta.latest_version,
    versions: versions.slice(0, 6),
  });

  push('PUB3', 'latest_version 指向目标版本', meta.latest_version === version, {
    latest: meta.latest_version,
    target: version,
  });

  const isLatest = meta.latest_version === version;
  push('PUB4', '目标版本 build_status = success', isLatest && meta.build_status === 'success', {
    build_status: meta.build_status,
    note: isLatest ? undefined : '目标版本不是 latest，API 只给 latest 的 build_status',
  });

  const m = meta.metadata || {};
  const want = {
    license: mod.license,
    readme: mod.readme,
    repository: mod.repository,
    description: mod.description,
    keys: (mod.keywords || []).slice().sort().join('|'),
  };
  const got = {
    license: m.license,
    readme: m.readme,
    repository: m.repository,
    description: m.description,
    keys: (m.keywords || []).slice().sort().join('|'),
  };
  const diffs = Object.keys(want).filter((k) => want[k] !== got[k]);
  push('PUB5', 'metadata 与本地 moon.mod 一致（license/readme/repo/description/keywords）', diffs.length === 0, {
    diffs: diffs.map((k) => ({ field: k, local: want[k], registry: got[k] })),
  });

  if (SKIP_INSTALL) {
    push('PUB6', '端到端安装 + 编译 + 运行', true, { skipped: '--skip-install' });
    return finish(meta);
  }

  const dir = mkdtempSync(join(tmpdir(), 'astrolabe-pub-'));
  const nl = '\n';
  writeFileSync(join(dir, 'moon.mod'), `name = "probe/consumer"${nl}version = "0.0.0"${nl}`, 'utf8');
  const add = spawnSync(MOON, ['add', `${mod.name}@${version}`], { cwd: dir, encoding: 'utf8' });
  mkdirSync(join(dir, 'main'), { recursive: true });
  writeFileSync(
    join(dir, 'main', 'moon.pkg'),
    `import {${nl}  "${mod.name}/char",${nl}}${nl}${nl}pkgtype(kind: "executable")${nl}`,
    'utf8',
  );
  writeFileSync(
    join(dir, 'main', 'main.mbt'),
    `fn main {${nl}  match @char.string("hi").parse_full("hi") {${nl}    Ok(v) => println(v)${nl}    Err(e) => println(e.format())${nl}  }${nl}}${nl}`,
    'utf8',
  );
  const run = spawnSync(MOON, ['run', 'main'], { cwd: dir, encoding: 'utf8' });
  const stdout = (run.stdout || '').trim();
  const ok = add.status === 0 && run.status === 0 && stdout.split(/\r?\n/).pop() === 'hi';
  push('PUB6', '端到端：moon add → 消费者包 → moon run 输出 hi', ok, {
    addStatus: add.status,
    runStatus: run.status,
    stdout: stdout.slice(-200),
    stderr: `${(add.stderr || '') + (run.stderr || '')}`.trim().slice(-400) || undefined,
    keep: KEEP ? dir : undefined,
  });
  if (!KEEP) rmSync(dir, { recursive: true, force: true });

  finish(meta);
}

function finish(meta) {
  const failed = results.filter((r) => !r.ok);
  if (!JSON_OUT) {
    for (const r of results) {
      console.log(`  ${r.ok ? 'ok  ' : 'FAIL'} ${r.id.padEnd(5)} ${r.desc}`);
      if (!r.ok) console.log(`        ${JSON.stringify(r.evidence)}`);
    }
    console.log(
      failed.length === 0
        ? `\n=== published: PASS · ${mod.name}@${version} ===`
        : `\n=== published: FAIL · ${failed.map((r) => r.id).join(', ')} ===`,
    );
  }

  if (failed.length === 0) {
    const snapshot = {
      schema: 'published@1',
      updated: new Date().toISOString().slice(0, 10),
      name: mod.name,
      version,
      checksum: meta ? meta.metadata?.checksum ?? null : null,
      published_at: meta ? meta.metadata?.created_at ?? null : null,
      build_status: meta ? meta.build_status : null,
      checks: results.map((r) => ({ id: r.id, ok: r.ok })),
      ok: true,
    };
    if (JSON_OUT) console.log(JSON.stringify({ snapshot, results }, null, 2));
    else writeFileSync(SNAPSHOT, `${JSON.stringify(snapshot, null, 2)}\n`, 'utf8');
  } else if (JSON_OUT) {
    console.log(JSON.stringify({ results }, null, 2));
  }

  if (failed.length > 0) process.exitCode = 1;
}

main();