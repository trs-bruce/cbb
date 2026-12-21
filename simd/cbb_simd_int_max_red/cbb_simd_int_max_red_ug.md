# CBB\_SIMD\_INT\_MAX\_RED 设计文档

| 项目      | 内容                                       |
| ------- | ---------------------------------------- |
| 模块名     | `CBB_SIMD_INT_MAX_RED`                   |
| 所属工程    | CBB\_DP / SIMD 定点算术单元                    |
| 源文件     | `rtl/cbb_simd_int_max_red.v`             |
| 类型      | 纯组合逻辑（无时钟、无复位）                           |
| 功能      | SIMD 定点向量最大值归约（Vector Maximum Reduction） |
| 参考      | 设计约定参考 Synopsys `DW_minmax`              |
| 作者 / 日期 | yang / 2026-09-14                        |

***

## 1. 功能及应用场景

### 1.1 功能概述

`CBB_SIMD_INT_MAX_RED` 将一个打包（packed）的 SIMD 定点向量中的 **所有元素归约（reduce）为一个标量最大值**。

- 输入 `INPUT` 为 `num_inputs` 个宽度为 `input_width` 的定点元素拼接而成的向量；
- 内部为 **纯组合二进制比较器树**，树深 O(log₂N)；
- 通过 `TC` 动态选择有符号 / 无符号比较；
- 输出 `MAX` 位宽与输入元素位宽相同（比较不改变位宽）；
- 模块不含时钟与复位，输入变化后经组合传播延迟输出即为有效结果。

### 1.2 应用场景

| 场景                           | 说明                                              | <br /> | <br />                |
| ---------------------------- | ----------------------------------------------- | :----- | :-------------------- |
| 定点全局最大池化（Global Max Pooling） | 神经网络量化推理中，对 channel 内定点特征向量做 max pooling，一步取出峰值 | <br /> | <br />                |
| 峰值检测（Peak Detection）         | 相关/匹配滤波输出向量中搜索最大幅值，用于捕获时刻估计                     | <br /> | <br />                |
| 向量归一化前处理                     | 求 \`                                            | x      | max\` 类缩放因子时的最大值提取子模块 |
| SIMD 指令集归约指令的执行单元            | 类似 `_mm_reduce_max` / NEON `VMAXV` 的硬件后端        | <br /> | <br />                |

***

## 2. 规格

| 项目                 | 规格                                          |
| ------------------ | ------------------------------------------- |
| 元素个数 `num_inputs`  | 2 \~ 64（默认 8）                               |
| 元素位宽 `input_width` | 4 \~ 64 bit（默认 16）                          |
| 符号模式               | `TC=1`：有符号比较；`TC=0`：无符号比较（运行时可动态切换）         |
| 输出位宽               | 与 `input_width` 相同                          |
| 输出值                | `max(e0, e1, …, eN-1)`；元素相等时任取其一（值相同，结果无歧义） |
| Lane 顺序            | lane0 位于 `INPUT` 最低位段（DW\_minmax 约定）        |
| 时延                 | 纯组合，0 拍；组合传播深度 ≈ ⌈log₂N⌉ 级比较器               |
| 吞吐率                | 每拍 1 个向量（受组合路径关键频率限制，可逐拍背靠背）                |
| 时钟 / 复位            | 无                                           |
| 可综合                | generate / `$clog2` / `$signed` 均为可综合子集     |

***

## 3. 方案分析

### 3.1 方案对比

N 个元素求最大值，最少需要 N-1 次两两比较（锦标赛下界）。可选实现：

| 方案                     | 比较器数     | 逻辑深度        | 评价                                 |
| ---------------------- | -------- | ----------- | ---------------------------------- |
| 串行折叠（时分复用 1 个比较器）      | 1        | N-1 拍       | 需要时钟与状态寄存器，无法单拍出结果，不满足 SIMD 单拍归约需求 |
| 串行级联链 `m = max(m, ei)` | N-1      | O(N)        | 面积最省但关键路径最长，N=64 时深度不可接受           |
| 全并行 one-hot / 前缀网络     | \~N² 或更多 | O(log N)    | 深度与树相当但面积爆炸，无收益                    |
| **二进制比较器树（本方案）**       | **N-1**  | **⌈log₂N⌉** | 面积达到理论下限，深度最短，结构规则、扇出均衡，利于综合映射     |

**结论：采用二进制比较器树**，面积与深度同时最优。

### 3.2 树形结构

内部用扁平二维数组 `tree_elements[layer][index]` 表示：

- `layer 0`：直接从 `INPUT` 解包的原始元素，无符号扩展（比较不改变位宽）；
- `layer 1..NUM_LAYERS`：上一层相邻元素两两比较取大；
- `tree_elements[NUM_LAYERS][0]` 即最终结果 `MAX`。

`num_inputs = 8`（NUM\_LAYERS = 3）：

```
layer0:  e0    e1    e2    e3    e4    e5    e6    e7
          \   /       \   /       \   /       \   /
