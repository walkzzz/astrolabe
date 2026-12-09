# astrolabe 系统测试方案

> 版本：0.6.0 ｜ 适用模块：`walkzzz/astrolabe` 及 `core` / `char` / `sequence` / `branch` / `examples/*`
> 目标：让"能跑通"变成"可验收"——用可复现的用例钉住每一个组合子语义边界，尤其是 Unicode 与分支回溯。

## 1. 为什么需要重做测试方案

十一月黑客松的验收反馈有两条：**合法 Unicode 字面量导致崩溃**，以及**嵌套分支忽略显式截断、接受本应拒绝的输入**。
当时的测试集 239 条全部通过，却完全没有覆盖这两类缺陷——这不是"漏测一两个 case"，而是测试设计缺少了两个维度：

1. **字符域维度**：只测了 ASCII 与 BMP 汉字，没测 UTF-16 代理对（emoji、U+10000 以上）。
2. **失败路径维度**：只测了"成功解析"和"从一开始就失败"，没测"消耗了一部分再失败"。

因此本方案的出发点是：**以状态机（`State.offset` / `State.pos`）为不变量中心**，把每个组合子拆成"成功推进多少 / 失败回滚到哪"两个断言，而不是只断言最终值。

## 2. 被测系统的核心不变量

| 编号 | 不变量 | 违反后果 |
| --- | --- | --- |
| I1 | `State.offset` 是 **code point 索引**，永远不落在代理对中间 | `get_char` 返回 `None` → `unwrap` panic |
| I2 | `remaining()` / `is_eof()` / `slice()` 与 `offset` 同域（code point） | `take(n)` 越界、切片错位 |
| I3 | 未承诺失败必须**回滚** `offset` 与 `pos` | 分支/重复组合子从错误位置继续，接受非法输入 |
| I4 | 已承诺失败必须**传播**且不回溯 | 错误恢复语义失效 |
| I5 | 前瞻（`peek` / `not_followed_by`）**零副作用** | 观测行为改变被观测对象 |
| I6 | 重复组合子对零宽匹配必须防护，不得死循环 | 挂死 |
| I7 | `stringify` 输出必须是合法 JSON，且与解析互为逆运算 | round-trip 崩溃或数据损坏 |

## 3. 缺陷清单与回归矩阵

表中每条都是本轮**已复现、已修复、已有测试钉住**的缺陷。

