# 发布流程（astrolabe）

> 单模块单包发布（一个根 `moon.mod`，子包随根模块一并上传），因此没有 image.mbt 那种"11 环顺序发布"的问题；
> 但"每步 update、按输出判定、升版不漏改"这三条教训是通用的。

## 1. 真值文件

| 内容 | 唯一真值 | 谁在守 |
|---|---|---|
| 版本号 | `moon.mod` 的 `version` | `scripts/check_version.mjs`（9 个引用点） |
| 测试数 / 覆盖率 / 变异 | `docs/coverage.json` | `scripts/sync_pages.mjs --check`（README 徽章 / 页面 / assessment） |
| 覆盖率门槛 | `scripts/check_coverage.mjs`（core = 100%，library = 100%，native 口径） | 同上 |
| 覆盖率矩阵 | `docs/coverage-matrix.json` | `scripts/check_coverage_matrix.mjs`（四后端各 100%） |
| 性能预算 | `docs/perf-budget.json` | `scripts/check_perf.mjs`（比值 + 基线×10 上限） |
| 文档断言 | `scripts/check_docs.mjs`（A1–A13） | 同上 |

改数字先改 `docs/coverage.json`，再跑 `node scripts/sync_pages.mjs --check` 找出所有漂移点。
覆盖率数字由 `check_coverage.mjs` 跑完自动回写，不要手抄。

## 2. 升版

```sh
node scripts/check_version.mjs                 # 先看当前是否一致
node scripts/bump_version.mjs --to 0.5.7       # 一次改 9 处 + CHANGELOG 补条目骨架
node scripts/check_version.mjs                 # 复验
```

`bump_version.mjs` 与 `check_version.mjs` 共用 `scripts/version_points.mjs` 的同一份清单，
所以"能查的地方一定能一次改完"。CHANGELOG 条目骨架生成后需手工补 `### Changed` 内容。

不要手工改版本号：9 个引用点里有一处在 `playground/playground.mbt` 的源码常量
（`astrolabe_version()`，页面用它显示版本），漏改会让页面与 mooncakes 版本对不上，
且 `check_pages.mjs` 的导出断言会直接失败。

## 3. 发布前门禁

```sh
node scripts/check_release_ready.mjs --skip-slow   # 快跑（约 1 分钟，日常用）
node scripts/check_release_ready.mjs               # 全量（含 check/test/coverage/mutation/pages，发布前必跑）
```

全量清单（17 项）：version / docs / pages_numbers / fmt / check（四目标零警告）/
package（`moon package` 八项断言）/ test（native 390）/ oracles / cross（跨语言差分）/ scale /
metrics / diff_cov / flaky（3 轮）/ coverage_matrix（四后端各 100%，native 口径由它覆盖）/
perf（比值 + 上限）/ mutation（23/23 KILLED）/ pages（结构 + 11 导出语义）。

任一项红则不得发布。CI 的 11 个 job 与本清单同源，但 CI 不替代本地全量：CI 的 coverage
只在 push 后跑，本地先跑能省一轮红灯。`--skip-slow` 约 1 分钟，全量约 3 小时（变异与四后端覆盖率是大头）。

## 4. 发布

```powershell
.\scripts\publish.ps1            # update -> dry-run -> publish
.\scripts\publish.ps1 -DryOnly   # 只验证打包与依赖解析
```

成功判据：`Server status: 200 OK`（正式）、`202 Accepted`（dry-run）。出现 `Error:` 行即失败。

## 5. 发布后验证

```sh
node scripts/verify_published.mjs          # 默认验 moon.mod 里的版本，约 30 秒
node scripts/verify_published.mjs --skip-install   # 只查 metadata，不装包
```

一条命令替代原先那两条手工核对（`moon search` + 手看 `build_status`），六项判据：

| 判据 | 内容 |
|---|---|
| PUB1 | registry 元数据可访问，`module` 与 moon.mod 的 `name` 一致 |
| PUB2 | 目标版本在 `versions` 里且未被 yank |
| PUB3 | `latest_version` 指向目标版本（否则是"发布成功但索引没跟过去"） |
| PUB4 | 目标版本 `build_status = success` |
| PUB5 | metadata 与本地 moon.mod 一致：license / readme / repository / description / keywords |
| PUB6 | 端到端：临时模块 `moon add walkzzz/astrolabe@x.y.z` → 写一个消费者包 → `moon run` 输出正确 |

