# 测试工程控制论：astrolabe 的落地实现

> 本文把「标准 → 度量 → 门禁 → 反馈」四环控制模型落到本仓库的**具体脚本、阈值和动作**上。
> 不是方法论复述：每个控制点都能用一条命令跑出来。
> 配套文档：[`testing-strategy.md`](./testing-strategy.md)（测试设计与缺陷矩阵）、[`iteration-playbook.md`](./iteration-playbook.md)（迭代节奏）。

## 0. 为什么需要"控制"而不是"更努力地测"

十一月黑客松的驳回提供了一个教科书级的反例：**239 条测试全绿，但验收一测就崩**。

这不是执行力问题，是控制结构问题——当时只有"跑测试"这一个动作，缺了三样东西：

| 缺什么 | 后果 | 现在怎么补 |
| --- | --- | --- |
| 缺**异构输入**标准 | 只用 ASCII/汉字自测，emoji 从未进入输入空间 | 编码边界成为必测维度（D1/D2/D9/D10） |
| 缺**失败路径**标准 | 只断言"成功值"，不断言"失败后游标在哪" | 状态不变量 I1–I7 成为断言对象 |
| 缺**逃逸反馈** | 缺陷在验收才暴露，且没有回灌到用例 | 缺陷台账 + 回归挂载率 100% 门禁 |

结论：**质量不是"测得多"，而是"控制环闭合"**。

## 1. 四环总览

```
         ┌──────────── 标准 Standard ────────────┐
         │  分层规范 / 不变量 / 准入准出          │
         └───────────────┬───────────────────────┘
                         ↓
         ┌──────────── 度量 Measure ─────────────┐
         │  覆盖率 / 变更覆盖率 / 逃逸率 / MTTR   │
         └───────────────┬───────────────────────┘
                         ↓
         ┌──────────── 门禁 Gate ────────────────┐
         │  不达标不许合并（CI 强制）             │
         └───────────────┬───────────────────────┘
                         ↓
         ┌──────────── 反馈 Feedback ────────────┐
         │  缺陷台账 → 根因 → 回归用例 → 阈值调整 │
         └───────────────┬───────────────────────┘
                         └──── 回到标准（收紧/放宽）
```

四环必须**同时**存在。缺标准的度量是无意义的数字；缺门禁的度量是装饰；缺反馈的门禁会僵化成"绕过流程"。

## 2. 标准（Standard）

### 2.1 分层标准

| 层 | 判定 | 位置 | 反馈时长目标 |
| --- | --- | --- | --- |
| L1 单元 | 单函数输入输出 | `*/_wbtest.mbt` | < 10s |
| L2 状态语义 | 成功推进量 / 失败回滚点 / 承诺传播 | `*/state_semantics_wbtest.mbt` | < 10s |
| L3 编码边界 | ASCII / BMP / astral / 代理区 / 控制字符 | `*/unicode_*_wbtest.mbt` | < 30s |
| L4 示例端到端 | 真实文法 × 真实输入 | `examples/*` | < 60s |
| L5 证明 | 组合子形式化性质 | `proof/` | 分钟级 |
| L6 变异 | 测试能否杀死变异体 | `scripts/mutation_test.mjs` | 分钟级 |
| L7 稳定性 | 重复运行是否一致 | `scripts/check_flaky.mjs` | 夜间 |

> 控制要点：**下重上轻**。L1/L2 必须是"改一行就敢跑"的速度，否则开发者会跳过。

### 2.2 不变量标准（本库的核心）

| 编号 | 不变量 | 违反即视为 blocker |
| --- | --- | --- |
| I1 | `offset` 是 code point 索引，不落在代理对中间 | 是 |
| I2 | `remaining` / `is_eof` / `slice` / `parse_prefix` 与 `offset` 同域 | 是 |
| I3 | 未承诺失败回滚 `offset` 与 `pos` | 是 |
| I4 | 已承诺失败传播且不回溯 | 是 |
| I5 | 前瞻零副作用 | 是 |
| I6 | 重复组合子防护零宽匹配（不死循环） | 是 |
| I7 | `stringify` 与 parse 互逆且输出合法 JSON | 是 |

### 2.3 准入 / 准出标准

