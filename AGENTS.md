# AGENTS.md — walkzzz/astrolabe

MoonBit 位置感知解析器组合子库（参考 OCaml Angstrom，MIT）。主模块 `moon.mod` v0.6.2（mooncakes 0.5.6 已发布 2026-11-24；0.5.7 已发布 2026-11-27）。

## 构建与验证（完成标准）

- `moon check --deny-warn --target all` — 零警告
- `moon test --target all` — 390 测试 × 4 后端全绿（wasm / wasm-gc / js / native）
- `moon bench --target native benchmarks/` — 25+ 基准（含 stdlib JSON 对照）
- `node scripts/check_coverage.mjs` — 覆盖率门槛（core = 100%，native 口径）
- `node scripts/check_coverage_matrix.mjs` — 四后端行覆盖率矩阵（native / js / wasm / wasm-gc 各 100%）
- `node scripts/check_perf.mjs` — 性能门禁：机器无关比值（防 O(n²)）+ 基线×10 上限；`--self-test` 自检
- `node scripts/check_package.mjs` — 打包门禁：`moon package` 九项断言（完整性 / metadata / 无垃圾 / 体量 / 无 BOM）
- `node scripts/verify_published.mjs` — 发布后验证：registry 上真能 `moon add` + 编译 + 运行，metadata 一致
- `node scripts/mutation_test.mjs` — 23 变异点全 KILLED（`SKIPPED` 也算失败）
- `node scripts/metrics.mjs --check` — 缺陷台账：挂载率 100% / 逃逸率不升 / 0 blocker
- `node scripts/check_diff_coverage.mjs` — 变更覆盖率 ≥ 80%（只测新增行，PR 硬门禁）
- `node scripts/check_flaky.mjs --runs 3` — 三轮一致，排除不稳定用例
- `node scripts/select_tests.mjs --run` — 按依赖方向选测（本地快速反馈）
- `node scripts/check_release_ready.mjs` — 以上 + 版本/文档/页面一条命令汇总
- `moon prove` — 7 goals proved（需 Z3；Windows 走 WSL）
- 凡改动 MoonBit 代码，收尾必须回归以上项

## 工程文档（docs/）

- `proposal.md` — 季度评选申报书
- `assessment.md` — 工程评估报告（实测数据 + 竞品分析）
- `comparison.md` — 10 库 parser 竞品矩阵
- `performance_report.md` — 基准报告（含 stdlib JSON 对照：官方快 10~31×，为内核优化量化基线）
- `roadmap.md` — vNext 竞争力路线图（v0.4.0 错误聚合 ✅ / v0.5.0 ParserLike ✅ / v0.6.0 性能+基准 / v0.7.0 Playground）
- `formal-spec.md` — 形式化验证规范（与 proof/proof.mbt 一一对应）
- `testing-strategy.md` — 系统测试方案：不变量 I1–I7、缺陷矩阵 D1–D11、边界清单、验收标准
- `test-control-system.md` — 测试工程控制论：标准/度量/门禁/反馈四环、G1–G20 门禁矩阵
- `iteration-playbook.md` — 反馈驱动迭代：双引擎、六步闭环、RICE + 风险优先、复盘模板
- `defects.json` / `metrics.json` / `diff-coverage.json` / `flaky.json` — 机读真值与度量快照

## 长流程任务协议（防跑偏 + 记锁回）

> 与中枢协议（forCodearts AGENTS.md v1.5）保持一致；完整技能路由表见中枢。本协议默认不启用，满足任一判定才纳入，不自动扩散。

**启用判定**（任一触发，按长流程任务）：多轮任务（>3 步跨轮，产出链路依赖）· 固化承诺（规则/责任人/时限留存备查）· 外部输入（群聊、多方评审与角色反馈）· 高风险操作（发布/合并/迁移/批量修改）· 发起人声明适用。

**启用后执行**：任务清单化（pending/in_progress/completed 跨轮维护，禁止凭记忆续接）· 链路依赖显式化（前置未完成不启动后置）· 承诺固化（写入留存文档，注明日期与来源）· 外部输入归档（来源/结论/采纳状态，未采纳须说明理由）· 高风险操作双确认（影响范围 + 回滚预案，显式批准后执行）· 任务收尾报告。

**循环三步机制（记 → 锁 → 回）**：
- **记**：每步开始前，把已确认的"规则 / 负责人 / 截止时间"写入本任务的留存区块（对话内固定区块；需持久的写入本文件），跨轮次可追溯
- **锁**：遇到与前序约定冲突的新要求，**先停下**：标注冲突来源（哪条前序约定 vs 哪个新要求），询问"谁有权改"——获得有权方（发起人 / 规则 owner）显式确认后才可变更；未确认前按前序约定执行
- **回**：每完成一环，回写一句"已交付 X，下环依赖 Y"（X = 本轮产出物，Y = 下一步的前置依赖），保持链路依赖显式化

**外部输入确认**：禁止在未确认的情况下，把群聊里的某句话当成最终决定——群聊 / 多方评审的意见必须经发起人显式确认（如"按此执行"）后才可纳入交付链。

**边界约束**：协议仅对当前任务生效，任务结束即解除；不因启用而自动修改技能、路由或其他配置；短任务保持轻量流程。