| ID | 缺陷 | 触发条件 | 根因 | 回归测试 |
| --- | --- | --- | --- | --- |
| D1 | 输入含 emoji 时 `take`/`string`/`advance_by` 崩溃 | `"中文😀"` 上 `take(4)` | `offset` 用 code point 索引，但 `length()` 是 UTF-16 单元数，`advance_one` 越界后 `unwrap(None)` | `core/unicode_state_wbtest.mbt`、`char/unicode_char_wbtest.mbt` |
| D2 | `slice` / `parse_prefix` 对非 BMP 输入切错位置 | 前缀含 emoji | `input[a:b]` 是 UTF-16 索引，与 `offset` 不同域 | 同上 + `parse_prefix returns code-point aligned remainder` |
| D3 | `alt` 不回滚，第二分支从脏位置继续 | `alt(count_min_max(2,3,'a'), 'b')` 输入 `"ab"` 返回成功 | `alt` 未保存/恢复游标 | `branch/state_semantics_wbtest.mbt` |
| D4 | `choice` / 嵌套 `alt` 继承 D3 | 三层嵌套 | 同 D3 | `nested alt respects truncation boundary` |
| D5 | `not_followed_by` 在匹配成功时泄漏游标 | `not_followed_by(char('a'))` 作用于 `"ab"` | 失败分支未回滚 | 同文件 |
| D6 | `recover` 在脏状态上执行 fallback | `recover(consume(3), ...)` 作用于 `"ab"` | 未回滚 | 同文件 |
| D7 | `peek` 内层失败时泄漏游标 | `peek(fail_after_consume)` | 失败分支未回滚 | `char/unicode_char_wbtest.mbt` |
| D8 | `many` / `many1` / `sep_by` 在最后一次未承诺失败后留下部分消耗 | `sep_by(a, ',')` 作用于 `"a,a,"` 吃掉尾部逗号 | 失败分支未回滚 | `sequence/state_semantics_wbtest.mbt` |
| D9 | JSON `\uD83D\uDE00` 合法代理对被拒 | 任何 astral 转义 | `hex4_to_char` 单码点直转，无代理对合成 | `examples/json/json_unicode_wbtest.mbt` |
| D10 | `JValue::stringify` 对含 emoji 的字符串崩溃 | `JStr("😀").stringify()` | 用 `s.length()` 遍历 UTF-16 单元并 `get_char` | 同上 |
| D11 | `stringify` 不转义 C0 控制字符，产出非法 JSON | `JStr("\u{1}")` | 只处理了 `"` `\` `\n` `\r` `\t` | 同上 |

### 3.1 第二轮：由 oracle 发现的缺陷（D12–D20）

这 9 条不是"有人报 bug"，而是差分 / 字节级模糊在**发布前**主动找出来的——它们此前都能通过全部单元测试与 100% 覆盖率。

| ID | 缺陷 | 发现方式 | 回归测试 |
| --- | --- | --- | --- |
| D12 | JSON 接受前导零（`01`、`-01`） | 差分（参考实现拒绝） | `json_strict_wbtest.mbt` |
| D13 | JSON 接受裸小数点（`1.`、`1.e5`） | 差分 | 同上 |
| D14 | JSON 字符串接受裸控制字符（TAB/LF/0x01） | 差分 | 同上 |
| D15 | URI scheme 未校验字符集（`1http://`、`ht tp://`） | 字节模糊（结构不变量） | `http_strict_wbtest.mbt` |
| D16 | URI host 接受空格/控制符/分隔符（`exa mple.com`、`a@b`） | 字节模糊 | 同上 |
| D17 | 越界端口被静默降级为 `None`（`:999999`） | 字节模糊 | 同上 |
| D18 | Header 名不符合 RFC 7230 token 文法 | 字节模糊 | 同上 |
| D19 | Header 值接受 C0 控制字符 | 字节模糊 | 同上 |
| D20 | `parse_uri_string` 用前缀语义，尾部垃圾被忽略 | 字节模糊 + 人工复核 | 同上 |

### 3.2 第三轮：由 oracle 加固发现的缺陷（D22–D24）

| ID | 缺陷 | 发现方式 | 回归测试 |
| --- | --- | --- | --- |
| D22 | `Content-Length` 十进制累加在 `Int` 上回绕，`9999999999` 被算成 `1410065407`，报错类型也错 | framing 层边界用例 | `http_framing_wbtest.mbt` |
| D23 | 无嵌套深度上限，2000 层数组直接打穿 wasm 栈 | 规模用例 | `json_scale_wbtest.mbt` |
| D24 | chunked 解码对 `FFFFFFFF` 这类超大 chunk size 未先判溢出 | framing 层边界用例 | `http_framing_wbtest.mbt` |

教训：覆盖率、变异、单元测试都在回答"代码有没有被执行/被断言"，**没有一个在回答"行为和外部世界是否一致"**。差分与模糊补的正是这一层。

## 4. 测试分层