**准入**（开始改代码前）：
- 变更对应一条缺陷 ID 或迭代条目（见 `docs/defects.json` / Backlog）。
- 已判定影响面（`node scripts/select_tests.mjs` 输出）。
- 已想清楚"这条改动违反哪个不变量、用什么断言钉住"。

**准出**（可以合并/发布）：
- 全量测试绿 + 变更覆盖率 ≥ 80% + 覆盖率不下降 + 0 个未关闭 blocker。
- 新缺陷必须挂回归测试，否则不允许 `status: closed`。
- `docs/metrics.json` 无 violations。

## 3. 度量（Measure）

所有度量都有**唯一真值来源**，不允许手工填数。

| 指标 | 定义 | 真值来源 | 当前值 | 阈值 |
| --- | --- | --- | --- | --- |
| 测试数 | 单后端用例数 × 后端数 | `docs/coverage.json` | 390 × 4 | 只增不减 |
| 通过率 | 通过 / 总数 | `moon test` | 100% | = 100% |
| 行覆盖率 | 可执行行覆盖比例 | `scripts/check_coverage.mjs` | 100% (655/655) | core = 100%，library = 100% |
| **变更覆盖率** | 本次改动可执行行覆盖比例 | `scripts/check_diff_coverage.mjs` | 92.3% (72/78) | ≥ 80% |
| 变异杀伤率 | 被杀死的变异体 / 总数 | `scripts/mutation_test.mjs` | 23/23 | 100%，`SKIPPED` 视为失败 |
| 证明目标 | Why3 通过目标数 | `moon prove` | 7 | 不下降 |
| 缺陷密度 | 缺陷数 / KLOC | `scripts/metrics.mjs` | 6.13 /KLOC | 观察项（趋势） |
| 缺陷逃逸率 | 验收/发布后发现 / 全部 | `scripts/metrics.mjs` | 29.2%（历史累计） | 不高于上一轮 |
| 回归挂载率 | 关闭缺陷中挂回归测试的比例 | `scripts/metrics.mjs` | 100% | = 100% |
| MTTR | 缺陷 opened→closed 平均小时 | `scripts/metrics.mjs` | 26.2h | ≤ 72h |
| Flaky 率 | 跨轮次结果不一致的用例数 | `scripts/check_flaky.mjs` | 0 | = 0 |

### 3.1 为什么把"变更覆盖率"设为硬门禁

全量覆盖率有个致命缺陷：**它会被历史代码稀释，并且无法阻止新代码裸奔**。
一个 94% 覆盖率的仓库，完全可以在新增 200 行无测试代码后仍是 93%——数字几乎不动，风险却全进了主干。

变更覆盖率直接回答"这次改动被测到了吗"，是唯一能对**增量**负责的指标。

### 3.2 逃逸率的口径说明

当前 63.6% 是**历史累计**（11 条缺陷中 7 条在验收后才被发现），它记录的是过去的结构性缺陷，不是本轮质量。
因此门禁用**趋势**而非绝对值：本轮不得高于上一轮快照。等新缺陷持续被左移拦截，这个数字会自然下降——**下降本身就是控制生效的证据**。

## 4. 门禁（Gate）

### 4.1 门禁矩阵