layer1:    m01         m23         m45         m67
               \        /               \        /
layer2:         m0123                   m4567
                        \               /
layer3:                  MAX ◄──────────
```

### 3.3 非 2 的幂个数的处理（余数直通）

当 `num_inputs` 不是 2 的幂时，每层进入的元素个数可能为奇数，最后一个元素 **直通（passthrough）** 到下一层，保证树结构规则。每层三个编译期常量（见 [rtl/cbb\_simd\_int\_max\_red.v#L106-L108](file:///d:/simd/rtl/cbb_simd_int_max_red.v#L106-L108)）：

```
PREV_CNT = ceil(num_inputs / 2^(layer-1))   // 进入本层的元素个数
PAIRS    = PREV_CNT >> 1                    // 本层两两比较的对数
REM      = PREV_CNT & 1                     // 奇数个时余 1 个直通
```

`num_inputs = 6`（NUM\_LAYERS = 3）逐层展开：

| layer | PREV\_CNT | PAIRS | REM | 本层输出          |
| ----- | --------- | ----- | --- | ------------- |
| 1     | 6         | 3     | 0   | m01, m23, m45 |
| 2     | 3         | 1     | 1   | m0123, e5(直通) |
| 3     | 2         | 1     | 0   | MAX           |

```
layer0:  e0   e1   e2   e3   e4   e5
          \  /     \  /     \  /
layer1:   m01      m23      m45
             \     /          │
layer2:      m0123            │ (直通, REM=1)
                 \            │
layer3:           MAX ◄───────┘
```

### 3.4 有符号 / 无符号比较

比较数据通路只有一份，通过 `TC` 在比较器前端选择比较语义（见 [rtl/cbb\_simd\_int\_max\_red.v#L114-L120](file:///d:/simd/rtl/cbb_simd_int_max_red.v#L114-L120)）：

- `TC = 1`：`$signed(a) > $signed(b)`，按补码比较；
- `TC = 0`：无符号原码比较。

选择器位于每个比较节点内部，`TC` 为静态配置信号时综合后仅保留一条分支，不增加关键路径。

### 3.5 参数合法性检查

`num_inputs`、`input_width` 超出 \[2,64] / \[4,64] 范围时，elaboration 期通过 `generate + initial $display/$finish` 直接终止仿真（见 [rtl/cbb\_simd\_int\_max\_red.v#L53-L82](file:///d:/cbb_simd_final/cbb_simd/rtl/cbb_simd_int_max_red.v#L53-L82)），防止错误配置静默生成错误硬件。综合工具忽略 `initial`，不影响综合。

***

## 4. 配置参数

| 参数            | 类型         | 默认值                  | 允许范围    | 说明                               |
| ------------- | ---------- | -------------------- | ------- | -------------------------------- |
| `num_inputs`  | parameter  | 8                    | 2 \~ 64 | SIMD lane 数（向量元素个数），非 2 的幂自动余数直通 |
| `input_width` | parameter  | 16                   | 4 \~ 64 | 单个元素位宽                           |
| `NUM_LAYERS`  | localparam | `$clog2(num_inputs)` | —       | 比较树层数（编译期推导）                     |
| `MAX_WIDTH`   | localparam | `input_width`        | —       | 输出位宽（编译期推导）                      |

参数越界时 elaboration 报错并 `$finish`，错误信息格式：`ERROR CBB_SIMD_INT_MAX_RED: ...`。

***

## 5. 接口

| 信号      | 方向     | 位宽                       | 描述                                                                                       |
| ------- | ------ | ------------------------ | ---------------------------------------------------------------------------------------- |
| `INPUT` | input  | `num_inputs*input_width` | 打包 SIMD 向量。lane i 占用 `INPUT[(i+1)*input_width-1 : i*input_width]`，**lane0 位于最低位**（DW 约定） |
| `TC`    | input  | 1                        | Two's-Compare：`0` = 无符号比较，`1` = 有符号（补码）比较                                                |
| `MAX`   | output | `input_width`            | 归约结果 = 全体元素最大值                                                                           |

接口示意：

```
                      ┌──────────────────────────┐
  INPUT [N*W-1:0] ───►│                          │
                      │   CBB_SIMD_INT_MAX_RED   │───► MAX [W-1:0]
  TC               ───►│   (纯组合比较器树)         │
                      └──────────────────────────┘