| 层 | 位置 | 关注点 | 规模 |
| --- | --- | --- | --- |
| L1 单元 | `*/_wbtest.mbt` | 单函数输入输出 | 239 条（存量） |
| L2 状态语义 | `core/` `char/` `sequence/` `branch/` 的 `*_wbtest.mbt` | 成功推进量 / 失败回滚点 / 承诺传播 | 新增 46 条 |
| L3 编码边界 | `core/unicode_state_wbtest.mbt`、`char/unicode_char_wbtest.mbt`、`examples/json/json_unicode_wbtest.mbt` | ASCII / BMP / astral / 代理区 / 组合符 / 控制字符 | 新增 30 条 |
| L4 示例端到端 | `examples/{json,http,ini,csv_header,calc,uri}` | 真实文法在真实输入上的行为 | 存量 |
| L5 证明 | `proof/` | 关键组合子的形式化性质 | 存量 |
| L6 变异/覆盖率 | `scripts/mutation_test.mjs`、`scripts/check_coverage.mjs` | 测试是否真的能杀死变异体 | 存量 |
| L7 测试预言 | `examples/json/json_differential_wbtest.mbt`、`examples/http/http_bytefuzz_wbtest.mbt`、`combinator_laws_wbtest.mbt` | 与外部实现一致 / 随机字节不崩 / 代数律成立 | 新增 27 条 |
| L8 协议状态机 | `examples/http/framing.mbt` + `http_framing_wbtest.mbt` | CL/TE 互斥、chunked 语法、字节级长度、非法 UTF-8 | 新增 9 条 |
| L9 跨语言与规模 | `cmd/cross` + `scripts/cross_json_diff.mjs`、`cmd/scale` + `scripts/check_scale.mjs`、`json_scale_wbtest.mbt` | 语言外预言 / 线性增长 / 深嵌套与大输入 | 新增 4 条 + 2 脚本 |

## 5. 边界清单

### 5.1 Unicode / 编码

- 空串、单 ASCII、BMP 汉字、astral（U+10000、U+1F600、U+10FFFF）、组合附加符（`e` + U+0301）、控制字符（U+0000、U+001F、U+007F）
- 混合串：`"中文😀"`（前 BMP 后 astral）、`"😀中文"`（前 astral 后 BMP）
- `slice` 越界：`start > end`、`start < 0`、`end > length`
- `advance_by(0)`、`advance_by(n > remaining)`
- 行号：`\n` 与 astral 混排时 `pos.line` / `pos.column` 的推进
- JSON：`\u0000`–`\uFFFF` 全量（跳过 `\uD800`–`\uDFFF` 应被拒）、代理对合成、孤立代理、非法 hex、不足 4 位、`\u` 后接 EOF

### 5.2 组合子状态

- `alt`：p1 成功 / p1 未承诺失败且部分消耗 / p1 已承诺失败 / 双失败合并
- `choice`：空数组 / 顺序 / 跳过部分消耗的分支
- `attempt`：降级承诺并回滚
- `recover`：回滚后执行 fallback；成功后保留推进
- `not_followed_by`：命中时失败且零消耗；未命中时成功且零消耗
- `many` / `many1`：零次 / 一次 / 多次 / 中途未承诺失败 / 零宽匹配
- `count_min_max`：恰 min / 恰 max / 超过 max 截断 / 不足 min 失败
- `sep_by` / `sep_end_by`：单元素、多元素、尾部分隔符、空输入
- `parse_full`：成功但未到 EOF 必须报 "end of input"

### 5.3 资源与健壮性

- 500 层 JSON 嵌套
- 1000 个 astral 字符逐个 `advance_one`
- 64 个 emoji 拼接后 `stringify` round-trip

## 6. 验收标准

一次提交被视为"可验收"，必须同时满足：

1. `moon test` 全绿（当前 390 条 / 四后端 1560 次执行），且测试数只增不减。
2. `moon check` 无 error、无 `unused_mut` / `unresolved_type_variable` 警告。
3. `node scripts/check_coverage.mjs` 行覆盖率 = 100%（655/655，排除 `examples`/`playground`/`benchmarks`/`cmd`/`proof` 口径）；新增未覆盖行即红。
4. `node scripts/mutation_test.mjs` 变异体全部被杀死。
5. `node scripts/check_version.mjs` 九处版本引用一致。
6. `node scripts/check_release_ready.mjs` 全部 PASS。
7. 本文件中 D1–D11 每条都至少有一条测试，且测试在修复前必须是红的（已人工验证）。
8. `node scripts/check_diff_coverage.mjs` 变更覆盖率 ≥ 80%（只算新增/修改行）。
9. `node scripts/metrics.mjs --check` 回归挂载率 100%、无未关闭 blocker、逃逸率不高于上一轮快照。
10. `node scripts/check_flaky.mjs --runs 3` 三轮全绿（同一用例不得时红时绿）。
11. `node scripts/check_oracles.mjs`：9 个 oracle 在线，用例数不少于登记值，固定种子未变，参考实现仅在 `for "wbtest"` 作用域。
12. `node scripts/cross_json_diff.mjs`：380 条语料与语言外的 `JSON.parse` 判定与语义一致，无豁免条目。
13. `node scripts/check_scale.mjs`：4× 输入耗时不超 8×（advisory，结果落 `docs/scale.json`）；超出只告警不阻断。

