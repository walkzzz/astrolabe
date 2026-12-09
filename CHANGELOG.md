# Changelog

All notable changes to this project will be documented in this file.

## [0.6.2] - 2026-12-09

**本版本尚未发布到 registry**（mooncakes 的 `latest_version` 仍是 0.6.0），内容是两块：JSON 解析器构造位置优化（库代码）与"让门禁真正守住"的基础设施（脚本 / CI / 文档，库代码零改动）。库代码部分只改"子解析器在哪里构造"，不动文法语义、不动输入表示。

### Added（门禁与可发布性）

- **`scripts/check_coverage_matrix.mjs`**：四后端行覆盖率矩阵。逐后端
  `moon coverage clean` → `moon test --enable-coverage --target B` → `moon coverage report`，
  口径与 `check_coverage.mjs` 一致。实测 native / js / wasm / wasm-gc 各 655/655 = 100%，
  结果写 `docs/coverage-matrix.json`。此前只有 native 量过覆盖率，"测试通过"不等于"行被执行"。
- **`scripts/check_perf.mjs`**：性能回退门禁。绝对时间进 CI 阈值在本仓不可行（同机跨轮 ±25%、
  CI 换机器），因此只守与机器速度无关的性质：11 条同轮比值（`char_1000/char_100` ≤ 20、
  `json_array_1000/json_array_100` ≤ 35 等，用来抓 O(n²) 与"按元素重建子文法"）、
  `alt_nocommit/alt_with_commit ≥ 8`（commit 的反回溯收益不能消失）、8 条基线×10 的数量级上限。
  快照写 `docs/perf-gate.json`；`--self-test` 用合成数据验证门禁会红。
- **`docs/perf-budget.json`**：比值/优势/上限的预算表，与脚本分离，改动可 review。
- CI 新增 `coverage-matrix` 与 `perf` 两个 job（共 11 个）；`check_release_ready.mjs` 纳入这两步。
- 变异从"只手动"改为"每周六 02:00 与手动"，并加 `timeout-minutes: 180`：变异是本仓最强的门禁，但单轮本地约 70 分钟，只靠人记得点等于没有周期保护。
- **`scripts/check_package.mjs`**：打包门禁，补上"源码能跑"与"registry 会收"之间的空白。跑 `moon package` 后用极简 zip 中央目录解析（无外部依赖）验八项：zip 可解析且非空、根目录有 moon.mod/LICENSE/README、`moon.mod` metadata 五字段齐全、仓库每个 `.mbt`/`moon.pkg` 都进包、无 `_build`/`.git` 垃圾、未压缩 ≤ 4 MiB 且条目 ≤ 300、无 0 字节条目。`--self-test` 用合成条目逐一证明每个判据会红。实测 0.6.2：160 条目 / 310 KB 压缩 / 878 KB 未压缩，八项全过；快照写 `docs/package.json`。
- **`scripts/ci/install_moonbit.sh`**：CI 统一的工具链安装入口。装完显式校验
  `~/.moon/lib/core/moon.mod` 是否存在，缺失则清掉 `~/.moon/lib/core` 重装一次，仍缺才
  `::error::` 并打印目录诊断。此前 10 个 job 各自复制三行安装命令，谁都不验证 core 是否落地。

### Added（发布后验证）

- **`scripts/verify_published.mjs`**：发布后验证。原 §5 只是 `moon search` + 手看 `build_status` 两条手工命令，恰恰漏掉最容易出事的地方——包上架了但装不下来、装下来编译不过、metadata 与本地 moon.mod 不一致、latest_version 还停在老版本。六项判据 PUB1–PUB6，其中 PUB6 在临时模块里 `moon add` → 写消费者包 → `moon run`，全过才写 `docs/published.json`，红则不写（不把失败存成真值）。
- **`check_docs.mjs` A13**：`docs/package.json` / `docs/published.json` 的 version 必须等于 moon.mod 且 ok=true，防止升版后快照悄悄过期；配套 ST10/ST11 正负向自测。
- **`check_package.mjs` PKG9**：源文件无 UTF-8 BOM。Windows 编辑器存盘带 BOM 时 `moon` 直接报 `Lexing error at 0..3`（本轮实测复现），报错点看着和内容无关，排起来很费时间。

### Changed（门禁与 CI）

- `docs/release.md` 的全量清单从 9 项更新为 17 项（含 `package`），并修掉"native 239 / 12 变异点 / core ≥ 90% / 8 个 job"
  等过期数字；`docs/assessment.md`、`docs/testing-strategy.md`、`docs/test-control-system.md`（新增 G18/G19）、
  `AGENTS.md`、README 同步。
- CI 里 10 处重复的安装三行换成 `bash scripts/ci/install_moonbit.sh`（仍由 `nick-fields/retry` 包裹）；
  新增 `.gitattributes` 固定 `*.sh` 为 LF，避免 Windows 上提交后带 CRLF 进 Linux runner。

### Fixed（门禁与发布）

