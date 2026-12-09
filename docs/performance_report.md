# 性能基准报告

> 环境：Windows 11 Pro · moon 0.1.20261104 · `moon bench --target native benchmarks/`（release）· 每项 10 × N runs（N 自动调参）
> 快照日期：**2026-11-13** · 基准数：**25 项全通过**（json 13 / http+uri 5 / control 5 / compose 7 / basic 5）
> 复现命令：`moon bench --target native benchmarks/`

## 一、JSON 解析（13 项）

| 基准 | 耗时（均值 ± 标准差） | 区间 | runs |
|---|---|---|---|
| json_null | 4.09 µs ± 172.89 ns | 3.89–4.45 µs | 10 × 23197 |
| json_bool | 4.93 µs ± 396.90 ns | 4.44–5.59 µs | 10 × 22411 |
| json_number | 8.17 µs ± 192.94 ns | 7.87–8.49 µs | 10 × 12203 |
| json_string | 10.59 µs ± 581.06 ns | 10.05–11.85 µs | 10 × 9851 |
| json_object_10 | 102.55 µs ± 8.01 µs | 93.73–120.08 µs | 10 × 1012 |
| json_object_50 | 487.95 µs ± 12.67 µs | 467.41–501.44 µs | 10 × 204 |
| json_object_100 | **1.01 ms** ± 35.87 µs | 963.61 µs–1.06 ms | 10 × 104 |
| json_array_10 | 68.00 µs ± 5.80 µs | 62.91–81.69 µs | 10 × 1545 |
| json_array_100 | 651.20 µs ± 64.56 µs | 594.44–816.37 µs | 10 × 133 |
| json_array_1000 | 9.27 ms ± 2.27 ms | 6.24–12.86 ms | 10 × 15 |
| json_nested_5 | 50.78 µs ± 2.73 µs | 48.27–57.84 µs | 10 × 2005 |
| json_nested_10 | 92.73 µs ± 1.11 µs | 91.33–94.43 µs | 10 × 1069 |
| json_mixed | 96.05 µs ± 1.35 µs | 94.17–97.96 µs | 10 × 1024 |

**解读**：标量解析 4–11 µs；对象/数组规模近似线性（object_10→100：102 µs→1.01 ms，≈10 倍规模 ≈10 倍耗时，无超线性放大）；json_array_1000 的 2.27 ms 标准差偏大，属长跑噪声（15 runs），后续可提高采样轮次。

## 二、HTTP / URI 解析（5 项）

| 基准 | 耗时（均值 ± 标准差） | 区间 | runs |
|---|---|---|---|
| http_request_simple | 17.21 µs ± 552.08 ns | 16.64–18.08 µs | 10 × 5742 |
| http_request_5_headers | 68.05 µs ± 2.03 µs | 65.54–71.52 µs | 10 × 1470 |
| http_request_20_headers | 236.43 µs ± 4.84 µs | 230.11–244.45 µs | 10 × 426 |
| http_request_50_headers | 839.61 µs ± 109.17 µs | 665.69 µs–1.03 ms | 10 × 159 |
| uri_parse | 52.40 µs ± 856.95 ns | 51.08–53.61 µs | 10 × 1842 |

**解读**：header 数量线性放大（5→50：68 µs→840 µs）；50_headers 标准差偏大，同上属长跑噪声。

## 三、回溯控制（5 项）

| 基准 | 耗时（均值 ± 标准差） | 区间 | runs |
|---|---|---|---|
| alt_first_fail | 64.93 µs ± 1.77 µs | 62.46–68.16 µs | 10 × 1566 |
| alt_first_match | 12.32 µs ± 319.82 ns | 11.94–12.84 µs | 10 × 8072 |
| choice_last_of_8 | 501.03 µs ± 17.43 µs | 484.67–529.20 µs | 10 × 190 |
| alt_nocommit | 45.28 µs ± 3.10 µs | 41.27–49.86 µs | 10 × 2298 |
| **alt_with_commit** | **798.53 ns** ± 26.42 ns | 755.67–847.62 ns | 10 × 100000 |

**解读**：commit 的价值量化——`alt_with_commit`（承诺后单分支直达）比 `alt_nocommit`（未承诺回溯重试）快约 **57 倍**（798 ns vs 45.28 µs）。这正是"显式回溯控制"卖点（README 对比表 1.2 µs vs 48 µs 的更新口径）。

## 四、组合子（compose 7 项）