## 7. 运行方式

```powershell
# 全量
moon test

# 按层跑（内存友好，避免一次性编译整个 examples）
moon test -p walkzzz/astrolabe/core
moon test -p walkzzz/astrolabe/char
moon test -p walkzzz/astrolabe/sequence
moon test -p walkzzz/astrolabe/branch
moon test -p walkzzz/astrolabe/examples/json

# 只跑本轮新增的语义/编码回归
moon test -f "unicode*"
moon test -f "branch:*"
moon test -f "sequence:*"
moon test -f "json-unicode*"

# 质量工具链
node scripts/select_tests.mjs --run        # 按依赖方向只跑受影响的包
node scripts/check_diff_coverage.mjs       # 变更行覆盖门禁（默认 80%）
node scripts/check_flaky.mjs --runs 3      # 不稳用例检测
node scripts/check_oracles.mjs             # 九类 oracle 在线性与固定种子
node scripts/cross_json_diff.mjs           # 跨语言差分：380 条语料 vs Node JSON.parse
node scripts/check_scale.mjs               # 复杂度 advisory（4× 输入 → 写 docs/scale.json）
node scripts/check_coverage_matrix.mjs     # 四后端行覆盖率矩阵（native/js/wasm/wasm-gc）
node scripts/check_perf.mjs                # 性能回退门禁（比值 + 上限；--self-test 自检）
node scripts/check_package.mjs            # 打包门禁（moon package 九项断言；--self-test 自检）
node scripts/verify_published.mjs         # 发布后验证（registry 上真能装/能编译/能跑；写 docs/published.json）
node scripts/mutation_test.mjs             # 变异门禁（23/23）
node scripts/metrics.mjs --check           # 缺陷台账 / 挂载率 / 逃逸率

# CI 专用（本地一般直接用已装好的工具链，不必跑）
bash scripts/ci/install_moonbit.sh         # 装 moon + 校验 ~/.moon/lib/core 清单，缺则重装一次
```

## 8. 测试预言的落地情况（差分 / 字节级 / 代数律）

本轮的三种 oracle 都有固定种子、可复现、被 `scripts/check_oracles.mjs` 钉死（删掉或削弱即红）。

- **外部差分测试（已完成）**：`examples/json/json_differential_wbtest.mbt`
  - 参考实现：MoonBit 官方 `moonbitlang/core/json`，仅 `for "wbtest"` 作用域引入，不进生产依赖。
  - 三条断言：① 94 条固定语料 + 120 份单字符变异文档的接受/拒绝判定完全一致；② 参考实现序列化出的文本我们必须能解析出等价值；③ 我们序列化出的文本参考实现必须接受，且再回来值不变。
  - 已知且接受的差异：重复键（我们保留全部键值对，参考实现用 Map 覆盖）、嵌套上限（参考实现默认 128，我们显式 512）。
  - 实际战果：抓出 3 个「我们接受、参考实现拒绝」的真缺陷（`01`、`1.`、字符串内的裸 TAB），已修并补 `json_strict_wbtest.mbt`。
- **字节级模糊（已完成）**：`examples/http/http_bytefuzz_wbtest.mbt`
  - 测试侧独立实现 UTF-8 编码与容错解码（非法/截断序列替换为 U+FFFD），在**字节**上做翻转/删除/插入，并对每个语料枚举**全部字节前缀**（模拟网络截断）。
  - URI：40 次变异 × 15 条语料 + 全部前缀；Request：40 × 9 + 全部前缀；另有 9 组非法 UTF-8 专项（孤立续字节、过长编码、代理区编码、5 字节序列）。
  - 断言：不 panic；任何 Ok 结果满足结构不变量（scheme 首字母、host 字符集、port 0–65535、path 起始、header token 文法、header 值无 C0 控制符）。
  - 实际战果：抓出 5 个真缺陷（scheme 任意字符、host 允许空格/控制符、越界端口被静默降级为 None、header 名允许分隔符、header 值允许 C0 控制符），并发现 `parse_uri_string` 用前缀语义导致尾部垃圾被忽略；已修并补 `http_strict_wbtest.mbt`。