- **registry 上的版本落后于仓库（已修）**：2026-12-09 实测 mooncakes 的 `latest_version` 仍是 0.6.0，0.6.1 / 0.6.2 从未发布（`moon add walkzzz/astrolabe@0.6.2` 报 `has no version 0.6.2`），而 README / Pages 已经在说 0.6.2。当天 07:54 UTC 发布 0.6.2，`verify_published.mjs` 六项全过（checksum `45e3149560a2036189418fb6bec2296ea83a62d50607016fa3e88ad36a619dbf`，`build_status: success`），快照提交为 `docs/published.json`。这条同时说明为什么要把它做成脚本而不是两条手工命令："latest 停在老版本"这种不一致，手查 `build_status` 是看不出来的。
- **文档里的门槛数字过期**：`AGENTS.md`、`docs/release.md`、`docs/assessment.md` 三处还写着 "core ≥ 90%"，
  实际早已是 100%；README 的缺陷台账条数写着 24，实际 26。
- **CI 把工具链问题报成测试失败**：0.6.2 的 run（`48238910702`）里 `moon test --target js` 直接 255，
  根因是 `~/.moon/lib/core` 缺 `moon.mod`（`Cannot inject the standard library moonbitlang/core`），
  与仓库代码无关。现由安装脚本前置校验并重装，同类故障会在 install 步骤就暴露。

### Changed

- **数组/对象尾循环不再逐元素重建子文法**：`parse_array_tail` 里 `(value_at(depth + 1).run)(current)`、
  `(ws().run)(current)` 原本写在循环体内，每个元素重建一遍整棵 `choice` 闭包树；现提到循环外只构造一次
  （`ws_parser` / `value_parser` / `pair_parser` / `string_parser`）。
- **`parse` 顶部提升 `ws()` / `value()`**：原先在 `bind` 链里各调一次构造。

### Performance

- JSON 端到端（parse + stringify，同机两轮最小值对照 0.6.1）：`json_array_1000` 8.61 ms → 4.23 ms（**−50.9%**）、
  `json_array_100` −44.1%、`json_bool` −42.6%、`json_object_100` 1.35 ms → 818 µs（**−39.4%**）、
  `json_mixed` −28.8%；`json_nested_5/10` 仅 −2~3%（元素少、构造占比低）。

### Fixed

- **diff coverage 门禁复用陈旧报告（D26）**：`check_diff_coverage.mjs` 原本只在报告缺失或 `--refresh` 时重采，
  这次 `.cov/coveralls.json` 是两天前的，把真实的 22/22=100% 算成 4/5=80%（恰好压线通过）。现在报告 mtime
  早于任何 `.mbt` 就自动重采，并把"正在重新采集"打印出来。

### Rejected

- **整条文法缓存成单例**：实测只让标量快 30%（`json_null` −38%），却让对象/数组慢 11~24%
  （`json_object_100` +18.2%、`json_array_1000` +23.9%，两轮复现）。已回退，理由写在 `parse` 注释与
  `docs/performance_report.md` 五点七。

### Tests

- 390 项测试 × 4 后端 = 1560 次全绿；覆盖率 655/655 = 100%（构造位置调整不改变分母，也不需要新增变异体——
  没有可杀的语义变异，正确性由既有 JSON 语义测试与跨实现对拍守护）。

## [0.6.1] - 2026-12-08

性能内核优化（不动输入表示）与口径收口。核心结论：词法级组合子快了一倍，JSON 端到端**没有**可分辨变化，原因见 `docs/performance_report.md` 五点六。

### Changed

- **`State::advance_by` 批量推进**：原实现循环 n 次 `advance_one`（每步造一个 `Pos`），现改为扫一遍 `[offset, offset+n)` 数换行、累计列号，最后一次性写 `pos` 与 `offset`；EOF 截断行为与 `advance_one` 保持一致。
- **`char::string` 先比后进 + BMP 快路径**：纯 BMP 字面量逐 code point 比较，不再产生临时 `String`；含代理对（astral）时退回一次 `slice` 比较。失败路径仍不推进游标。
- **`char::take_while_step` 循环化**：先扫出连续段长度，再一次 `advance_by(i - start)`，替代"每字符递归 `peek` + `advance_one`"。
- **回溯快照持引用**：`branch` / `sequence` 共 9 处 `saved_pos` / `before_pos` 由逐字段拷贝 `Pos{line, column, offset}` 改为 `let saved = state.pos`；`Pos` 文档补上"不可变约定"（全库无任何原地改字段，9 处快照依赖这条约定）。

### Fixed

- **advance_by 的行列账本无断言（D25）**：变异 M17（把 `'\n'` 判成 `'\r'`）与 M18（列号从 0 起）第一轮 23 个变异体中**全部存活**。新增 `core/advance_by_wbtest.mbt`：与 `advance_one` 逐字符推进做 10 组样本 × 全部前缀的差分对照（`line`/`column`/`offset`/剩余长度全等），并显式断言换行、连续换行、EOF 截断、非正增量、astral 字符的行列值。

### Tests

- 测试 385 → **390** 条（四后端 1560 次执行）。
- 覆盖率 645/645 → **655/655**（新增实现行 100% 被覆盖）。
- 变异点 16 → **23**，全 KILLED；新增 7 条覆盖 `advance_by` 换行/行列/截断、`string` 的 EOF 边界与 BMP/非 BMP 两条比较路径、`take_while_step` 末字符。