| 基准 | 耗时（均值 ± 标准差） | 区间 | runs |
|---|---|---|---|
| map_100 | 12.40 µs ± 692.66 ns | 11.67–13.77 µs | 10 × 7466 |
| map_1000 | 110.45 µs ± 3.73 µs | 105.14–115.45 µs | 10 × 864 |
| bind_100 | 23.13 µs ± 871.16 ns | 22.04–24.63 µs | 10 × 4542 |
| bind_1000 | 214.57 µs ± 5.92 µs | 204.44–222.66 µs | 10 × 452 |
| seq2_100 | 14.32 µs ± 331.86 ns | 13.85–14.92 µs | 10 × 6757 |
| many / sep_by / option | 见 `moon bench` 完整输出 | — | — |

**解读**：map/bind 100→1000 均近似线性（≈9×/≈9.3×），bind 的常数开销约为 map 的 1.9 倍（闭包调用 + 状态传递），符合预期。

## 五、基础组合子（basic 5 项）

char/string/take/satisfy/take_while 系列详见 `moon bench` 完整输出；README 历史口径（char × 1000 ≈ 132 µs）与本次量级一致。

## 五点五、stdlib JSON 对照基准（moonbitlang/core/json，同 workload）

2026-11-13 新增 `benchmarks/stdlib_json_bench.mbt`（`moonbitlang/core/json` 以 `@stdjson` 接入同一 bench 框架，workload 与 astrolabe JSON 基准完全一致）：

| 基准 | moonbitlang/core/json | astrolabe JSON（组合子） | 差距 |
|---|---|---|---|
| object_50 | 28.42 µs ± 598 ns | 487.95 µs ± 12.67 µs | ≈17× |
| object_100 | 56.49 µs ± 1.56 µs | 1.01 ms ± 35.87 µs | ≈18× |
| array_100 | 20.80 µs ± 794 ns | 651.20 µs ± 64.56 µs | ≈31× |
| nested_10 | 8.89 µs ± 213 ns | 92.73 µs ± 1.11 µs | ≈10× |

> **口径提醒（2026-12-08 补记）**：本节 4 行数字取自 2026-11-13 那一轮采集。同机复测同一 workload（object_50 / array_100）当前落在 620–745 µs 与 0.74 ms 一带，比 11-13 慢约 20%——机器/工具链漂移，不是代码退化（0.6.0→0.6.1 的 A/B 用同会话基线，见五点六）。因此"10~31×"应读作**量级结论**，具体倍数要同会话重测才作数。

**诚实定位**：moonbitlang/core/json 是官方手写的高性能解析器；astrolabe JSON 是**组合子能力的教学级示例**（演示 commit/alt/seq 在真实文法上的组合），性能对比的意义是为 v0.6.0 组合子内核优化（String View / 惰性行列 / 热路径减分配）提供量化基线——当前 10~31× 差距即优化空间上界。组合子框架的竞争力定位在**可组合性与诊断质量**（见 docs/comparison.md），不在与专项解析器比绝对速度。

## 五点六、v0.6.1 内核热路径优化前后对照（2026-12-08）

v0.6.0 规划里写了"String View 输入表示、惰性行列、热路径减分配"。这一版只做其中**不动输入表示**的那部分
（改表示会牵动全部组合子签名与 100% 覆盖率分母，单独一轮做），共四处：

| 改动 | 位置 | 原实现 | 现实现 |
|---|---|---|---|
| 批量推进 | `core/core.mbt` `State::advance_by` | 循环 n 次 `advance_one`，每步造一个 `Pos` | 扫一遍 `[offset, offset+n)` 数换行，最后一次写入 `pos` |
| 字面量匹配 | `char/char.mbt` `string()` | 每次 `slice` 出新 String 再 `==` | 纯 BMP 快路径逐 code point 比，零临时 String；含代理对才回退 `slice` |
| 连续段消费 | `char/char.mbt` `take_while_step` | 每字符递归 `peek` + `advance_one` | 先扫出连续段长度，再一次 `advance_by` |
| 回溯快照 | `branch` / `sequence` 共 9 处 | 逐字段拷贝 `Pos{line, column, offset}` | `let saved = state.pos`，只持有引用（依赖 `Pos` 不可变约定） |

**测量方法**：同机同 moon 版本；`git stash` 得 before、`git stash pop` 得 after；每档跑两轮，
**取两轮最小值**再算 Δ。取最小值而不是均值，是因为本机噪声大——同一基准跨轮极差可达 ±25%
（例如 `json_object_50` 三轮分别 672 / 663 / 859 µs），单轮数字不能当结论。

### 微基准（确定性收益）

