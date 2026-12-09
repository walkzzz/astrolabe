#!/usr/bin/env node
// check_release_ready.mjs — 发布前门禁一条命令跑完（对应 docs/release.md §3 清单）
//
// 用法：
//   node scripts/check_release_ready.mjs              # 全量（含慢项，约 8-12 分钟）
//   node scripts/check_release_ready.mjs --skip-slow  # 只跑快项（约 1 分钟）
//   node scripts/check_release_ready.mjs --json       # 机读输出
//
// 每条都是真跑、不读历史结论。任一条失败 → 退出码 1 并打印该步输出尾部。
// 发布顺序不靠记忆：本脚本绿了，再按 docs/release.md §4 执行 scripts/publish.ps1。

import { spawnSync } from 'node:child_process';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const skipSlow = process.argv.includes('--skip-slow');
const asJson = process.argv.includes('--json');
const ink = (s) => process.stdout.write(s);

const steps = [
  { id: 'version', what: '9 个版本引用点一致（moon.mod/CHANGELOG/README/页面/playground/AGENTS/两份文档标题）', cmd: ['node', 'scripts/check_version.mjs'], slow: false },
  { id: 'docs', what: '文档真值断言（A1–A7：版本/测试数/死链/覆盖率/评估口径）', cmd: ['node', 'scripts/check_docs.mjs'], slow: false },
  { id: 'pages_numbers', what: '页面/徽章/评估数字 = docs/coverage.json', cmd: ['node', 'scripts/sync_pages.mjs', '--check'], slow: false },
  { id: 'fmt', what: 'moon fmt --check', cmd: ['moon', 'fmt', '--check'], slow: false },
  { id: 'check', what: 'moon check --deny-warn --target all（四目标零警告）', cmd: ['moon', 'check', '--deny-warn', '--target', 'all'], slow: true },
  { id: 'package', what: '打包门禁：moon package 八项断言（完整性 / metadata / 无垃圾 / 体量）', cmd: ['node', 'scripts/check_package.mjs'], slow: true },
  { id: 'test', what: 'moon test --target native（390）', cmd: ['moon', 'test', '--target', 'native'], slow: true },
  { id: 'oracles', what: '九类 oracle 在线（差分 / 字节模糊 / 代数律 / framing / 规模 / 跨语言）', cmd: ['node', 'scripts/check_oracles.mjs'], slow: false },
  { id: 'cross', what: '跨语言差分：380 条语料与 Node JSON.parse 判定+语义一致', cmd: ['node', 'scripts/cross_json_diff.mjs'], slow: true },
  { id: 'scale', what: '复杂度 advisory：4× 输入耗时不超 8×（写 docs/scale.json）', cmd: ['node', 'scripts/check_scale.mjs'], slow: true },
  { id: 'metrics', what: '缺陷闭环度量（挂载率 100% / 逃逸率不升 / 0 blocker）', cmd: ['node', 'scripts/metrics.mjs', '--check'], slow: false },
  { id: 'diff_cov', what: '变更覆盖率 ≥ 80%', cmd: ['node', 'scripts/check_diff_coverage.mjs'], slow: true },
  { id: 'flaky', what: '不稳定用例（3 轮 native 全绿）', cmd: ['node', 'scripts/check_flaky.mjs', '--runs', '3'], slow: true },
  // 覆盖率只在矩阵里量：matrix 会自己跑四后端带插桩的测试，覆盖 native 口径。
  // 保留一个 `check_coverage.mjs --skip-test` 只会读上一次留下的 trace（可能是别的后端的），
  // 名义是 native、实际是别人，属于"看起来多一道门，其实多一个错误来源"。
  { id: 'cov_matrix', what: '四后端行覆盖率矩阵（native/js/wasm/wasm-gc 各 100%）', cmd: ['node', 'scripts/check_coverage_matrix.mjs'], slow: true },
  { id: 'perf', what: '性能门禁（11 条比值 + 8 条基线×10 上限）', cmd: ['node', 'scripts/check_perf.mjs'], slow: true },
  { id: 'mutation', what: '变异 23/23 KILLED', cmd: ['node', 'scripts/mutation_test.mjs'], slow: true },
  { id: 'pages', what: '页面门禁（结构 + 11 导出语义，构建 playground js）', cmd: ['node', 'scripts/check_pages.mjs'], slow: true },
];

function runStep(step) {
  const started = Date.now();
  const r = spawnSync(step.cmd[0], step.cmd.slice(1), {
    cwd: root,
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
    shell: process.platform === 'win32' && step.cmd[0] !== 'node',
  });
  const ms = Date.now() - started;
  const out = `${r.stdout ?? ''}${r.stderr ?? ''}`;
  const ok = r.status === 0;
  return { id: step.id, ok, ms, tail: ok ? '' : out.trim().split('\n').slice(-12).join('\n') };
}

const results = [];
for (const step of steps) {
  if (skipSlow && step.slow) {
    results.push({ id: step.id, ok: true, skipped: '--skip-slow', ms: 0 });
    continue;
  }
  if (!asJson) ink(`… ${step.id.padEnd(14)} ${step.what}\n`);
  const r = runStep(step);
  results.push(r);
  if (!asJson) {
    const tag = r.skipped ? 'skip' : r.ok ? 'ok  ' : 'FAIL';
    ink(`  ${tag} ${step.id}  ${(r.ms / 1000).toFixed(1)}s${r.skipped ? `  (${r.skipped})` : ''}\n`);
    if (!r.ok && r.tail) ink(`${r.tail}\n`);
  }
}

const failed = results.filter((r) => !r.ok);
const skipped = results.filter((r) => r.skipped);
const report = {
  schema: 'release-ready@1',
  ok: failed.length === 0,
  ran: results.length - skipped.length,
  skipped: skipped.map((r) => `${r.id}: ${r.skipped}`),
  failed: failed.map((r) => r.id),
  seconds: Math.round(results.reduce((a, r) => a + r.ms, 0) / 1000),
};
if (asJson) {
  console.log(JSON.stringify(report, null, 2));
} else {
  ink(
    `\n=== release-ready: ${report.ok ? 'PASS' : `FAIL (${failed.length})`} · ${report.ran} 项执行` +
      `${skipped.length ? ` · ${skipped.length} 项跳过` : ''} · ${report.seconds}s ===\n`,
  );
}
if (!report.ok) process.exit(1);