### Docs

- `docs/performance_report.md` 新增「五点六 v0.6.1 前后对照」：四处改动、A/B 方法（stash 基线 / 两轮取最小 / 噪声量级）、微基准与 JSON 端到端两张表、**本轮没做的部分**（String View、惰性行列）。
- 口径回写：README / AGENTS.md / assessment / test-control-system / testing-strategy / iteration-playbook / index.html 的测试数、覆盖率、变异数统一到 `docs/coverage.json`；`docs/index.html` 里残留的 "239 测试" 一并修正。
- `scripts/check_docs.mjs` 新增 **A11**（README / assessment / test-control-system / index.html 的覆盖率分子分母 == `docs/coverage.json`）与 **A12**（`docs/index.html` 三张统计卡的测试数 / 覆盖率 / 变异 == 真值）。

## [0.6.0] - 2026-12-07

黑客松验收驳回后的正确性修复版本。两条驳回意见（合法 Unicode 字面量崩溃、嵌套分支忽略显式截断）均已复现、修复并补上回归测试。

### Fixed

- **非 BMP 字符导致 panic（驳回意见 1）**：`State` 的 `offset` 以 code point 计，但 `length()` 返回 UTF-16 单元数，`advance_one` 在 `get_char(offset)` 返回 `None` 时 `unwrap` 崩溃。任何含 emoji / U+10000 以上字符的输入都会在同一次 `take` / `string` / `advance_by` 中触发。`State` 现缓存 `chars : ReadOnlyArray[Char]`，`remaining` / `is_eof` / `peek` / `advance_one` / `slice` / `parse_prefix` 全部统一到 code point 域。
- **`string` 的长度口径**：改用 `char_length()` 计数，astral 字面量不再被当成两个字符。
- **`alt` 不回滚（驳回意见 2）**：第一分支部分消耗后失败时，第二分支从脏位置继续，导致 `alt(count_min_max(2,3,'a'), 'b')` 在 `"ab"` 上错误成功。`alt` 现在保存并在两个失败分支都恢复 `offset` / `pos`。
- **`not_followed_by` / `peek` 泄漏游标**：负向前瞻与正向 lookahead 在两种结果下都恢复游标。
- **`recover` 未按文档回滚**：fallback 现在从原始状态开始执行。
- **`many` / `many1` / `sep_by` 尾部污染**：最后一次未承诺失败不再留下部分消耗；`sep_by` 不再吞掉尾部分隔符（与 `sep_end_by` 的语义差异恢复）。
- **JSON 代理对被拒（驳回意见 1 的另一半）**：新增 `hex4_to_code`，`\uD83D\uDE00` 这类合法代理对合成单个 code point；孤立代理与非法 hex 仍被拒绝。
- **`JValue::stringify` 崩溃**：遍历 code point 而非 UTF-16 单元，含 emoji 的字符串不再 panic；同时补齐 C0 控制字符的 `\u00XX` 转义，输出保证是合法 JSON。
- **JSON 接受前导零**（D12，差分测试发现）：`01`、`007`、`-01` 此前都能解析成功。现在整数字段遵循 RFC 8259，首字符为 `0` 时长度必须为 1。
- **JSON 接受裸小数点**（D13）：`1.`、`1.e5` 此前被当成数字。现在要求小数点后至少一位数字。
- **JSON 字符串接受裸控制字符**（D14）：`"\t"`、换行、`0x01` 等未转义控制字符此前可进入字符串值，会把单行日志撕成多行；现在按 RFC 8259 §7 拒绝，只接受 `\uXXXX` 等转义形式。
- **URI scheme 未校验字符集**（D15，字节级模糊发现）：`1http://`、`ht tp://` 此前被接受。现在要求 `ALPHA *( ALPHA / DIGIT / "+" / "-" / "." )`。
- **URI host 接受空格/控制符/分隔符**（D16）：`exa mple.com`、`a@b`、含换行主机名此前被接受。现在按 RFC 3986 reg-name 字符集校验（保留非 ASCII 以支持 IRI）。
- **越界端口被静默降级**（D17）：`:999999` 此前被解析成「没有端口」。现在 0–65535 之外一律已承诺失败。
- **Header 名不符合 token 文法**（D18）：`Bad Header: x`、`a@b: 1` 此前是合法请求。现在按 RFC 7230 tchar 校验。
- **Header 值接受 C0 控制字符**（D19）：除 HTAB 外的 `0x00–0x1F` 现在被拒绝，避免头注入污染下游日志与转发。
- **`parse_uri_string` 使用前缀语义**（D20）：`"https://a.com junk"` 此前返回 Ok。便捷函数改为 `parse_full`，校验语义才成立。
- **Header 冒号后强制单空格**（D21）：RFC 7230 允许零个或多个 OWS，`Host:x` 是合法请求，此前被拒。现在接受 `Host:x`、`Host:  x`、`Host:\tx` 与空值。

### Fixed（第三轮：oracle 加固）