| # | 门禁 | 命令 | 阈值 | 触发时机 | 失败动作 |
| --- | --- | --- | --- | --- | --- |
| G1 | 格式 | `moon fmt --check` | 零差异 | 每次 push/PR | 阻断 |
| G2 | 静态检查 | `moon check --deny-warn --target all` | 零警告四目标 | 每次 push/PR | 阻断 |
| G3 | 接口契约 | `moon info && git diff --exit-code -- '*.mbti'` | 无漂移 | 每次 push/PR | 阻断 |
| G4 | 测试 | `moon test --target {native,wasm,wasm-gc,js}` | 0 失败 | 每次 push/PR | 阻断 |
| G5 | 行覆盖率 | `node scripts/check_coverage.mjs` | core = 100% / library = 100% | 每次 push/PR | 阻断 |
| G6 | 变更覆盖率 | `node scripts/check_diff_coverage.mjs` | ≥ 80% | PR | 阻断 |
| G7 | 变异 | `node scripts/mutation_test.mjs` | 100% 杀死 | 夜间 / 发布前 | 阻断发布 |
| G8 | 证明 | `moon prove` | 全部目标通过 | 每次 push/PR | 阻断 |
| G9 | 版本一致 | `node scripts/check_version.mjs` | 9 点同版 | 每次 push/PR | 阻断 |
| G10 | 文档数字 | `node scripts/check_docs.mjs` | 与真值一致 | 每次 push/PR | 阻断 |
| G11 | 页面数字 | `node scripts/sync_pages.mjs --check` | 9/9 一致 | 每次 push/PR | 阻断 |
| G12 | 缺陷台账 | `node scripts/metrics.mjs --check` | 挂载率 100%、逃逸率不升、0 blocker | 每次 push/PR | 阻断 |
| G13 | Flaky | `node scripts/check_flaky.mjs` | 0 不一致 | 夜间 | 建 issue + 阻断发布 |
| G14 | 一键汇总 | `node scripts/check_release_ready.mjs` | 全 PASS | 发布前 | 阻断发布 |
| G15 | 测试预言 | `node scripts/check_oracles.mjs` | 9 个 oracle 在线、种子未变、参考实现仅 test 作用域 | 每次 push/PR | 阻断 |
| G16 | 跨语言差分 | `node scripts/cross_json_diff.mjs` | 380 条语料与 Node `JSON.parse` 判定+语义一致 | 每次 push/PR | 阻断 |
| G17 | 复杂度 | `node scripts/check_scale.mjs` | 4× 输入耗时不超 8×，写 `docs/scale.json` | 每次 push/PR | advisory |
| G18 | 覆盖率矩阵 | `node scripts/check_coverage_matrix.mjs` | 四后端各 core = 100%，写 `docs/coverage-matrix.json` | 每次 push/PR | 阻断 |
| G19 | 性能回退 | `node scripts/check_perf.mjs` | 同轮比值不越界（O(n²) 探测）+ commit 优势 ≥ 8× + 基线×10 上限，写 `docs/perf-gate.json` | 每次 push/PR | 阻断 |
| G21 | 发布后验证 | `node scripts/verify_published.mjs` | 目标版本在 registry 上可装、可编译、可运行；metadata 与本地 moon.mod 一致；latest 指向它；全过才写 `docs/published.json` | 每次发布后（手动） | 阻断验收 |
| G20 | 打包 | `node scripts/check_package.mjs` | `moon package` 产出可解析；`moon.mod` metadata 齐（name/version/readme/license/description）；仓库每个 `.mbt`/`moon.pkg` 都进包；无 `_build`/`.git` 垃圾；未压缩 ≤ 4 MiB；写 `docs/package.json` | 每次 push/PR | 阻断 |

### 4.2 渐进收紧原则

门禁不是一次上满。本仓库的顺序是（也是推荐顺序）：

1. **先可观测**：先跑，只告警，记录基线（G5/G6 的第一周）。
2. **再卡增量**：先卡变更覆盖率（G6），因为历史债不该由新人背。
3. **最后卡全量**：等基线稳定，再把全量阈值设为"不下降"。

反模式：一上来就把阈值拉到 95% 并全量阻断 → 团队用 `// coverage:ignore` 绕过 → 门禁名存实亡。

### 4.3 门禁的自我约束

门禁本身也需要被测试：
- 每条门禁脚本都必须能**故意失败**一次（改坏一个数字看它是否变红）。
- 门禁不得依赖人工判断（"看起来没问题"不是门禁）。
- 门禁失败信息必须给出**下一个动作**（改哪个文件、跑哪条命令）。

**本轮的真实案例**：修复把 `is_eof` 从 `input.length()` 改到 `chars.length()` 后，变异脚本里 M02 的替换模式不再匹配，运行结果是 `SKIPPED (pattern occurrences=0)`，12 条里 4 条（M02/M03/M05/M12）失效——门禁静默降级成 8/12。若只看"没有 SURVIVED"就宣布通过，就会误以为质量还守着。

对策已落地：

1. **`SKIPPED` 等同失败**：变异脚本把 `skipped > 0` 判为 FAIL，不允许"匹配不到就跳过"。
2. **数量断言化**：`check_docs.mjs` 的 A8 断言 README 徽章 = 脚本变异体数 = `coverage.json` 的 `mutation.total`，删改变异体必须同步三处。
3. **与实现同改**：凡改动被变异覆盖的代码行，同一提交内更新对应变异模式（写进 PR 自检清单）。
4. **季度复核**：每季度核对一次"变异体是否仍覆盖关键不变量 I1–I7"，避免长期只测老路径。

