# CBB_SIMD_INT_SUM_RED 设计文档

---

## 目录

- [1. 功能及应用场景](#1-功能及应用场景)
- [2. 规格](#2-规格)
- [3. 方案分析](#3-方案分析)
- [4. 配置参数](#4-配置参数)
- [5.](#5-接口)[序特性](#6-时序特性)
- [7. PPA](#7-ppa)

---

## 1. 功能及应用场景

### 1.1 功能概述

`CBB_SIMD_INT_SUM_RED` 将一个打包（packed）的 SIMD 定点向量中的 **所有元素归约（reduce）为一个标量和**。

- 输入 `data_i` 为 `NUM_INPUTS` 个宽度为 `INPUT_WIDTH` 的二进制补码定点元素拼接而成的向量；
- 内部为 **纯组合平衡二叉加法树**，树深 O(log₂N)；
- 每个元素先符号扩展到完整精度位宽 `SUM_WIDTH`，再逐层两两相加；
- 输出 `sum_o` 位宽为 `SUM_WIDTH = INPUT_WIDTH + ceil(log2(NUM_INPUTS))`，**完整精度、无截断、无溢出**；
- 定点加法不改变二进制小数点，输出与输入同 Q 格式；
- 模块不含时钟、复位与握手，输入变化后经组合传播延迟输出即为有效结果。

### 1.2 应用场景

| 场景                  | 说明                                                  |
| --------------------- | ----------------------------------------------------- |
| 特征图 Channel Sum    | 神经网络量化推理中，对 channel 内定点特征向量一步求和 |
| 能量/统计量累加       | 已平方数据的能量求和、统计量前级累加                  |
| 批量归一化均值前级    | BN 均值计算中的求和子模块                             |
| SIMD 归约指令执行单元 | 类似 NEON`ADDV` / AVX 水平加法的硬件后端            |

---

## 2. 规格

### 2.0 规格汇总表

> DS 编号命名规范 `DS.CBB_SIMD_INT_SUM_RED.{TYPE}.{NUM}`，TYPE ∈ {INTF, CFG, FUNC, PERF}。

| DS 编号                          | 类型 | 简述                                             |
| -------------------------------- | :--: | ------------------------------------------------ |
| DS.CBB_SIMD_INT_SUM_RED.INTF.001 | INTF | `data_i → sum_o` 纯组合直连，无时钟/复位/握手 |
| DS.CBB_SIMD_INT_SUM_RED.INTF.002 | INTF | packed 打包顺序，lane 0 位于最低位               |
| DS.CBB_SIMD_INT_SUM_RED.CFG.001  | CFG | `NUM_INPUTS` 范围 2~64                         |
| DS.CBB_SIMD_INT_SUM_RED.CFG.002  | CFG | `INPUT_WIDTH` 范围 2~64（有符号补码）          |
| DS.CBB_SIMD_INT_SUM_RED.CFG.003  | CFG | 非法参数在仿真时拒绝                             |
| DS.CBB_SIMD_INT_SUM_RED.FUNC.001 | FUNC | 全 lane 二进制补码有符号求和                     |
| DS.CBB_SIMD_INT_SUM_RED.FUNC.002 | FUNC | 定点二进制小数点位置保持不变                     |
| DS.CBB_SIMD_INT_SUM_RED.FUNC.003 | FUNC | 完整精度输出，无溢出                             |
| DS.CBB_SIMD_INT_SUM_RED.FUNC.004 | FUNC | 平衡二叉加法树结构                               |
| DS.CBB_SIMD_INT_SUM_RED.FUNC.005 | FUNC | 非 2 次幂 lane 末端补零归约                      |
| DS.CBB_SIMD_INT_SUM_RED.PERF.001 | PERF | 组合延迟 O(log₂N)                               |
| DS.CBB_SIMD_INT_SUM_RED.PERF.002 | PERF | 纯组合、无流水寄存器                             |

### 2.1 接口纯组合直连 — DS.CBB_SIMD_INT_SUM_RED.INTF.001

模块为纯组合逻辑，接口仅 `data_i`（输入）与 `sum_o`（输出）两组信号，无 `clk`、无 `rst_n`、无 valid/ready 握手。输出 `sum_o` 在输入 `data_i` 稳定后经组合传播延迟即为有效结果，无周期延迟、无事务概念。

### 2.2 packed 打包顺序 — DS.CBB_SIMD_INT_SUM_RED.INTF.002

输入 `data_i` 为 packed SIMD 向量，lane i 占用 `data_i[(i+1)*INPUT_WIDTH-1 : i*INPUT_WIDTH]`，**lane 0 位于最低位**（DW 约定）。总线降序 `[MSB:0]`。

### 2.3 lane 数范围 — DS.CBB_SIMD_INT_SUM_RED.CFG.001

`NUM_INPUTS` 合法范围 2~64，默认 8。超出范围时 elaboration 报错并 `$finish`。

### 2.4 元素位宽范围 — DS.CBB_SIMD_INT_SUM_RED.CFG.002

`INPUT_WIDTH` 合法范围 2~64，默认 16。输入元素为二进制补码有符号定点数。下限取 2 的理由：2-bit 是最小有意义的补码位宽（1-bit 仅剩符号位无意义），且本模块恒为有符号求和，无需像同族 `CBB_SIMD_INT_MAX_RED` 那样因支持无符号比较而设下限 4。

### 2.5 非法参数拒绝 — DS.CBB_SIMD_INT_SUM_RED.CFG.003

两类参数错误（`NUM_INPUTS` 越界、`INPUT_WIDTH` 越界）在 elaboration 期通过 `generate + initial $display/$finish` 终止仿真，错误信息格式 `ERROR CBB_SIMD_INT_SUM_RED: ...`，防止错误配置静默生成错误硬件。

### 2.6 全 lane 有符号求和 — DS.CBB_SIMD_INT_SUM_RED.FUNC.001

模块对全部 lane 执行二进制补码有符号求和，结果为单一标量。输入元素范围为 `[-2^(INPUT_WIDTH-1), 2^(INPUT_WIDTH-1)-1]`。

### 2.7 定点小数点保持 — DS.CBB_SIMD_INT_SUM_RED.FUNC.002

定点加法不改变二进制小数点位置，因此 `sum_o` 与输入同 Q 格式。例如 Q7.8 的 8-lane 配置输出为 19-bit，其中仍有 8 个小数位。模块不检查各 lane 的 Q 格式是否一致。

### 2.8 完整精度无溢出 — DS.CBB_SIMD_INT_SUM_RED.FUNC.003

`N=NUM_INPUTS` 时，求和范围为 `[-N·2^(INPUT_WIDTH-1), N·(2^(INPUT_WIDTH-1)-1)]`，由 `SUM_WIDTH = INPUT_WIDTH + ceil(log2(N))` 位二进制补码完整覆盖，因此输出永不溢出、永不饱和。

### 2.9 平衡二叉加法树 — DS.CBB_SIMD_INT_SUM_RED.FUNC.004

加法树采用平衡二叉结构，树深 `TREE_DEPTH = ceil(log2(NUM_INPUTS))`，加法器数量 `NUM_INPUTS-1`（理论下限）。相较线性累加链（深度 O(N)），以并行面积换取 O(log₂N) 组合深度。

### 2.10 非 2 次幂补零 — DS.CBB_SIMD_INT_SUM_RED.FUNC.005

当 `NUM_INPUTS` 非 2 次幂时，叶节点补零到下一 2 次幂 `PAD_NUM = 1 << TREE_DEPTH`。0 是加法恒等元，故补零不改变结果、不引入运行时 lane mask。3/5/63 lane 分别补至 4/8/64 叶。

### 2.11 组合延迟 — DS.CBB_SIMD_INT_SUM_RED.PERF.001

关键路径为 `TREE_DEPTH` 级 `SUM_WIDTH` 位加法器级联，组合延迟 O(log₂N)。N=64 时仅 6 级。

### 2.12 纯组合无寄存器 — DS.CBB_SIMD_INT_SUM_RED.PERF.002

模块无时序元件、无时钟树、无复位网络。吞吐由集成方是否打拍决定；集成方若需高频可在输入/输出端自行寄存。

本仓库另提供综合用顶层包装 `CBB_SIMD_INT_SUM_RED_WRAPPER`，在核心输入/输出端各加一级寄存器（2 拍延迟），便于综合时以真实时钟约束并评估打拍后 PPA；核心本身接口与功能不变。综合脚本默认以 wrapper 为顶层（`top_module=wrapper`），核心纯组合流程仍可用 `top_module=core` 运行（约束与实测见 §7）。

---

## 3. 方案分析

### 3.1 方案对比

N 个元素求和，最少需要 N-1 次两两加法（锦标赛下界）。可选实现：

| 方案                               | 加法器数      | 逻辑深度             | 评价                                       |
| ---------------------------------- | ------------- | -------------------- | ------------------------------------------ |
| 串行折叠（时分复用 1 个加法器）    | 1             | N-1 拍               | 需要时钟与状态寄存器，无法单拍出结果       |
| 串行累加链`s = s + ei`           | N-1           | O(N)                 | 面积省但关键路径最长，N=64 时不可接受      |
| **平衡二叉加法树（本方案）** | **N-1** | **⌈log₂N⌉** | 面积理论下限，深度最短，结构规则、扇出均衡 |

**结论：采用平衡二叉加法树**，面积与深度同时最优。

### 3.2 树形结构与完整精度保证

内部用扁平二维数组 `node[layer][index]` 表示：

- `layer 0`：从 `data_i` 解包的各 lane，**符号扩展到 `SUM_WIDTH`**（非 2 次幂补零叶）；
- `layer 1..TREE_DEPTH`：上一层相邻两节点相加，节点数逐层减半；
- `node[TREE_DEPTH][0]` 即最终结果 `sum_o`。

**完整精度自洽性**（本设计核心）：每个叶节点先符号扩展到 `SUM_WIDTH`，之后每一级都是两个 `SUM_WIDTH` 数相加。layer L 的节点最多是 2^L 个 lane 的和，其动态范围严格落在 `INPUT_WIDTH + L` 位内；而 `SUM_WIDTH = INPUT_WIDTH + TREE_DEPTH ≥ INPUT_WIDTH + L`（任意中间层 L ≤ TREE_DEPTH），故每一级加法都不会溢出 `SUM_WIDTH`，全程无截断、无饱和。

`NUM_INPUTS = 8`（TREE_DEPTH = 3）示意：

```
layer0:  e0    e1    e2    e3    e4    e5    e6    e7     （符号扩展到 SUM_WIDTH）
          \   /       \   /       \   /       \   /
layer1:    s01         s23         s45         s67
               \        /               \        /
layer2:         s0123                   s4567
                        \               /
layer3:                  SUM ◄──────────
```

### 3.3 非 2 次幂处理（补零）

与同族 `CBB_SIMD_INT_MAX_RED` 的「余数直通」不同，求和采用**末端补零**：`PAD_NUM = 1 << TREE_DEPTH` 补齐叶节点，缺省叶节点恒为 0（加法恒等元）。这样每层节点数都是偶数、结构完全平衡，无需处理奇数直通路径。

`NUM_INPUTS = 5`（TREE_DEPTH = 3，PAD_NUM = 8）：

```
layer0:  e0   e1   e2   e3   e4   0    0    0
          \  /     \  /     \  /     \  /
layer1:   s01      s23      s40      s00
              \    /              \    /
layer2:        s0123              s4000
                     \           /
layer3:               SUM ◄──────┘
```

### 3.4 符号扩展与定点

符号扩展：`node[0][lane] = {{(SUM_WIDTH-INPUT_WIDTH){data_i[msb]}}, data_i[lane]}`，将补码符号位复制到高位，保证补码加法语义正确。定点加法不改变小数点，`sum_o` 与输入同 Q 格式。

### 3.5 参数合法性检查

`NUM_INPUTS`、`INPUT_WIDTH` 越界时，elaboration 期通过 `generate + initial $display/$finish` 终止仿真（综合工具忽略 `initial`，不影响综合），防止错误配置。

---

## 4. 配置参数

| 参数            | 类型       |                       默认值 | 允许范围 | 说明                                            |
| --------------- | ---------- | ---------------------------: | -------- | ----------------------------------------------- |
| `NUM_INPUTS`  | parameter  |                            8 | 2 ~ 64   | SIMD lane 数（向量元素个数），非 2 次幂自动补零 |
| `INPUT_WIDTH` | parameter  |                           16 | 2 ~ 64   | 单个元素位宽（二进制补码有符号）                |
| `TREE_DEPTH`  | localparam |       `$clog2(NUM_INPUTS)` | —       | 加法树层数（编译期推导）                        |
| `SUM_WIDTH`   | localparam | `INPUT_WIDTH + TREE_DEPTH` | —       | 完整精度输出位宽（编译期推导）                  |
| `PAD_NUM`     | localparam |          `1 << TREE_DEPTH` | —       | 补零后叶节点数（编译期推导）                    |

参数越界时 elaboration 报错并 `$finish`，错误信息格式：`ERROR CBB_SIMD_INT_SUM_RED: ...`。

---

## 5. 接口

| 信号       | 方向   | 位宽                       | 描述                                                                                                                 |
| ---------- | ------ | -------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `data_i` | input  | `NUM_INPUTS*INPUT_WIDTH` | packed SIMD 向量。lane i 占用`data_i[(i+1)*INPUT_WIDTH-1 : i*INPUT_WIDTH]`，**lane 0 位于最低位**（DW 约定） |
| `sum_o`  | output | `SUM_WIDTH`              | 完整精度二进制补码求和结果                                                                                           |

接口示意：

```
                      ┌──────────────────────────┐
  data_i [N*W-1:0] ──►│                          │
                      │   CBB_SIMD_INT_SUM_RED   │───► sum_o [SUM_WIDTH-1:0]
                      │   (纯组合平衡加法树)        │
                      └──────────────────────────┘
```

使用示例：

```verilog
CBB_SIMD_INT_SUM_RED #(
    .NUM_INPUTS  (8),
    .INPUT_WIDTH (16)
) u_sum_red (
    .data_i (vec8x16),   // {e7,e6,...,e0}
    .sum_o  (sum_val)
);
```

### 5.1 综合 Wrapper 接口（CBB_SIMD_INT_SUM_RED_WRAPPER）

本仓库另提供综合用顶层包装 `CBB_SIMD_INT_SUM_RED_WRAPPER`：在核心输入/输出端各加一级寄存器，便于以真实时钟约束综合、评估打拍后 PPA（2 拍延迟）。参数与核心完全一致、原样直通，核心接口与功能不变。

| 信号       | 方向   | 位宽                               | 描述                                      |
| ---------- | ------ | ---------------------------------- | ----------------------------------------- |
| `clk`    | input  | 1                                  | 系统时钟                                  |
| `rst_n`  | input  | 1                                  | 异步复位，低有效；复位期间`sum_o` 清零  |
| `data_i` | input  | `NUM_INPUTS*INPUT_WIDTH`         | packed SIMD 向量，同核心                  |
| `sum_o`  | output | `INPUT_WIDTH+$clog2(NUM_INPUTS)` | 完整精度求和结果（寄存器输出，延迟 2 拍） |

- `data_i` 在时钟沿 1 打入内部寄存器 `din_reg`，组合加法树在其后半个周期内稳定；
- 时钟沿 2 起 `sum_o` 输出沿 1 采样值对应的求和结果，总延迟固定 2 拍；
- `rst_n == 1'b0` 时 `sum_o` 清零；wrapper 仅在综合时作为顶层（`scripts/synth.sh` 默认 `top_module=wrapper`），仿真验证仍以核心为 DUT。

---

## 6. 时序特性

本模块为 **纯组合逻辑**，无时钟、无复位，时序特性为「输入变化 → 经组合传播延迟 `t_red` → 输出稳定」：

- `t_red` = `TREE_DEPTH` 级 `SUM_WIDTH` 位加法器级联的组合传播延迟；
- `data_i` 每次变化后，需等待 `t_red` 再采样 `sum_o`；
- 若上游逐拍送数，则 `t_red` 必须小于单拍周期，即时序约束为组合路径约束；
- 若采用本仓库综合 wrapper 打拍（见 §5.1），关键路径为寄存器到寄存器（reg-to-reg），实测见 §7.2。

### 6.1 Wrapper 打拍时序（2 拍延迟）

![2 拍固定延迟：data_i 在第一个时钟沿采样，sum_o 在第二个沿更新](figures/cbb_simd_int_sum_red_wave_1.png)

![异步低有效复位：rst_n 为 0 期间 sum_o 清零，释放后 2 拍输出有效](figures/cbb_simd_int_sum_red_wave_2.png)

图中配置 `NUM_INPUTS=4`、`INPUT_WIDTH=8`、`SUM_WIDTH=10`，packed `data_i`（lane 0 位于最低位，各 lane 有符号 8-bit），事务数据为：

| 事务 | data_i（4×8bit） | lane 有符号值     | sum_o（10-bit） |
| ---- | ----------------- | ----------------- | --------------- |
| A    | `0x12345678`    | {18, 52, 86, 120} | 276 =`0x114`  |
| B    | `0x01020304`    | {1, 2, 3, 4}      | 10 =`0x00A`   |
| C    | `0x10101010`    | {16, 16, 16, 16}  | 64 =`0x040`   |
| D    | `0xFFFFFFFF`    | {-1, -1, -1, -1}  | -4 =`0x3FC`   |

- 波 1：事务 A 在沿 1 打入 `din_reg`，其求和结果在沿 3（即第 2 个时钟沿后）出现在 `sum_o`，固定 2 拍延迟；
- 波 2：`rst_n == 1'b0` 期间 `sum_o` 保持 0（异步清零），复位释放后第 1 个沿采样事务 A，再经 2 拍输出其和；复位期间输入数据无效（`x`）；
- D 为全 1 向量：4 个 -1 相加得 -4，10-bit 补码 `0x3FC`，验证有符号完整精度（无截断）行为。

---

## 7. PPA

> Phase 4 综合实测数据（DC W-2024.09-SP3 + TSMC 12nm `tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c`，工艺角 SS/0.9V/125℃）。
> 顶层：综合包装 `CBB_SIMD_INT_SUM_RED_WRAPPER`（核心打拍，2 拍延迟，见 §5.1）；约束：真实时钟 `clk` 周期 1.0ns，`set_clock_uncertainty 0.1`，input/output delay 各 0.3ns，`rst_n` 设 ideal_network。
> 纯组合核心流程（`top_module=core`，虚拟时钟 2.0ns）保留，用于组合路径单独评估。

### 7.1 面积（Area）

- 加法器数量 = `NUM_INPUTS - 1`，为 N-1 次加法的理论下限；实测网表中加法器数量与理论值一致（N8 为 7 个）；
- 组合部分面积 `∝ (NUM_INPUTS-1) × SUM_WIDTH`（同核心）；非组合部分为输入/输出两级打拍寄存器，时序单元数 = 打拍位宽（N8 128+19=147、N64 1024+22=1046）；
- 组合单元数低于 `(N-1)×SUM_WIDTH` 的理论位片数（N8 122 < 133、N64 1154 < 1386），因 TSMC 库含 `IAO21`/`AN2` 等复杂门，多步逻辑合并为单单元。

| 配置      | 加法器数 | 树深 | SUM_WIDTH | 组合单元 | 时序单元 | 组合面积 (μm²) | 非组合面积 (μm²) | 总面积 (μm²) |
| --------- | -------- | ---- | --------- | -------- | -------- | ---------------- | ------------------ | -------------- |
| 8 × 16b  | 7        | 3    | 19        | 122      | 147      | 97.32            | 142.25             | 239.57         |
| 64 × 16b | 63       | 6    | 22        | 1154     | 1046     | 892.48           | 1012.19            | 1904.67        |

> 打拍代价：寄存器面积与组合树相当，总面积约为纯组合核心（97.37 / 882.20 μm²）的 2.5（N8）~2.2（N64）倍；组合部分 N64 单元数（1154）高于纯组合流程实测（1040），因 reg-to-reg 约束下 Ultra 重映射策略不同。

### 7.2 性能（Timing）

打拍后关键路径为 reg-to-reg：`din_reg/Q → 加法树 → sum_o/D`，树深仅 ⌈log₂N⌉（N=64 时 6 级）。综合实测（SS 角，真实时钟 1.0ns）：

| 配置      | 时钟周期 (ns) | 关键路径 (ns) | Slack (ns) | 判定        |
| --------- | ------------- | ------------- | ---------- | ----------- |
| 8 × 16b  | 1.0           | 0.79          | +0.09      | MET         |
| 64 × 16b | 1.0           | 0.89          | +0.00      | MET（临界） |

> 说明：
>
> - 打拍收益：输入寄存器切掉 input delay 段与第一级加法器前的输入网络，N64 关键路径从纯组合口径 1.20ns（虚拟时钟 2.0ns 实测）降至 0.89ns，1.0ns 周期可收敛；但 N64 slack +0.00 无余量，建议放宽 `clk_period`（`scripts/synth.sh` 环境变量可调）；
> - 组合延迟不可由树深线性外推——Ultra 优化是约束驱动的求解过程，结果取决于约束余量；
> - 实测与 `O(log₂N)` 量级一致：lane 数 8 倍，关键路径仅 1.13 倍。

核心纯组合流程（`top_module=core`）约束余量收紧时，可改用 `set_max_delay` 直约束组合路径：

```tcl
set_max_delay $PERIOD -from [get_ports data_i] -to [get_ports sum_o]
```

### 7.3 功耗（Power）

打拍后功耗包含组合树、两级寄存器的翻转与时钟树；泄漏功耗占比均 < 0.5%。动态功耗 ∝ 输入翻转率 × 内部节点电容。降功耗建议：上游数据无效时保持 `data_i` 稳定。

| 配置      | 动态功耗   | 泄漏功耗  | 总面积 (μm²) |
| --------- | ---------- | --------- | -------------- |
| 8 × 16b  | 678.85 μW | 1.36 μW  | 239.57         |
| 64 × 16b | 4.53 mW    | 10.76 μW | 1904.67        |

> 打拍代价：动态功耗约为纯组合核心（N8 205.62 μW / N64 980.79 μW，虚拟时钟 2.0ns 实测）的 3.3（N8）~4.6（N64）倍，来自寄存器翻转与时钟树；动态功耗随 lane 数近似线性增长。

### 7.4 综合 / Lint 注意事项

| 项       | 说明                                                                                                                                                      |
| -------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 可综合性 | 全部 RTL 可综合子集；`initial $display/$finish` 仅仿真期参数检查，DC 忽略                                                                               |
| Lint     | 参数检查`initial` 可能触发 lint 提示，属预期设计                                                                                                        |
| 多驱动   | `node[layer][pair]` 由 generate 循环保证单驱动，无多驱动冲突                                                                                            |
| 库选择   | TSMC 12nm`.db` 缺失时 tcl 自动回退 gtech（教学库），此时 `compile_ultra` 不可用（OPT-1317），须降级 `compile`；有真实库时自动启用 `compile_ultra` |
| 综合顶层 | 默认`top_module=wrapper`（打拍后 PPA，见 §7.1~7.3）；`top_module=core` 保留纯组合虚拟时钟流程                                                        |