- **`Content-Length` 溢出回绕**（D22）：十进制累加在 `Int` 上溢出，`9999999999` 被算成 `1410065407`，还会报成「长度不匹配」。改为逐位溢出检查，返回 `InvalidContentLength`。
- **chunked 尺寸未判溢出**（D24）：`FFFFFFFF` 先累加成负数再参与比较。现在先判负，报 `chunk size overflow`。
- **无嵌套深度上限**（D23）：2000 层数组会把 wasm 栈打穿（`RangeError`）。新增 `MAX_DEPTH = 512`，数组与对象两条递归路径都显式返回 `nesting depth limit`。

### Added（第三轮：oracle 加固）

- **`examples/http/framing.mbt`**：HTTP/1.1 报文边界层 `decode_body` / `decode_body_bytes`——`Transfer-Encoding` 与 `Content-Length` 互斥、CL 纯十进制且重复值一致、chunked 严格语法、终止块后不得有余字节、长度按 UTF-8 **字节**计、非法 UTF-8 明确报错。
- **跨语言差分**：`cmd/cross` 把「输入 / 判定 / 序列化」以 hex 打到 stdout，`scripts/cross_json_diff.mjs` 用 Node 的 `JSON.parse` 对拍 380 条语料（OK 241 / ERR 139），断言判定一致 + 语义深相等。
- **复杂度基准**：`cmd/scale` + `scripts/check_scale.mjs`，同总字节下 8KiB vs 32KiB，实测输入 ×4 → 耗时 ×4.09（阈值 8），结果落 `docs/scale.json`；advisory，不阻断。
- **规模正确性**：`examples/json/json_scale_wbtest.mbt`（500 层嵌套往返、1 MiB 字符串、10 万元素数组、深度超限报错）。
- 测试 372 → **385**（四后端 1540 次执行）；oracle 台账 5 → 9 条（新增 framing / 规模 / 跨语言 / 复杂度）；缺陷台账 21 → 24 条。

### Added

- `docs/testing-strategy.md`：系统测试方案，含核心不变量 I1–I7、缺陷-测试回归矩阵 D1–D11、边界清单与验收标准。
- 11 个测试文件、106 条新测试（239 → 345）：
  - `core/unicode_state_wbtest.mbt`（11）
  - `char/unicode_char_wbtest.mbt`（12）
  - `branch/state_semantics_wbtest.mbt`（18）
  - `sequence/state_semantics_wbtest.mbt`（13）
  - `examples/json/json_unicode_wbtest.mbt`（12）
  - `sequence/error_paths_wbtest.mbt`（24）：seq2/3/4、filter、validate、chainl1/r1、many1、sep_by、count、many_till、skip_many 的全部失败分支与承诺标记
  - `branch/map_error_wbtest.mbt`（3）：成功直通、失败映射、承诺保持
  - `core/parser_like_error_wbtest.mbt`（4）：`pbind`/`palt`/`poption` 的首失败与已承诺分支
  - `core/raise_paths_wbtest.mbt`（4）：`parse_full_raise` 成功路径、尾随输入、`parse_full`、astral 余量切片
  - `core/unicode_fuzz_wbtest.mbt`（2）：150 段随机混合文本逐码点推进 + 全前缀 `advance_by` 饱和
  - `examples/json/json_fuzz_wbtest.mbt`（3）：确定性生成 200 份文档做 parse/stringify 不动点、6 层嵌套 80 份、300 段随机 token 汤不 panic
- 全 BMP `\uXXXX` 转义穷举测试（65536 个码点，跳过代理区），以及 64 个 emoji 的 `stringify` round-trip。
- **库代码行覆盖率 100%（645/645）**：`core` / `char` / `sequence` / `branch` / 根包全部可执行行均被覆盖，错误分支不再有盲区。
- `docs/test-control-system.md`：测试工程控制论落地版——标准/度量/门禁/反馈四环、11 项度量定义与阈值、G1–G14 门禁矩阵、CI job 绑定表、缺陷五步闭环与 5 Why 复盘。
- `docs/iteration-playbook.md`：反馈驱动的迭代手册——双引擎（用户反馈 × 测试反馈）、六步闭环、周节奏、RICE + 风险优先、计划/验收/复盘模板、本次验收失败的完整复盘。
- `docs/defects.json`：11 条缺陷台账（D1–D11），字段含 severity/status/source/escaped/acceptance_ref/regression。
- `scripts/metrics.mjs`：缺陷度量与门禁（回归挂载率 100%、逃逸率不高于上一轮、0 未关闭 blocker、MTTR ≤ 72h），产出 `docs/metrics.json`。
- `scripts/check_diff_coverage.mjs`：变更覆盖率门禁（默认 80%），解析 `git diff` 新增行与 coveralls 行级命中，产出 `docs/diff-coverage.json`。
- `scripts/check_flaky.mjs`：重复执行多轮、跨轮比对失败集合，识别不稳定用例，产出 `docs/flaky.json`。
- `scripts/select_tests.mjs`：基于 `core ← char ← sequence ← branch ← 根包 ← examples` 的变更影响分析与选测（`--run` 直接执行）。
- CI 新增三个 job：`defect-closure`（每次 push/PR）、`diff-coverage`（仅 PR）、`flaky`（每周六 + 手动）；`check_release_ready.mjs` 由 9 项扩到 12 项。
- `check_docs.mjs` 由 7 条断言扩到 10 条：A8 变异体数量三处一致、A9 README 正文测试数 = 真值、A10 新质量脚本必须在 CI 中被引用。
- **三类测试预言（oracle）**，固定种子、可复现，并由 `scripts/check_oracles.mjs` 钉死：
  - `examples/json/json_differential_wbtest.mbt`（4）：与 MoonBit 官方 `moonbitlang/core/json` 做接受/拒绝、语义等价、双向 round-trip、单字符变异差分。参考实现只在 `for "wbtest"` 作用域引入。
  - `examples/http/http_bytefuzz_wbtest.mbt`（3）：测试侧独立 UTF-8 编解码，在真实字节上翻转/删除/插入，并枚举全部字节前缀；另含 9 组非法 UTF-8 专项。
  - `combinator_laws_wbtest.mbt`（9）：随机生成 60 个组合子表达式，验证确定性、`alt` 首成功 / 结合律、`attempt` 可回溯、`seq` 结合律、`many` 不动点、`not_followed_by` 补律、`parse_full ⇒ parse_prefix`、`recover` 接管条件。