| 基准 | before | after | Δ |
|---|---|---|---|
| string_1000（多字符字面量 ×1000） | 174.37 µs | 77.99 µs | **−55.3%** |
| string_100 | 18.67 µs | 8.73 µs | **−53.2%** |
| take_100_of_1000 | 8.52 µs | 3.99 µs | **−53.2%** |
| end_of_input | 1.48 µs | 969 ns | **−34.5%** |
| char_1000 | 135.65 µs | 121.00 µs | −10.8% |
| char_100 / satisfy_100 / take_10_of_100 | 14.93 / 14.72 / 1.32 µs | 13.80 / 13.67 / 1.24 µs | −7.6% / −7.1% / −6.1% |
| satisfy_1000 | 136.16 µs | 135.68 µs | −0.4% |

### JSON 示例级基准（组合子链端到端）

| 基准 | before | after | Δ |
|---|---|---|---|
| json_object_100 | 1.39 ms | 1.35 ms | −2.9% |
| json_array_10 | 77.76 µs | 76.41 µs | −1.7% |
| json_mixed | 130.45 µs | 131.86 µs | +1.1% |
| json_array_100 | 733.96 µs | 742.90 µs | +1.2% |
| json_object_50 | 620.80 µs | 665.19 µs | +7.2% |
| json_nested_10 | 124.81 µs | 136.55 µs | +9.4% |
| json_array_1000 | 8.61 ms | 9.60 ms | +11.5% |

**诚实结论**：微基准的收益是稳的（效应量远大于同档跨轮差异），JSON 端到端**没有可分辨变化**——
±10% 的来回跳动与跨轮噪声同量级，而且符号不稳定（同一项上一轮是 −5.6%，这一轮是 +7.2%）。
原因有两条，都是结构性的：

1. `benchmarks/json_bench.mbt` 的每个用例是 `parse` + `stringify` 一起跑（`bench_json_parse` 里
   `v.stringify().length()`），stringify 那半边完全不受本次改动影响；
2. `@json.parse` 每次调用都**重建整条组合子链**（`examples/json/json.mbt` 里 `bind(ws(), bind(value(), ...))`
   写在函数体内），基准里这部分固定成本不变。

也就是说："每字符造一个 `Pos`"换成"一次扫描"确实让 `string` / `take_while` 这类词法级组合子快了约一倍，
但这一层在 JSON 这种"长 token 少、标点多"的 workload 里占比很小。要把它变成端到端收益，
下一步得动解析器构造（缓存 / 部分求值）与输入表示，而不是继续磨 `advance_by`。

### 本轮没做的部分（明确标注）

- **String View 输入表示**：会改 `State.chars` 类型与所有组合子签名，牵动 390 个测试与覆盖率分母，单独一轮。
- **惰性行列**：`line` / `column` 现在仍随每次推进计算；改成"只在报错时从 offset 回扫"可以省掉热路径两次加法，
  但同样要看端到端，本轮未验证。
- 上述 A/B 是单机单会话数据，**不构成 CI 性能门禁**；CI 侧仍是 `moon bench` 烟雾跑，数字告警仍是待办。

## 五点七、v0.6.2 JSON 解析器构造位置优化（2026-12-08/09）

五点六留下的话是"下一步得动解析器构造"，这一版就动它，但**只动构造位置，不动文法本身**。

### 问题：每解析一个元素，重建一棵闭包树

`examples/json/json.mbt` 里 `parse_array_tail` / `parse_object_tail` 把子解析器写在循环体内：

```moonbit
while ... {
  let value = (value_at(depth + 1).run)(current)   // 每个元素重建一次
  let after = (ws().run)(value.state)              // 每个元素重建一次
  ...
}
```

`value_at(depth + 1)` 会递归构造 `value()` → `array_()` / `object_()` → 整条 `choice` 链；`ws()` 同理。
数组 1000 个元素就是 1000 棵闭包树的构造 + 立即丢弃。`pair_` 内部的 `string_()` / `ws()` 也是同样写法。

### 改法

在进入循环**之前**把子解析器各构造一次，循环体内只调用 `.run`：`parse_array_tail` 提 `ws_parser` 与
`value_parser`，`parse_object_tail` 提 `ws_parser` 与 `pair_parser`，`pair_` 提 `string_parser`，
`parse` 顶部把 `ws()` / `value()` 提到 `bind` 链之前。语义完全等价（纯函数、无状态捕获），
所以 390 项测试与 655/655 覆盖率不受影响，变异体也不需要新增——这类"构造位置"改动没有可杀的语义变异。

**测量方法**同五点六：baseline 取 v0.6.1 已提交版本两轮最小值，after 取改进版两轮最小值（同机同 moon 版本）。