### 4.5 测试预言（oracle）同样要门禁

差分、模糊、属性测试有一个共同弱点：**它们很容易变成摆设**——文件还在，但用例被删到 1 条；种子被改；参考实现被悄悄挪进生产依赖；文档仍写"已完成"。这些都不会让覆盖率掉一个百分点。

所以把 oracle 当作门禁资产来管理（G15）：

- **存在性 + 规模**：`docs/oracles.json` 登记每个文件的用例数下限，少于登记值即红。
- **可复现性**：固定种子必须仍在源码里，换种子必须在同一提交里更新台账。
- **依赖作用域**：参考实现 `moonbitlang/core/json` 必须位于 `for "wbtest"`，且 `@corejson` 不得出现在任何非测试文件。
- **文档真实性**：`docs/testing-strategy.md` 必须把六类 oracle 标为"已完成"；退回"仍缺"即红。

本轮 9 条缺陷（D12–D20）全部由这些 oracle 在发布前发现，验证了"预言不是装饰"。

### 4.4 门禁与 CI 任务的绑定（已接线）

门禁写在文档里不算数，必须挂在流水线上。当前 `.github/workflows/ci.yml` 的任务与门禁对应关系：

| CI job | 触发 | 承载门禁 | 说明 |
| --- | --- | --- | --- |
| `quality` | push / PR | G1 G2 G3 G9 G10 G11 G20 | 另外构建 playground 后跑 `check_pages.mjs`（页面结构 + 11 导出语义） |
| `test` | push / PR | G4 | 四后端正交矩阵，`fail-fast: false` 保证一次看到全部失败 |
| `coverage` | push / PR | G5 | core 100%，library 100% |
| `coverage-matrix` | push / PR | G18 | 四后端逐行覆盖各 100%，上传 `docs/coverage-matrix.json` |
| `perf` | push / PR | G19 | 先跑 `--self-test` 证明门禁会红，再跑 52 基准比值；上传 `docs/perf-gate.json` |
| `diff-coverage` | 仅 PR | G6 | 增量 80%，历史债不追缴；`--base origin/<base_ref>` |
| `defect-closure` | push / PR | G12 | 缺陷台账 + 挂载率 + 逃逸率；上传 `docs/metrics.json` 快照 |
| `flaky` | 每周六 02:00 / 手动 | G13 | 3 轮 native；上传 `docs/flaky.json` |
| `prove` | push / PR | G8 | Why3 + Z3 |
| `examples` | push / PR | — | 可执行示例冒烟（calc / uri / csv_header） |
| `mutation` | 每周六 02:00 / 手动 | G7 | 逐条注入缺陷，防止"测试变绿但没变强"；`timeout-minutes: 180` |
| 发布前 | 本地 | G14 | `check_release_ready.mjs` 一条命令汇总 17 项 |
| 发布后 | 本地 | G21 | `verify_published.mjs` 从 registry 真装一遍 |

设计取舍：

- **增量门禁进 PR，全量门禁进发布**：PR 阶段卡"新增代码是否被测"，发布阶段卡"整体是否达标"，避免历史债压死日常提交。
- **周期门禁单独一套**：flaky 与变异耗时数分钟到数十分钟，放在夜间/手动，不拖慢反馈。
- **每条门禁都要留下机读产物**（`metrics.json` / `diff-coverage.json` / `flaky.json`），否则无法画趋势，控制环就退化成一次性检查。

## 5. 过程控制

### 5.1 左移（提交前）

```powershell
node scripts/select_tests.mjs --run   # 只跑受影响的包
node scripts/check_diff_coverage.mjs  # 本次改动是否被测到
```

本地 30 秒内能拿到的反馈，不要留给 CI。

### 5.2 右移（发布后）

- 发布后 24h 观察：崩溃/panic 上报、示例程序回归。
- 任何线上问题 → 立刻进 `docs/defects.json`（`escaped: true`）→ 补回归测试 → 再修复。
- 夜间跑 `check_flaky.mjs` + `mutation_test.mjs`，把"偶发"和"测试太弱"暴露出来。

### 5.3 变更影响分析（选测）

依赖方向是单向的：`core ← char ← sequence ← branch ← 根包 ← examples`。