- `examples/json/json_strict_wbtest.mbt`（4）与 `examples/http/http_strict_wbtest.mbt`（7）：把上述 9 条缺陷逐条钉成回归。
- `docs/oracles.json`：oracle 台账（文件、用例数、固定种子、参考实现），`scripts/check_oracles.mjs` 校验存在性、规模、种子与依赖作用域。
- 缺陷台账扩到 20 条（D1–D20），新增 9 条由 oracle 在发布前发现，`escaped=false`。
- `check_release_ready.mjs` 由 12 项扩到 13 项（新增 `oracles`）；CI quality job 增加 oracles 步骤。

### Changed

- **破坏性**：`State` 结构体新增 `chars` 字段。直接用结构体字面量构造 `State` 的代码需要改用 `State::new`。
- 测试总数 239 → 345 → **372**（四后端 1488 次执行）；覆盖率 93.1% → **100%（645/645）**。
- **行为变更（严格化）**：JSON 拒绝前导零、裸小数点和字符串内裸控制字符；URI 拒绝非法 scheme / host 字符 / 越界端口；`parse_uri_string` 改为整串校验；HTTP header 名与值按 RFC 7230 收紧。依赖旧宽容行为的调用方需要修正输入。
- **行为变更**：`sep_by` 不再吞掉尾部分隔符。`parse_csv("a,")` 这类输入现在保留未消费的 `,`，`parse_full` 因此拒绝；需要容忍尾分隔符请改用 `sep_end_by`（两者语义差异见 `docs/testing-strategy.md` D8）。
- `mutation_test.mjs` 的 4 条变异模式随实现同步更新（原先因代码改动而 `SKIPPED`），并新增 4 条覆盖错误分支的变异体（sep_by 悬挂分隔符、many1 已承诺失败、seq3 承诺、chainl1 右操作数），现 **16/16 KILLED**。
- 覆盖率门槛由 core ≥ 90% / library ≥ 85% 收紧为 **两者均 100%**：任何新增未覆盖行立即红灯。

## [0.5.7] - 2026-11-27

### Fixed

- **CI 覆盖率门槛红灯**：`moon coverage report -f full_summary` 把 `playground/playground.mbt`（0/201，演示层，不被单元测试直接调用）计入 core 分母，CI 得到 `core: 593/838 = 70.8%` 判红。`scripts/check_coverage.mjs` 排除 `playground` 与 `_build` 后为 `593/637 = 93.1%`，与本地同口径一致。
- **页面与文档口径漂移**：`docs/index.html` 仍写 92.9%（576/620）与变异 10/10（实测 12/12），而 README 徽章已是 93.1%。页面、评估文档、README 统一到 `593/637 = 93.1%` 与 `12/12`。

### Added

- `scripts/version_points.mjs`：9 个版本引用点的唯一清单（moon.mod / CHANGELOG / README 徽章 / 页面品牌版本与安装命令 / playground `astrolabe_version` / AGENTS / architecture / security）。
- `scripts/check_version.mjs`：版本一致性门禁（9 点必须同版，不一致即退出 1）。
- `scripts/bump_version.mjs`：一次改完 9 点并在 CHANGELOG 补条目骨架，消除"升版漏改 playground 源码常量"这一类必然踩的坑。
- `scripts/sync_pages.mjs --check`：README 徽章 / 页面 / assessment 的数字必须等于 `docs/coverage.json` 真值。
- `docs/coverage.json`：测试数、覆盖率、变异点数、证明目标数的唯一真值文件。
- `scripts/check_release_ready.mjs`：一条命令跑完 9 项发布前门禁（`--skip-slow` 快跑约 1 分钟）。
- `scripts/publish.ps1`：单模块发布脚本（`moon update` → dry-run → publish，按 `Server status` 判定成败）。
- `docs/release.md`：发布流程、真值表、失败分类与三条实测教训（必须 update / 退出码不可信 / PowerShell 5.1 输出捕获）。

### Changed

- `scripts/check_pages.mjs`：删除硬编码的 `version === 0.5.6`、`92.9%`、`10 / 10` 断言，改为读 `moon.mod` 与 `docs/coverage.json`，升版本不再必然报红。