### JSON 端到端（每项 = parse + stringify）

| 基准 | before | after | Δ |
|---|---|---|---|
| json_array_1000 | 8.61 ms | 4.23 ms | **−50.9%** |
| json_array_100 | 733.96 µs | 410.04 µs | **−44.1%** |
| json_bool | 6.81 µs | 3.91 µs | **−42.6%** |
| json_object_100 | 1.35 ms | 817.75 µs | **−39.4%** |
| json_object_50 | 620.80 µs | 378.16 µs | **−39.1%** |
| json_array_10 | 76.41 µs | 46.64 µs | **−39.0%** |
| json_object_10 | 126.25 µs | 83.13 µs | **−34.2%** |
| json_null | 5.23 µs | 3.48 µs | **−33.5%** |
| json_string | 17.09 µs | 11.56 µs | **−32.4%** |
| json_number | 11.84 µs | 8.28 µs | **−30.1%** |
| json_mixed | 130.45 µs | 92.83 µs | **−28.8%** |
| json_nested_10 | 124.81 µs | 121.21 µs | −2.9% |
| json_nested_5 | 69.12 µs | 67.73 µs | −2.0% |

收益随元素数增长（array_10 −39% → array_1000 −51%），与"省下的是一份 per-element 构造"完全吻合；
`nested_*` 只有 −2~3%，因为嵌套用例的元素少、每层文法构造占比低。标量也降了三成，来自 `parse` 顶部
把 `ws()` / `value()` 提出来——即使是 `null` 也要过一遍 `bind(ws, bind(value, bind(ws, eoi)))`。

### 试验并否决：把整条文法缓存成单例

想法是"文法不变，构造一次就够了"。MoonBit 不支持顶层 `let mut`，改用 `Array[Parser?]` 惰性槽 +
`json_parser()` 取用。编译通过，实测（同机四轮，取两轮最小值两两对照）：

| 基准 | hoist（采用） | 缓存单例 | 差异 |
|---|---|---|---|
| json_null | 3.48 µs | 2.16 µs | −37.9% |
| json_bool | 3.91 µs | 2.64 µs | −32.5% |
| json_number | 8.28 µs | 7.66 µs | −7.5% |
| json_string | 11.56 µs | 12.16 µs | +5.2% |
| json_object_10 | 83.13 µs | 86.88 µs | +4.5% |
| json_object_50 | 378.16 µs | 435.23 µs | **+15.1%** |
| json_object_100 | 817.75 µs | 966.85 µs | **+18.2%** |
| json_array_10 | 46.64 µs | 53.05 µs | **+13.7%** |
| json_array_100 | 410.04 µs | 458.64 µs | **+11.9%** |
| json_array_1000 | 4.23 ms | 5.24 ms | **+23.9%** |
| json_nested_10 | 121.21 µs | 131.67 µs | +8.6% |
| json_mixed | 92.83 µs | 99.38 µs | +7.1% |

方向在两轮独立采集里一致（`object_100` 966 µs → 1.08 ms、`array_1000` 5.24 → 5.39 ms），不是噪声。
结论：缓存只让"一次解析就结束"的微小输入快三成，却让对象/数组慢 10~18%——推测是长期存活的闭包对象
挤占缓存局部性、而短命闭包本来就能廉价回收。**已回退**，代码停在只做构造位置提升的版本，
理由写在 `parse` 的注释里。

### 本轮没做的部分（明确标注）

- **文法部分求值**：比"缓存整个文法"更细——把 `value()` 的 `choice` 链在**模块初始化时**展开成扁平表，
  避免每次 `bind` 嵌套的间接调用。需要 MoonBit 提供可靠的顶层不可变初始化，本轮未验证。
- **String View 输入表示 / 惰性行列**：同五点六，单独一轮。
- `nested_*` 与 `json_string` 的 +5%（缓存版）仍在跨轮噪声边缘，只作方向参考，不作结论。

## 六、与历史口径的差异说明

- README 性能表的数字为早期实测（char×1000 ≈ 132 µs 等）；本次全部以本报告表格为准，后续以 `moon bench` 实时结果为准。
- form 下一步（v0.6.0 性能优化）：String View 输入表示、惰性行列计算；优化后重新采集本报告形成前后对照。

## 七、方法论

- MoonBit bench 框架自动调参 runs；每项报告均值 ± 标准差与 min…max 区间。
- 同机同 moon 版本下重跑即可对照；CI 中 `moon bench --target native benchmarks/` 作为烟雾门禁（防性能回退的具体数字告警为 v0.6.0 规划项）。