```

使用示例：

```verilog
CBB_SIMD_INT_MAX_RED #(
    .num_inputs  (8),
    .input_width (16)
) u_max_red (
    .INPUT (vec8x16),   // {e7,e6,...,e0}
    .TC    (1'b1),      // 有符号比较
    .MAX   (max_val)
);
```

***

## 6. 时序图

本模块为 **纯组合逻辑**，无时钟、无复位，时序特性为"输入变化 → 经组合传播延迟 t\_red → 输出稳定"：

![纯组合归约 IO 时序](figures/io_timing.svg)

- `t_red` = NUM\_LAYERS 级「比较器 + 2:1 选择器」级联的组合传播延迟；
- `INPUT` 或 `TC` 每次变化后，需等待 `t_red` 再采样 `MAX`；
- 若上游逐拍送数，则 `t_red` 必须小于单拍周期，即时序约束为组合路径约束（见 §7）。

树内传播示意（`num_inputs=8`，每层一级延迟 d）：

![比较树逐层传播](figures/tree_propagation.svg)

> 波形源文件（WaveDrom JSON）：[io_timing.json](timing/io_timing.json)、[tree_propagation.json](timing/tree_propagation.json)，可用 [WaveDrom Editor](https://wavedrom.com/editor.html) 打开编辑。

***

## 7. PPA

> 以下实测数据来自 `num_inputs=8, input_width=16`（L8\_W16）配置的综合报告

### 7.1 面积（Area）

- 比较器数量 = `num_inputs - 1`，为 N-1 次比较的 **理论下限**，本方案不多用一个比较器，面积最优；
- 每个节点 = 1 个 `input_width` 位大小比较器（量级 ≈ 位宽的减法/借位逻辑）+ 1 个 2:1 MUX；
- 经验面积量级：`Area ∝ (num_inputs-1) × input_width × C_cmp`，典型配置对比（相对量，仅供横向参考）：

| 配置       | 比较器数 | 树深 |
| -------- | ---- | -- |
| 8 × 16b  | 7    | 3  |
| 16 × 16b | 15   | 4  |
| 32 × 16b | 31   | 5  |
| 64 × 16b | 63   | 6  |

**实测综合面积（L8\_W16）**：

| 项           | 数值                                |
| ----------- | --------------------------------- |
| 组合逻辑面积      | 130.13 µm²                        |
| 非组合（时序）面积   | 0.00 µm²（纯组合，无寄存器）                |
| Buf/Inv 面积  | 13.18 µm²（其中 Inv 132 个 / Buf 5 个） |
| 总 cell area | 130.13 µm²                        |
| Leaf cell 数 | 662（全组合，0 时序）                     |
| 端口数 / 网络数   | 145 / 791                         |

实测面积与经验估算量级一致：8×16b 配置 7 个比较节点，662 个 leaf cell 折合每节点约 95 cell，符合「比较器 + MUX」结构预期。

### 7.2 性能（Timing）

- 关键路径 = `NUM_LAYERS` 级「magnitude 比较 + MUX」级联；
- 深度仅 ⌈log₂N⌉，N=64 时也只有 6 级，远优于串行链的 64 级；
- 组合路径约束建议（综合脚本）：

```tcl
set_max_delay $PERIOD -from [get_ports INPUT] -to [get_ports MAX]
set_max_delay $PERIOD -from [get_ports TC]    -to [get_ports MAX]
```

- 若目标频率下 `t_red` 超预算，优先方案：在 `INPUT/TC` 端口前级（寄存）或在树中层间插寄存器切层（需上层配合流水化，本模块保持纯组合形态）。

**实测时序（L8\_W16，vclk 周期 2.0ns）**：

| 项                   | 数值                                                         |
| ------------------- | ---------------------------------------------------------- |
| 虚拟时钟周期              | 2.00 ns（等效 500 MHz）                                        |
| 关键路径长度（arrival）     | 1.59 ns                                                    |
| 关键路径逻辑级数            | 59                                                         |
| Critical Path Slack | +0.01 ns（MET，时序收敛）                                         |
| 违例路径数               | 0                                                          |
| 关键路径起止              | `INPUT[0]` → `MAX[12]`                                     |
| data required time  | 1.60 ns（含 input ext. delay 0.30 + clock uncertainty −0.10） |
| Hold 违例             | 0                                                          |

时序收敛：关键路径从 `INPUT[0]` 到 `MAX[12]`，逻辑级数 59 级（主要为 magnitude 比较的进位链 + 多级 MUX 选择），arrival 1.59 ns < required 1.60 ns，Slack +0.01 ns，时序 MET。说明 8×16b 配置在 12nm FF / SSG 工况下可稳定运行于 500MHz 等效组合约束。

### 7.3 功耗（Power）

- 纯组合，无时钟树、无寄存器翻转，静态功耗可忽略；
- 动态功耗 ∝ 输入翻转率 × 内部节点电容，与 `num_inputs × input_width` 成正比；
- `TC` 为静态信号，不贡献翻转，仅影响综合保留的比较分支；
- 降功耗建议：上游数据无效时保持 `INPUT` 稳定（输入保持 / 上游 clock gating），避免比较树空翻。

**实测功耗（L8\_W16，low effort 估算）**：

| 项                     | 数值           | 占比   |
| --------------------- | ------------ | ---- |
| 单元内部功耗（Cell Internal） | 23.03 µW     | 24%  |
| 网络翻转功耗（Net Switching） | 71.98 µW     | 76%  |
| **总动态功耗**             | **95.01 µW** | 100% |
| 漏电功耗（Cell Leakage）    | 716.10 nW    | —    |

功耗全部归入 `combinational` 组（100%），`register` / `clock_network` / `sequential` 组均为 0，印证纯组合无时钟树设计。动态功耗中网络翻转占主导（76%），与无寄存器、信号直通翻转率高的组合路径特性一致；漏电 716 nW 相对动态功耗可忽略。

### 7.4 综合 / Lint 注意事项

| 项       | 说明                                                                            |
| ------- | ----------------------------------------------------------------------------- |
| 可综合性    | 全部为 RTL 可综合子集；`initial $display/$finish` 仅用于仿真期参数检查，综合工具忽略                    |
| Lint    | 参数检查的 `initial` 可能触发 lint 警告，属预期设计，可添加 waiver                                 |
| 多驱动     | `tree_elements[layer][PAIRS]` 在 `REM=0` 时无驱动、`REM=1` 时单驱动，由 generate 条件保证无多驱动 |
| 未用 lane | 无；所有 lane 均参与比较                                                               |

**实测 Lint 结果（SpyGlass W-2024.09-SP2，goal** **`lint/lint_rtl`）**：

| 项       | 数值           |
| ------- | ------------ |
| Error   | 0            |
| Warning | 0            |
| Info    | 2            |
| Waiver  | 0（无需 waiver） |

2 条 Info 均为设计读取信息，非违例：

- `DetectTopDesignUnits`：检测到 `CBB_SIMD_INT_MAX_RED` 为顶层设计单元（[rtl/cbb\_simd\_int\_max\_red.v#L24](file:///d:/cbb_simd_final/cbb_simd/rtl/cbb_simd_int_max_red.v#L24)）；
- `ElabSummary`：elaboration 摘要。

SignalUsageReport（W123 / W240 / W528）均无违例，多 bit 信号使用完整；CombLoop 检查无组合环路。Lint 全绿通过，文档预期「`initial` 触发 lint 警告需 waiver」的情况 **未发生**——综合/lint 工具正确识别了 elaboration 期参数检查结构，无额外告警。

***

## 8. 验证结果

> 仿真与覆盖率数据来自 VCS W-2024.09-SP1 仿真（2026-09-14），详见 [scripts/sim.sh/log/sim.log](file:///d:/cbb_simd_final/cbb_simd/scripts/sim.sh/log/sim.log) 与 [scripts/sim.sh/coverage\_report/](file:///d:/cbb_simd_final/cbb_simd/scripts/sim.sh/coverage_report/)。

### 8.1 仿真状态

| 项           | 结果                        |
| ----------- | ------------------------- |
| 仿真器         | VCS W-2024.09-SP1         |
| 仿真状态        | **ALL TESTS PASSED**      |
| PASS / FAIL | 68414 / 0                 |
| 仿真时间        | 3,420,700,000 ps（3.42 ms） |
| CPU 时间      | 0.610 s                   |

功能正确性：全部测试用例（含边界值、全 0、全 1、随机向量、bit-walk、饱和值等）均通过，无功能失败。

### 8.2 功能覆盖率

| 功能点           | 覆盖情况                              |
| ------------- | --------------------------------- |
| `TC` 模式       | `0→1` / `1→1`（有符号 + 无符号两种比较模式均覆盖） |
| `Data_A_byte` | 256 / 256                         |
| `Data_B_byte` | 256 / 256                         |
| `MaxO_A_byte` | 256 / 256                         |
| `MaxO_B_byte` | 256 / 256                         |

输入数据字节空间（256 个取值）100% 覆盖，且两路输入（A/B）与对应输出（MaxO\_A/MaxO\_B）字节值空间均遍历完毕。

### 8.3 代码覆盖率

测试平台例化了 3 种参数配置的 DUT 实例，覆盖 2 的幂 / 非 2 的幂（余数直通）两类结构：

| 实例   | 配置      | NUM\_LAYERS | 余数直通（REM）       | SCORE | LINE | COND | TOGGLE | BRANCH |
| ---- | ------- | ----------- | --------------- | ----- | ---- | ---- | ------ | ------ |
| U\_A | 4 × 8b  | 2           | 无               | 100%  | 100% | 100% | 100%   | 100%   |
| U\_B | 6 × 16b | 3           | 有（layer2 REM=1） | 100%  | 100% | 100% | 100%   | 100%   |
| U\_C | 8 × 16b | 3           | 无               | 100%  | 100% | 100% | 100%   | 100%   |

**DUT 全部 3 个配置实例代码覆盖率 100%**（LINE / COND / TOGGLE / BRANCH 均满分）：

- `num_inputs=6`（U\_B）在 layer2 触发 `REM=1` 余数直通分支，验证了 [§3.3](#33-非-2-的幂个数的处理余数直通) 的奇数元素直通路径；
- 有符号 / 无符号两条比较分支（`TC==1` / `TC==0`）及各比较器取大选择（`a>b` true/false）均完整翻转。

测试平台整体覆盖率（含 tb 自身未覆盖分支）：

| SCORE | LINE  | COND  | TOGGLE | BRANCH |
| ----- | ----- | ----- | ------ | ------ |
| 83.06 | 97.21 | 95.00 | 48.23  | 91.80  |

> 说明：整体 SCORE 83.06 主要受测试平台 `toggle` 覆盖（48.23%）拉低，属 tb 内部计数器 / 控制信号未全翻转所致，DUT 侧覆盖率已 100% 满足交付要求。

### 8.4 验证小结

| 维度         | 工具              | 结果                                       |
| ---------- | --------------- | ---------------------------------------- |
| 仿真功能       | VCS             | 68414/68414 PASS，0 FAIL                  |
| 代码覆盖率（DUT） | VCS + urg       | LINE/COND/TOGGLE/BRANCH 100%（3 配置）       |
| 功能覆盖率      | 自检              | TC 双模式 + 字节空间 256/256 全覆盖                |
| Lint       | SpyGlass        | 0 Error / 0 Warning（全绿，无 waiver）         |
| 综合         | Design Compiler | 时序 MET（Slack +0.01ns），0 违例，面积 130.13 µm² |

模块通过综合、仿真、Lint 三项检查，达到 RTL 交付标准。