## [0.5.6] - 2026-11-24

### Added

- **`Parser::parse_prefix`**：返回 `(值, 未消费尾部)`，增量/流式解析入口。
- **`Pos::to_string`**：稳定格式 `line:column@offset`（与错误信息一致）。
- **`ParseError::expected_joined`**：期望集合去重保序合并，空集合为 `unknown`。
- **`playground/`**：11 个非 raise 浏览器导出（char/string/range/identifier/int/csv/三入口/错误上下文/commit-vs-alt/位置追踪/版本）。
- **GitHub Pages 库首页**：`docs/index.html` + `style.css` + `app.js`（Hero 错误上下文、12 能力卡、9 演示卡、深浅主题、移动端抽屉导航）。
- **`scripts/check_pages.mjs`**（结构与语义双轨）与 **`scripts/serve_pages.mjs`**。
- **`docs/architecture.md`** 与 **`docs/security.md`**（补齐立项文档面）。

### Changed

- 测试 236 → **239**（四后端各 239/239）；README/评估口径同步。

### Quality

- 页面门禁 **128 项 PASS**（结构 + 导出语义 + 口径）；CDP E2E **28 项**（本地/线上）。
- 覆盖率 92.9%（576/620）与变异 10/10 口径不变；mutation 新增 2 点（expected_joined 去重 / parse_prefix 尾部）→ **12/12**。

## [0.5.5] - 2026-11-20

### Added
- 覆盖率补强：测试 200 → **236**（core / branch / sequence / chain / parser_like 未覆盖分支）
- `scripts/check_coverage.mjs`：覆盖率门槛（core ≥ 90%，库口径 ≥ 85%；排除 benchmarks/examples/cmd/proof）
- `scripts/mutation_test.mjs`：10 变异点（char / core / branch / sequence / chain / parser_like / facade）
- CI 重构：quality（fmt / check / `.mbti` 严格 / docs）/ test × 4 后端 / coverage / prove（Z3）/ examples / 手动 mutation
- `docs/assessment.md` 与 README 口径按实测重写（测试数 / 覆盖率 / 证明 / CI 状态）

### Fixed
- 文档漂移：测试数 178 / 190 / 200 三种说法统一为 **236**；形式化 7 goals；CI 门禁状态与实测对齐

### Verified
- 236 测试 × 4 后端全绿；`moon check --deny-warn --target all` 零警告
- core 覆盖率 **92.9%**（576/620）；`moon prove` **7 goals proved**
- `node scripts/check_coverage.mjs` / `node scripts/mutation_test.mjs` 一键复现

## [0.5.4] - 2026-11-16

### Fixed
- `moon fmt` compliance — 9 个文件格式对齐 moon formatter 标准（doc comment 换行 / 长参数列表折行 / ini_wbtest try/catch 简化）
- CI 补充 `moon fmt --check` 门禁（ci.yml）

### Changed
- `docs/proposal.md` 测试数 190→200、基准数 25→26，与实测对齐
- 根目录 `hackathon2026_astrolabe_proposal.md` 标注过时并重定向至 `docs/proposal.md`（消除仓库内许可证 Apache-2.0 过时信息）

## [0.5.3] - 2026-11-13

### Fixed
- ini_wbtest many 防护测试：match 改用 `ParseResult` 的 `Success(value, state)` 双参构造（原 `Ok/Err` 与 astrolabe 自定义 enum 不匹配——4014/4080 编译错误根因）

### Added
- README「生态采用」节：同作者生态互链（walkzzz MoonBit 工具集三库组合：astrolabe + moon2dart + image）

## [0.5.2] - 2026-11-13

### Added
- README「生态采用」节（中英）：`examples/ini` 依赖示范（INI→JSON 全链路）+ 社区项目征集
- proposal 刷新：本期贡献表 8→13 行（补错误聚合 v0.4.0 / ParserLike v0.5.0 / Show / pitfall-catalog / 记分卡 / check_docs / ini 依赖示范 / 0.5.0 发布记录），第六节已交付/拟实现更新，第十节 INI 提前落地标注

### Changed
- 版本顺移：0.5.1 已发布后的文档/工具增量并入 0.5.2

## [0.5.1] - 2026-11-13

### Added
- `ParseError` implements `Show`（delegates to `format()`）— `inspect` snapshots, `"\{err}"` interpolation and `println` work out of the box
- `docs/pitfall-catalog.md` — 15 measured pitfalls（M 系列 MoonBit 语法演进 9 条 + S 系列解析器语义 6 条，含序列承诺传染 / label 抹掉 alt 多候选 / furthest 位置 / facade 显式列表）
- `docs/assessment.md` 验收记分卡 — 14 检查点逐条 evidence（三口径：没跑过≠通过 / 分母不猜 / 第三方可复算）
- `scripts/check_docs.mjs` — 文档数字一致性自检（4 正向断言 + 5 负向自测全绿；**首跑即检出 badge 190≠196 真实漂移**）

### Changed
- README 快速开始现代化：6 处弃用的 `inspect!` 语法 → `match/println` 风格（同时展示 `e.format()` 错误报告）；`Ok('a')` 快照断言按实测修正为 `Ok(a)`
- README 文档表补全 proposal / assessment / comparison / performance_report / pitfall-catalog（中英双语）
- AGENTS.md 元数据更新（196×4 / mooncakes 0.5.0 已发布）