因此：
- 改 `core` → 全量（它是所有包的地基）。
- 改 `examples/json` → 只跑 json。

这条规则由 `scripts/select_tests.mjs` 固化，避免"凭感觉挑测试"。

## 6. 缺陷闭环（Feedback）

### 6.1 台账即控制面

`docs/defects.json` 是唯一真值，字段固定：

```json
{
  "id": "D3",
  "severity": "blocker",
  "status": "closed",
  "source": "acceptance",
  "escaped": true,
  "opened": "2026-12-05",
  "closed": "2026-12-07",
  "root_cause": "alt 未保存/恢复 offset 与 pos",
  "regression": ["branch/state_semantics_wbtest.mbt"]
}
```

### 6.2 五步闭环

1. **记录**：统一模板（触发输入、期望/实际、影响面、所属不变量）。
2. **分级**：blocker（违反 I1–I7 或崩溃）/ critical（错误接受/拒绝）/ major（错误信息/性能）/ minor。
3. **修复**：先写**红测试**（复现），再改实现。
4. **验证**：回归测试必须能在修复前失败、修复后通过（这是"回归"的定义，不是"补个测试"）。
5. **复盘**：5 Why 到结构性原因，产出"标准/门禁"层面的改动，而不是只修代码。

### 6.3 沉淀规则（硬约束）

- `status: closed` 且 `regression` 为空 → `metrics.mjs --check` 直接失败。
- 每条 escaped 缺陷必须在 `docs/testing-strategy.md` 的缺陷矩阵里出现。
- 同一不变量被违反两次 → 该不变量升级为"必须新增一条 fuzz/属性测试"。

### 6.4 本轮复盘（5 Why）

**现象**：239 测试全绿，验收崩溃。

1. 为什么崩溃？→ `advance_one` 在非 BMP 输入上 `unwrap(None)`。
2. 为什么没测出来？→ 测试输入只有 ASCII 与 BMP 汉字。
3. 为什么输入空间这么窄？→ 测试是按"函数有什么分支"写的，不是按"输入有什么维度"写的。
4. 为什么按分支写？→ 没有输入维度清单，也没有"边界必须覆盖"的标准。
5. 为什么没有标准？→ 质量活动只被定义为"跑通测试"，没有被定义为"控制环闭合"。

**结构性改进**（已落地）：
- 新增 L3 编码边界层 + 全 BMP 穷举测试（输入维度→用例）。
- 新增状态不变量 I1–I7 并逐条配断言（分支→不变量）。
- 新增缺陷台账 + 回归挂载率门禁（逃逸→闭环）。
- 新增变更覆盖率门禁（防止新代码裸奔）。

## 7. 风险治理

风险 = 影响度 × 发生概率。本库的高风险区（按历史缺陷分布）：

| 风险区 | 影响 | 概率 | 处置 |
| --- | --- | --- | --- |
| `State` 游标语义 | 全库（所有组合子） | 高 | 不变量 I1–I3 + L2/L3 层测试 + 全量回归 |
| `alt` / `choice` 回溯 | 语法正确性（接受非法输入） | 高 | 不变量 I3/I4 + 状态断言 |
| 重复组合子边界 | 死循环 / 吞输入 | 中 | 零宽防护 + `sep_by` 尾部用例 |
| JSON 转义 | 示例可信度 / round-trip | 中 | 全 BMP 穷举 + 代理对专项 |
| 文档与数字漂移 | 发布可信度 | 中 | G9/G10/G11 自动比对 |

**排序原则**：先修"影响全库且概率高"的（core 游标），再修"局部但会静默错"的（sep_by 吞分隔符），最后才是文档类。

## 8. 控制回路自检清单（每次发布前 5 分钟）

- [ ] `moon test` 全绿，测试数不减少
- [ ] `node scripts/check_diff_coverage.mjs` ≥ 80%
- [ ] `node scripts/check_coverage.mjs` 不低于上一版
- [ ] `node scripts/metrics.mjs --check` 无 violations
- [ ] `node scripts/check_flaky.mjs` 0 不一致（夜间已跑过）
- [ ] 新缺陷全部挂回归测试，`docs/defects.json` 已更新
- [ ] `node scripts/check_release_ready.mjs` 全 PASS

任何一项为否 → 不允许发布。**门禁的意义在于它真的能拦住你。**