- **文法级属性测试（已完成）**：`combinator_laws_wbtest.mbt`
  - 随机生成 60 个深度 ≤3 的组合子表达式（`char`/`any`/`seq`/`alt`/`many`/`not`/`attempt`），在 12 条输入上验证 9 条代数律：求值确定性、`alt` 首成功、`attempt` 可回溯、`alt` 结合律、`seq` 结合律、`many` 不动点、`not_followed_by` 补律且零消耗、`parse_full ⇒ parse_prefix` 余量为空、`recover` 仅在失败时接管。
  - 失败位置只比较「成功/失败 + 承诺」，因为错误位置按「最深推进」合成，不同结合顺序可以合法地不同（这是诊断信息，不是状态语义）。
- **跨语言差分（已完成）**：`scripts/cross_json_diff.mjs` + `cmd/cross/main.mbt`
  - MoonBit 侧不读文件/标准输入，而是把「输入 hex / 判定 / 序列化 hex」按行打到 stdout；Node 侧解码后用**语言外**的 `JSON.parse` 对拍，彻底避开「同一个 parser 自己验证自己」。
  - 语料：220 份结构生成文档（深度 ≤4，含中文、emoji、`\u` 转义、控制符转义、指数/小数、负零）+ 160 份单字符结构变异；固定种子 987654。
  - 断言：① 接受/拒绝判定一致；② 双方都接受时，我们的 stringify 必须被 `JSON.parse` 接受且与 `JSON.parse(输入)` 深相等（数字容差 1e-9）；③ 语料规模下限（OK ≥200、ERR ≥100），防止发射器被悄悄削弱。
  - 实测：380 条全部一致（OK 241 / ERR 139），无豁免名单。
- **HTTP 状态机级模糊（已完成）**：`examples/http/framing.mbt` + `http_framing_wbtest.mbt`
  - 新增 framing 层 `decode_body` / `decode_body_bytes`：`Transfer-Encoding` 与 `Content-Length` 互斥、CL 必须纯十进制且重复值一致、chunked 严格 `size[;ext]CRLF data CRLF`、终止块后不得有余字节、body 一律按**字节**计长、非法 UTF-8 明确报错。
  - 8 条用例覆盖每条错误分支；另对 5 条 chunked 报文做 300 次字节翻转/删除/插入，断言确定性、不 panic、接受即自洽（body 字节数 ≤ 输入字节数）。
  - 实际战果：抓出 1 个真缺陷——`Content-Length` 的十进制累加在 `Int` 上**回绕**，`9999999999` 被算成 `1410065407` 并报成「长度不匹配」而非「非法长度」；已改为逐位溢出检查。
- **复杂度上界（已完成）**：`scripts/check_scale.mjs` + `cmd/scale/main.mbt` + `json_scale_wbtest.mbt`
  - 计时放在 Node 侧：同总字节（8KiB×40 vs 32KiB×10），扣掉 `reps=0` 的进程基线，best-of-3；结果写 `docs/scale.json`。
  - 实测：输入 ×4 → 单次解析耗时 ×4.09（阈值 8），线性证据成立；脚本是 advisory，避免机器抖动变成假红。
  - 正确性侧另有 3 条硬用例：500 层嵌套往返、1 MiB 字符串、10 万元素数组。
  - 实际战果：抓出 1 个真缺陷——2000 层嵌套会把 wasm 栈打穿（`RangeError`），说明**没有显式深度上限**；已加 `MAX_DEPTH = 512`，超限返回 `nesting depth limit`，并区分数组/对象两条递归路径。
- **仍缺（如实登记）**：
  - 跨语言差分目前只覆盖 JSON；HTTP 报文没有独立的第三方实现可对拍，只能靠 RFC 派生断言。
  - `docs/scale.json` 是单机 advisory 记录，不是跨机器基准；内存峰值未采集。