## [0.5.0] - 2026-11-13

### Added
- `ParserLike` extension-point combinator set (`core/parser_like.mbt`): `pmap` / `pbind` / `palt` / `poption` work over any `(State) -> ParseResult[A]` run-function, so third-party parser types plug into astrolabe combinators by exposing a `run_fn` method; `Parser::run_fn` provided as the standard entry
- Worked extension example `examples/ext` — `Traced[T]`, a logging wrapper parser, with 5 white-box tests demonstrating pmap/pbind/palt/poption integration (190 total × 4 backends)
- Design note: MoonBit traits do not support parameterization separating the implementing type from the result type (`trait ParserLike[A]` is rejected by the parser); the extension point therefore uses the functional convention — the same extension point as `Parser::of`

## [0.4.0] - 2026-11-13

### Added
- `ParseError::merge` — error aggregation with furthest-position-wins semantics; equal positions merge expected labels (deduplicated, order-preserving) and OR the committed flags
- `alt`/`choice` error aggregation — when all branches fail, users see multi-candidate messages ("expected 'a' or 'b'") instead of only the last branch's error
- 7 new tests covering aggregation behavior and alt/choice regression guards (185 total × 4 backends)
- GitHub Actions CI (`.github/workflows/ci.yml`) — `moon check --deny-warn --target all` + `moon test --target all` + `moon bench --target native` gates
- Project proposal `docs/proposal.md` and engineering assessment `docs/assessment.md` (measured data + competitor analysis)

