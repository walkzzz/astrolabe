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

## 4. 测试分层

| 层 | 位置 | 关注点 | 规模 |
| --- | --- | --- | --- |
| L1 单元 | `*/_wbtest.mbt` | 单函数输入输出 | 239 条（存量） |
| L2 状态语义 | `core/` `char/` `sequence/` `branch/` 的 `*_wbtest.mbt` | 成功推进量 / 失败回滚点 / 承诺传播 | 新增 46 条 |
| L3 编码边界 | `core/unicode_state_wbtest.mbt`、`char/unicode_char_wbtest.mbt`、`examples/json/json_unicode_wbtest.mbt` | ASCII / BMP / astral / 代理区 / 组合符 / 控制字符 | 新增 30 条 |
| L4 示例端到端 | `examples/{json,http,ini,csv_header,calc,uri}` | 真实文法在真实输入上的行为 | 存量 |
| L5 证明 | `proof/` | 关键组合子的形式化性质 | 存量 |
| L6 变异/覆盖率 | `scripts/mutation_test.mjs`、`scripts/check_coverage.mjs` | 测试是否真的能杀死变异体 | 存量 |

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

1. `moon test` 全绿（当前 345 条 / 四后端 1380 次执行），且测试数只增不减。
2. `moon check` 无 error、无 `unused_mut` / `unresolved_type_variable` 警告。
3. `node scripts/check_coverage.mjs` 行覆盖率 = 100%（645/645，排除 `examples`/`playground`/`benchmarks`/`cmd`/`proof` 口径）；新增未覆盖行即红。
4. `node scripts/mutation_test.mjs` 变异体全部被杀死。
5. `node scripts/check_version.mjs` 九处版本引用一致。
6. `node scripts/check_release_ready.mjs` 全部 PASS。
7. 本文件中 D1–D11 每条都至少有一条测试，且测试在修复前必须是红的（已人工验证）。
8. `node scripts/check_diff_coverage.mjs` 变更覆盖率 ≥ 80%（只算新增/修改行）。
9. `node scripts/metrics.mjs --check` 回归挂载率 100%、无未关闭 blocker、逃逸率不高于上一轮快照。
10. `node scripts/check_flaky.mjs --runs 3` 三轮全绿（同一用例不得时红时绿）。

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
node scripts/metrics.mjs --check           # 缺陷台账 / 挂载率 / 逃逸率
```

## 8. 随机回归的落地情况

- **已完成（确定性随机）**：
  - `examples/json/json_fuzz_wbtest.mbt`：LCG 生成 200 份随机 JSON 文档（含中文、emoji、符号、控制字符、6 层嵌套），断言 `parse → stringify → parse` 是不动点；另用 300 段随机 token 汤验证"永不 panic，且 Ok 结果可稳定重放"。
  - `core/unicode_fuzz_wbtest.mbt`：150 段随机混合文本逐码点推进，校验 `offset == char_length`、`remaining == 0`、`slice(0, offset) == 原文`；对 60 段文本枚举全部前缀长度，校验 `advance_by` 饱和且不越界。
  - 随机种子固定，四后端结果一致（已用 `moon test --target all` 验证 345×4 全绿）。
- **仍缺（明确登记，不算已完成）**：
  - 外部差分测试：与 `moonbitlang/core/json` 比对同一输入集的接受/拒绝判定（需要引入参考实现并接受其对非标准输入的不同宽容度）。
  - 字节级模糊：对 `uri` / `http` 示例做真实随机字节变异（当前只做字符级），用于发现 UTF-8 解码层面的问题。
  - 文法级属性测试：随机生成组合子表达式并验证代数律（结合律、`alt` 交换性等）。