全过才写 `docs/published.json`（schema `published@1`，含 checksum 与 published_at）；
有一项红就退出 1 且**不写快照**，避免"失败状态被存成真值"。`check_docs` 的 A13 会盯住这份快照：
版本与 moon.mod 不一致、或 `ok` 不是 true，都算红。所以升版之后要重跑一次本脚本再提交。

2026-12-09 的实测过程值得留档：当时 registry 的 `latest_version` 还是 **0.6.0**，0.6.1 / 0.6.2 从未发布
（`moon add` 直接报 `Module walkzzz/astrolabe has no version 0.6.2`），而 README / Pages 已经在说 0.6.2 ——
仓库的版本号跑在 registry 前面，这正是本脚本要暴露的事。当天 07:54 UTC 发布 0.6.2 后六项全过
（checksum `45e3149…`，快照见 `docs/published.json`），一致性恢复。

某版本若长时间不出现，先 `moon update` 再查，不要重发（重复版本号会 409）。
发布并验证通过后，把 `docs/published.json` 一起提交——A13 会拿它跟 moon.mod 的版本对齐。

CI：push 后等 11 个 job 全绿；Pages job 会同步部署 `docs/`。
若 quality job 红在 `check_pages` 的版本断言，说明 `docs/index.html` 的
`brand-ver` 或 `moon add ...@x.y.z` 没跟着 `bump_version.mjs` 走。

## 6. 实测踩过的坑（2026-11-27）

1. **`moon publish` 的退出码不可信**：image.mbt 侧实测出现过"exit 0 但 registry 仍是旧版本"，
   所以判据只用输出文本里的 `Server status`。`publish.ps1` 已按此实现。
2. **发布前必须 `moon update`**：否则索引陈旧，dry-run 会拿旧依赖解析（本仓无外部依赖，
   风险低于 image.mbt 的 11 环，但仍保留这一步以保证与 registry 一致）。
3. **PowerShell 5.1 的两个坑**：无 BOM 的 UTF-8 脚本会被按 ANSI 解析（本脚本因此保持纯 ASCII）；
   `& moon ... 2>&1 | Out-String` 会打印 `NativeCommandError` 噪音，而
   `$ErrorActionPreference='SilentlyContinue'` 会把 stderr 文本整个丢掉 —— 改为经 `cmd.exe`
   重定向到临时文件再读回 UTF-8，同时拿到完整文本与真实退出码。
4. **CI 的工具链 core 会缺清单（2026-12-09）**：0.6.2 的 run 里 `moon test --target js` 直接 255：
   `Cannot load the standard-library module manifest in /home/runner/.moon/lib/core` /
   `Missing dependency manifest moon.mod`。装完 `moon` 不等于 `~/.moon/lib/core` 就绪，
   而报错点落在测试步骤上，看着像代码挂了。现在所有 job 统一走
   `scripts/ci/install_moonbit.sh`：装完校验 core 清单，缺了清掉重装一次，再缺才 `::error::` 并打印
   `~/.moon/lib` 目录。判断 CI 红与代码有关前，先看是不是这一类工具链问题。

## 7. 失败分类

| 现象 | 原因 | 处置 |
|---|---|---|
| dry-run 报 `Failed to resolve ...` | registry 索引陈旧 / 依赖未发布 | `moon update` 后重跑 |
| dry-run 报 `moon check` 失败 | 打包后的代码在新环境编译不过 | 本地 `moon check --deny-warn --target all` 复现 |
| `Server status: 409` | 该版本号已存在 | 升版后重发，不要复用版本号 |
| 上架后 `build_status: failed` | registry 侧构建失败 | 看 mooncakes 构建日志，本地用 `moon add walkzzz/astrolabe@x.y.z` 复现 |
| `moon add` 报 `has no version x.y.z` | 没发布成功，或索引还没更新 | `node scripts/verify_published.mjs` 看清是 PUB2 还是 PUB3 红 |
| `Lexing error at 0..3`（moon.mod/moon.pkg） | 文件带 UTF-8 BOM（Windows 编辑器常见） | 存成无 BOM UTF-8；`check_package.mjs` 的 PKG9 会提前拦 |