### Changed
- README fully aligned with the actual package layout (core/char/sequence/branch + examples/*), test count updated to 185 × 4 backends, version badge unified
- Formal-verification table and `docs/formal-spec.md` corrected to match `proof/proof.mbt` exactly (EOF correctness replaces the unproven map-flag property)
- Roadmap progress snapshot and vNext competitive roadmap added; benchmark table annotated as historical sample data

## [0.2.0] - 2026-11-13

### Added
- Formal verification package `proof/` — 7 proof functions via MoonBit proof conditions (SMT-backed): commit flag, alt backtrack semantics (P2a/P2b), sequence commit, offset/remaining invariants, EOF correctness
- Benchmark suite `benchmarks/` — 25 benchmarks across basic/compose/control/json/http (`moon bench --target native`)
- Five example packages under `examples/` — uri, json, http, csv_header, calc, with white-box tests
- CLI demo `cmd/main` — interactive showcase for JSON/URI/HTTP parsers

## [0.1.18] - 2026-11-13

### Changed
- README.md 全面重构：emoji 装饰、双语中/英默认中文可切换、`<details>` 折叠、徽章 `flat-square` 风格
- Tutorial (`docs/tutorial.md`) 双语化：中文在前，English 在后
- 8 个新组合子的文档注释修正为标准双语格式（中文段 → `///|` → 英文段）
- README 版本徽章更新至 0.1.17、测试数更新至 147

## [0.1.17] - 2026-11-13

### Added
- `take_while(pred)` — consume consecutive chars matching predicate, return String (always succeeds)
- `take_while1(pred, label~)` — same but requires at least one match
- `option(p, default)` — try `p`, return `default` on uncommitted failure
- `skip_many(p)` / `skip_many1(p)` — repeat `p` discarding results
- `between(open, p, close)` — match `open` + `p` + `close`, return only `p`'s result
- `not_followed_by(p, label~)` — succeed when `p` fails, without consuming input
- `fix(f)` — fixpoint combinator for recursive grammars
- All 8 new combinators exported via root package facade
- 25 new tests across basic/compose/control packages (147 total, up from 122)

## [0.1.16] - 2026-11-13

### Added
- `suberror ParseError` — ParseError is now a `suberror` (not `struct`), auto-upcasting to `Error`
- Accessor methods: `ParseError::pos()`, `ParseError::expected()`, `ParseError::committed()`, `ParseError::context()`
- `Parser::parse_raise()` / `Parser::parse_full_raise()` — raise-based API for `try...catch` usage
- Facade `parse_raise()` / `parse_full_raise()` in root package
- `#warnings("-result_error_return")` on `Result`-returning parse APIs (intentional data-returning design)

### Changed
- `ParseError` changed from `struct` to `suberror ParseError { ParseError(Pos, Array[String], Bool, String) }`
- `ParseError::format()` and `format_with_input()` rewritten to use pattern matching
- `ParseError::commit()` rewritten to use pattern matching
- `control::label()` constructs `ParseError` via constructor instead of struct literal
- All field accesses (`err.committed`, `err.expected`, etc.) changed to method calls (`err.committed()`, `err.expected()`)

## [0.1.15] - 2026-11-13

### Added
- `#alias(return_, deprecated="Use pure instead")` on `pure` — eliminates separate `return_` function
- `#non_exhaustive` on `Method` enum — forward-compatible for future HTTP methods
- `#inline` on `ParseError::commit()` and 14 facade wrapper functions

### Changed
- `return_` is now an alias (deprecated) for `pure` instead of a separate function
- Manual `impl Show for Method` kept (MoonBit deprecated `derive(Show)`, recommends manual impl)

### Removed
- `return_` function definitions in compose/compose.mbt and astrolabe.mbt (replaced by #alias)

## [0.1.14] - 2026-11-12

### Added
- Bilingual doc comments for proof/proof.mbt (7 verified properties)
- Bilingual doc comments for json/json.mbt internal functions
- Bilingual doc comments for http/http.mbt internal functions
- Comprehensive README.md rewrite with bilingual sections

### Changed
- README.md: updated badge to 0.1.13+, added Features section, commitment propagation table,
  formal verification table, expanded HTTP type methods, MoonBit idioms section

## [0.1.13] - 2026-11-12

### Added
- Bilingual (中文/English) doc comments for all public API:
  - `core/core.mbt`: Pos, State, ParseError, Parser, ParseResult
  - `basic/basic.mbt`: char, string, any_char, take, satisfy, end_of_input, peek, skip, char_range, char_class
  - `compose/compose.mbt`: map, bind, pure, return_, seq2/3/4, many/many1, sep_by/sep_by1, count, many_till
  - `control/control.mbt`: commit, alt, choice, label
  - `http/http.mbt`: Method, Version, RequestLine, Header, Request, Uri, parsers, to_string methods
  - `json/json.mbt`: JValue, stringify, value, parse
  - `astrolabe.mbt`: Root facade re-exports

## [0.1.10] - 2026-11-12

### Added
- Z3 SMT formal verification of core semantics (commit/alt backtracking, sequence commits)
- Formal specification documented in `docs/formal-spec.md`
- Comprehensive documentation suite (API reference, tutorial, migration guide)
- Benchmark suite (25 benchmarks across 5 categories)
- CLI demo + 3 examples (URI, CSV, calculator)

### Changed
- License changed from Apache-2.0 to MIT

## [0.9.0] - 2026-11-12

### Added
- Full documentation: README, API reference, tutorial, migration guide
- CHANGELOG.md and CONTRIBUTING.md

## [0.8.0] - 2026-11-12

### Added
- Benchmark suite (25 benchmarks) across 5 categories:
  - `basic_bench`: char, string, satisfy, take, end_of_input
  - `compose_bench`: map, bind, seq2, many, many1, sep_by1, count
  - `control_bench`: alt, choice, commit, label
  - `json_bench`: JSON scalars, objects (10/50/100), arrays (10/100/1000), nested, mixed
  - `http_bench`: HTTP request, headers, URI
- Run via `moon bench --target native benchmarks/`

## [0.7.0] - 2026-11-12

### Added
- CLI demo (`moon run cmd/main`) with interactive JSON/URI/HTTP/CSV/calc showcase
- Example: URI parser (`examples/uri/`)
- Example: CSV header parser (`examples/csv_header/`)
- Example: Arithmetic calculator (`examples/calc/`)
- `Method::to_string()` in HTTP subpackage

## [0.5.6] - 2026-11-12（历史条目：版本号后复用于 2026-11-24 的立项级增强，见上方 0.5.6 条目）

### Added
- Custom parser extension points via `Parser::of(fn)`
- `char_range(lo, hi)` combinator
- `char_class(pred, label)` combinator
- 5+ custom combinator tests

## [0.5.0] - 2026-11-12

### Added
- HTTP parser subpackage (`@astrolabe/http`):
  - Method, Version, RequestLine, Header, Request, Uri types
  - `parse_request_line()`, `parse_header()`, `parse_headers()`, `parse_request()`
  - `parse_uri()`, `parse_uri_string()`, `parse_request_string()`
- 41 HTTP-specific tests

## [0.4.0] - 2026-11-12

### Added
- JSON parser subpackage (`@astrolabe/json`):
  - `JValue` enum (JNull, JBool, JNum, JStr, JArr, JObj)
  - `parse(input)` and `JValue::stringify()`
  - Full escape sequence support including `\uXXXX`
- 21 JSON-specific tests

## [0.3.0] - 2026-11-12

### Added
- `many`, `many1`, `sep_by`, `sep_by1`, `count` combinators
- `many_till(p, end_)` — repeat until end marker (end not consumed)
- `peek(p)` — look ahead without consuming
- `skip(p)` — run and discard result
- `ParseError::format_with_input(err, input)` — error with context snippet and caret

## [0.2.0] - 2026-11-12

### Added
- `map`, `bind`, `pure`, `return_` combinators
- `seq2`, `seq3`, `seq4` sequence combinators
- `commit`, `alt`, `choice`, `label` control combinators
- Commitment semantics: sequences commit on second-parser failure

## [0.1.0] - 2026-11-12

### Added
- Core types: `Pos`, `State`, `ParseError`, `Parser[T]`, `ParseResult[T]`
- Basic combinators: `char`, `string`, `any_char`, `take`, `satisfy`, `end_of_input`
- Root facade package with `pub fn` re-exports
- 30 tests across 4 backends (wasm, wasm-gc, js, native)

## [0.0.1] - 2026-11-12

### Added
- Initial project scaffold
- Published to mooncakes.io as `walkzzz/astrolabe@0.0.1`
