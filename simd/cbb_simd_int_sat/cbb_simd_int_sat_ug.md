# CBB_SIMD_INT_SAT_UG

---

## 目录

- [1. 功能与应用场景](#1-功能与应用场景)
- [2. 规格说明](#2-规格说明)
- [3. 设计分析](#3-设计分析)
- [4. 配置参数](#4-配置参数)
- [5. 接口](#5-接口)
- [6. 时序图](#6-时序图)
- [7. PPA](#7-ppa)

---

## 1. 功能与应用场景

`CBB_SIMD_INT_SAT` 是一个参数化 SIMD 定点饱和模块，用于将多个并行输入元素分别限制到 `OUTPUT_WIDTH` 所能表示的数值范围内。模块支持无符号模式与有符号二补码模式，并为每个 lane 独立输出饱和标志。

顶层模块将打包输入 `data_i` 按 lane 拆分，每个 lane 例化一个 `CBB_INT_SAT` 单通道饱和单元，随后重新打包得到 `data_o` 和 `sat_flag_o`。各 lane 之间不存在数据依赖，可以并行工作。

典型应用场景包括：

- SIMD / DSP 数据通路中的位宽缩减；
- 定点运算后的结果限幅；
- 神经网络、图像处理、音视频处理中的逐元素饱和；
- 上一级产生较宽结果、下一级仅接受较窄数据格式的接口转换。

本模块为纯组合逻辑，无时钟、无复位、无内部状态。

---

## 2. 规格说明

### 2.0 规格汇总表

| DS 编号 | 类型 | 简述 |
|---------|:---:|------|
| DS.CBB_SIMD_INT_SAT.INTF.001 | INTF | `data_i` / `data_o` 为按 lane 打包的数据总线，lane 0 位于最低位 |
| DS.CBB_SIMD_INT_SAT.INTF.002 | INTF | `tc_i` 为全 lane 共享模式选择，0 为无符号，1 为有符号二补码 |
| DS.CBB_SIMD_INT_SAT.INTF.003 | INTF | `sat_flag_o` 每 bit 对应一个 lane，1 表示该 lane 输出发生饱和 |
| DS.CBB_SIMD_INT_SAT.CFG.001 | CFG | `NUM_INPUTS >= 1`，默认 8 |
| DS.CBB_SIMD_INT_SAT.CFG.002 | CFG | `INPUT_WIDTH >= 1`，默认 32 |
| DS.CBB_SIMD_INT_SAT.CFG.003 | CFG | `1 <= OUTPUT_WIDTH <= INPUT_WIDTH`，默认 16 |
| DS.CBB_SIMD_INT_SAT.FUNC.001 | FUNC | 无符号可表示输入直接保留低 `OUTPUT_WIDTH` 位，不置饱和标志 |
| DS.CBB_SIMD_INT_SAT.FUNC.002 | FUNC | 无符号溢出时输出钳位到最大值 `{OUTPUT_WIDTH{1'b1}}` |
| DS.CBB_SIMD_INT_SAT.FUNC.003 | FUNC | 有符号可表示输入按二补码截取后保持数值不变，不置饱和标志 |
| DS.CBB_SIMD_INT_SAT.FUNC.004 | FUNC | 有符号正溢出时输出钳位到最大正数 `0, all-1` |
| DS.CBB_SIMD_INT_SAT.FUNC.005 | FUNC | 有符号负溢出时输出钳位到最小负数 `1, all-0` |
| DS.CBB_SIMD_INT_SAT.FUNC.006 | FUNC | `OUTPUT_WIDTH == INPUT_WIDTH` 时进入直通模式，`data_o=data_i`，`sat_flag_o=0` |
| DS.CBB_SIMD_INT_SAT.FUNC.007 | FUNC | 所有 lane 独立执行同一饱和规则并重新打包输出 |
| DS.CBB_SIMD_INT_SAT.PERF.001 | PERF | 纯组合实现，无内部寄存器；响应延时由组合逻辑传播延时决定 |

### 2.1 数据接口 — DS.CBB_SIMD_INT_SAT.INTF.001

输入总线宽度为 `NUM_INPUTS * INPUT_WIDTH`，输出总线宽度为 `NUM_INPUTS * OUTPUT_WIDTH`。lane 0 位于最低位：

```text
lane n input  = data_i[(n+1)*INPUT_WIDTH-1 : n*INPUT_WIDTH]
lane n output = data_o[(n+1)*OUTPUT_WIDTH-1 : n*OUTPUT_WIDTH]
```

### 2.2 模式选择 — DS.CBB_SIMD_INT_SAT.INTF.002

`tc_i` 为所有 lane 共用的解释方式：

- `tc_i = 0`：输入按无符号数处理；
- `tc_i = 1`：输入按有符号二补码处理。

### 2.3 饱和标志 — DS.CBB_SIMD_INT_SAT.INTF.003

`sat_flag_o[n]` 对应 lane n。当该 lane 的输入无法由 `OUTPUT_WIDTH` 表示并发生钳位时输出 1，否则输出 0。

### 2.4 Lane 数量配置 — DS.CBB_SIMD_INT_SAT.CFG.001

`NUM_INPUTS` 决定 SIMD lane 数量，必须大于等于 1。顶层通过 generate-for 产生 `NUM_INPUTS` 个 `CBB_INT_SAT` 实例。

### 2.5 输入位宽配置 — DS.CBB_SIMD_INT_SAT.CFG.002

`INPUT_WIDTH` 为每个 lane 的输入位宽，必须大于等于 1。

### 2.6 输出位宽配置 — DS.CBB_SIMD_INT_SAT.CFG.003

`OUTPUT_WIDTH` 为每个 lane 的输出位宽，必须大于等于 1，且不能大于 `INPUT_WIDTH`。

### 2.7 无符号不饱和 — DS.CBB_SIMD_INT_SAT.FUNC.001

当 `tc_i=0`（无符号模式）且输入高于 `OUTPUT_WIDTH` 的所有被舍弃高位均为 0 时，输入可以由输出位宽完整表示：

```text
data_o     = data_i[OUTPUT_WIDTH-1:0]
sat_flag_o = 0
```

### 2.8 无符号饱和 — DS.CBB_SIMD_INT_SAT.FUNC.002

当 `tc_i=0`（无符号模式）且任一被舍弃高位为 1 时发生无符号溢出：

```text
data_o     = {OUTPUT_WIDTH{1'b1}}
sat_flag_o = 1
```

例如 32 bit 缩窄到 16 bit 时，无符号最大可表示值为 `0x0000_FFFF`；`0x0001_0000` 将饱和为 `0xFFFF`。

### 2.9 有符号不饱和 — DS.CBB_SIMD_INT_SAT.FUNC.003

当 `tc_i=1`（有符号模式），判断 `data_i[INPUT_WIDTH-1:OUTPUT_WIDTH-1]` 是否为完整符号扩展：

- 全 0：正数或零可表示；
- 全 1：负数可表示；
- 既非全 0 也非全 1：发生有符号溢出。

可表示时直接输出低 `OUTPUT_WIDTH` 位，`sat_flag_o=0`。

### 2.10 有符号正溢出 — DS.CBB_SIMD_INT_SAT.FUNC.004

当 `tc_i=1`（有符号模式），输入大于输出格式最大正数时：

```text
data_o = {1'b0, {(OUTPUT_WIDTH-1){1'b1}}}
sat_flag_o = 1
```

例如 32 bit 缩窄到 16 bit 时，`0x0000_8000` 超过 `+32767`，输出钳位为 `0x7FFF`。

### 2.11 有符号负溢出 — DS.CBB_SIMD_INT_SAT.FUNC.005

当 `tc_i=1`（有符号模式），输入小于输出格式最小负数时：

```text
data_o = {1'b1, {(OUTPUT_WIDTH-1){1'b0}}}
sat_flag_o = 1
```

例如 32 bit 缩窄到 16 bit 时，`0xFFFF_7FFF` 小于 `-32768`，输出钳位为 `0x8000`。

### 2.12 等宽直通 — DS.CBB_SIMD_INT_SAT.FUNC.006

当 `OUTPUT_WIDTH == INPUT_WIDTH` 时不存在位宽损失，模块进入 passthrough 分支：

```text
data_o     = data_i
sat_flag_o = 0
```

此时 `tc_i` 不改变数据结果。

### 2.13 Lane 独立性 — DS.CBB_SIMD_INT_SAT.FUNC.007

每个 lane 使用独立 `CBB_INT_SAT` 实例，lane 之间不共享数据状态。某一 lane 是否饱和不会影响其他 lane 的结果。

### 2.14 组合实现 — DS.CBB_SIMD_INT_SAT.PERF.001

模块无内部寄存器和状态机，输入变化经组合逻辑传播后直接反映到输出。系统级时序预算应考虑本模块的 input-to-output 组合路径延时。

---

## 3. 设计分析

### 3.1 总体结构

设计采用“单 lane 饱和单元 + SIMD wrapper”的层次化实现：

```text
packed data_i
     |
     +--> lane 0 --> CBB_INT_SAT --> lane 0 data_o / sat_flag_o[0]
     +--> lane 1 --> CBB_INT_SAT --> lane 1 data_o / sat_flag_o[1]
     |        ...
     +--> lane N --> CBB_INT_SAT --> lane N data_o / sat_flag_o[N]
                                      |
                                      +--> repack to data_o
```

这种实现使单 lane 逻辑集中在 `CBB_INT_SAT`，顶层只负责拆包、例化和重新打包，结构清晰且便于参数扩展。

### 3.2 无符号饱和原理

当 `OUTPUT_WIDTH < INPUT_WIDTH` 时，检查：

```text
high_unsigned = data_i[INPUT_WIDTH-1:OUTPUT_WIDTH]
ovf_unsigned  = OR(high_unsigned)
```

只要任一被舍弃高位为 1，说明输入大于输出格式最大无符号数，输出钳位到全 1。

### 3.3 有符号饱和原理

有符号二补码在缩窄时要求被舍弃的高位必须与保留结果的符号位一致，因此检查：

```text
high_signed = data_i[INPUT_WIDTH-1:OUTPUT_WIDTH-1]
```

`high_signed` 全 0 或全 1 时均可表示；其他组合均表示截断后会改变数值，因而需要饱和。正溢出钳位到最大正数，负溢出钳位到最小负数。

### 3.4 等宽特殊分支

当输入输出位宽相等时，不产生任何被舍弃位，因此绕过饱和判断直接连接输入输出，并将饱和标志固定为 0。

### 3.5 结构特点

- 全组合，无时钟和复位；
- lane 之间完全并行；
- `NUM_INPUTS` 主要决定实例数量，因此组合面积随 lane 数近似线性扩展；
- `INPUT_WIDTH`、`OUTPUT_WIDTH` 决定每 lane 比较、归约与选择逻辑规模。

---

## 4. 配置参数

| 参数 | 范围 | 默认值 | 说明 |
|------|------|--------|------|
| `NUM_INPUTS` | `>= 1` | 8 | SIMD lane 数量 |
| `INPUT_WIDTH` | `>= 1` | 32 | 每 lane 输入位宽 |
| `OUTPUT_WIDTH` | `1 ... INPUT_WIDTH` | 16 | 每 lane 输出位宽 |

---

## 5. 接口

| 信号名 | 位宽 | 方向 | 时钟域 | 说明 |
|--------|------|------|--------|------|
| `data_i` | `NUM_INPUTS*INPUT_WIDTH` | I | - | 打包输入数据，lane 0 位于最低位 |
| `tc_i` | 1 | I | - | 0：无符号；1：有符号二补码 |
| `data_o` | `NUM_INPUTS*OUTPUT_WIDTH` | O | - | 打包饱和输出，lane 0 位于最低位 |
| `sat_flag_o` | `NUM_INPUTS` | O | - | 每 lane 饱和标志，1 表示发生钳位 |

模块没有 `clk` 和 `rst_n` 接口。

---

## 6. 时序图

由于模块为纯组合逻辑，不存在基于时钟沿的周期级时序。接口关系如下：

```text
时间  ------------------------------------------------------------------>

data_i      ======== A ======================= B =======================
tc_i        -------- 0 ----------------------- 1 -----------------------
                     | t_pd |                  | t_pd |
data_o      ===== old ======= f_unsigned(A) =========== f_signed(B) ====
sat_flag_o  ===== old ======= flag(A) ================= flag(B) ========
```

其中 `t_pd` 为本模块输入到输出的组合传播延时。

---

## 7. PPA

**综合条件：**

| 项目 | 值 |
|------|----|
| 标准单元库 | `tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c` |
| 工艺角 | SS / 0.9 V / 125 °C |
| Clock | 0.50 ns（2 GHz 约束），Clock Transition = 0.010 ns（2% T） |
| Clock uncertainty | Setup = 0.025 ns（5% T），Hold = 0.005 ns（1% T） |
| Input delay | 0.15 ns（30% T） |
| Output delay | 0.15 ns（30% T） |
| Input transition | 0.020 ns（4% T） |
| Output load | 0.002 pF（约 FO4）|

当前标准单元库仅提供 `ZeroWireload`，因此综合阶段未对内部物理互连 RC 进行有效估算。当前环境亦未提供 Topographical synthesis 所需的物理库及 RC technology data，因此以下时序结果均为 **pre-layout、ZeroWireload 条件下的逻辑综合结果**。

综合顶层采用 `CBB_SIMD_INT_SAT_WRAPPER`。Wrapper 在 `CBB_SIMD_INT_SAT` 输入、输出两侧加入寄存器，使核心组合逻辑形成标准的 `REG2REG` 时序路径。综合过程中采用 `ungroup -all -flatten` 完全打散内部层级，并依次执行 `compile_ultra`、`compile_ultra -incremental` 和 `optimize_netlist -area` 进行时序及面积优化。

### 7.1 L8_IW32_OW16 —— 典型配置

**参数设置：**

| 参数 | 值 | 说明 |
|------|---:|------|
| `NUM_INPUTS` | 8 | 8 个 SIMD lane |
| `INPUT_WIDTH` | 32 | 每 lane 32 bit 输入 |
| `OUTPUT_WIDTH` | 16 | 每 lane 16 bit 输出 |

**PPA 数据：**

| 项目 | 值 | 说明 |
|------|----|------|
| 约束频率 | 2 GHz | 0.50 ns clock |
| 总组合面积 | 56.1254 µm² | Noncombinational area = 380.2982 µm²，Total cell area = 436.4237 µm² |
| **单 lane 面积** | **约 7.0157 µm²** | **由总组合面积 / 8 得到的平均参考值；由于综合采用 full flatten，不能视为某一 lane 的精确面积** |
| **组合逻辑延时** | **约 0.2264 ns** | **关键 REG2REG data arrival = 0.2797 ns，扣除 launch FF clock-to-Q = 0.0533 ns** |
| Cell Internal Power | 2.7782 mW | 约占动态功耗 98% |
| Net Switching Power | 53.8455 µW | 约占动态功耗 2% |
| Total Dynamic Power | 2.8320 mW | Cell Internal Power 占主要部分 |
| Cell Leakage Power | 2.4113 µW | 相比动态功耗占比较小 |
| **Total Power** | **约 2.8344 mW** | **动态功耗 + leakage** |


### 7.2 L6_IW64_OW32 —— 宽数据通路配置

**参数设置：**

| 参数 | 值 | 说明 |
|------|---:|------|
| `NUM_INPUTS` | 6 | 6 个 SIMD lane |
| `INPUT_WIDTH` | 64 | 每 lane 64 bit 输入 |
| `OUTPUT_WIDTH` | 32 | 每 lane 32 bit 输出 |

**PPA 数据：**

| 项目 | 值 | 说明 |
|------|----|------|
| 约束频率 | 2 GHz | 0.50 ns clock |
| 总组合面积 | 80.5478 µm² | Noncombinational area = 564.1574 µm²，Total cell area = 644.7053 µm² |
| **单 lane 面积** | **约 13.4246 µm²** | **由总组合面积 / 6 得到的平均参考值；full flatten 后不能直接获得某一 lane 的精确面积** |
| **组合逻辑延时** | **约 0.3216 ns** | **关键 REG2REG data arrival = 0.3755 ns，扣除 launch FF clock-to-Q = 0.0539 ns** |
| Cell Internal Power | 4.1386 mW | 约占动态功耗 98% |
| Net Switching Power | 82.3731 µW | 约占动态功耗 2% |
| Total Dynamic Power | 4.2210 mW | Cell Internal Power 占主要部分 |
| Cell Leakage Power | 3.5624 µW | 相比动态功耗占比较小 |
| **Total Power** | **约 4.2246 mW** | **动态功耗 + leakage** |

### 7.3 L8_IW16_OW16 —— 等宽直通配置

**参数设置：**

| 参数 | 值 | 说明 |
|------|---:|------|
| `NUM_INPUTS` | 8 | 8 个 SIMD lane |
| `INPUT_WIDTH` | 16 | 每 lane 16 bit 输入 |
| `OUTPUT_WIDTH` | 16 | 每 lane 16 bit 输出，与输入等宽 |

**PPA 数据：**

| 项目 | 值 | 说明 |
|------|----|------|
| 约束频率 | 2 GHz | 0.50 ns clock |
| 总组合面积 | 0.9216 µm² | 核心数据通路被优化为直连，仅剩极少量辅助组合单元 |
| 单 lane 面积 | 约 0.1152 µm² | **由总组合面积 / 8 得到的平均参考值；full flatten 后不能直接获得某一 lane 的精确面积** |
| **输入到输出路径延时** | **0.0492 ns** | **关键 REG2REG data arrival time；路径中没有组合逻辑单元，0.0492 ns 全部来自 launch FF clock-to-Q** |
| Cell Internal Power | 1.7150 mW | 约占动态功耗 99% |
| Net Switching Power | 23.0548 µW | 约占动态功耗 1% |
| Total Dynamic Power | 1.7381 mW | 主要来自 Wrapper 输入、输出寄存器及其时钟活动 |
| Cell Leakage Power | 1.3346 µW | 时序单元产生的 leakage 为主要来源 |
| **Total Power** | **约 1.7394 mW** | **动态功耗 + leakage** |

### 7.4 时序说明
`CBB_SIMD_INT_SAT` 核心模块本身采用纯组合逻辑实现，无时钟、复位及内部寄存器。输入 `data_i` 或模式信号发生变化后，组合逻辑直接传播到输出。

为了获得统一、可比较的综合 PPA 和时序数据，综合时采用 `CBB_SIMD_INT_SAT_WRAPPER` 作为顶层，在核心逻辑前后各加入一级寄存器。

```text
Input Register
       ↓
CBB_SIMD_INT_SAT
       ↓
Output Register
```

因此当前主要时序分析路径为：

```text
Launch FF clock-to-Q
        ↓
CBB_SIMD_INT_SAT combinational logic
        ↓
Capture FF setup
```

各 lane 并行工作，`CBB_SIMD_INT_SAT` 仅进行位段连接与子模块实例化，不增加跨 lane 的串行运算层次。增加 `NUM_INPUTS` 不会直接增加单 lane 的功能逻辑深度，但可能通过共享控制信号 `tc_i` 的扇出、布局及布线影响实际延时。

当 `INPUT_WIDTH > OUTPUT_WIDTH` 时，每个 lane 的主要逻辑路径如下：

| 路径 | RTL 逻辑层次 |
|---|---|
| 无符号数据路径 | 高位归约或 → 原始低位数据与饱和值选择 → 有符号/无符号模式选择 |
| 有符号数据路径 | 高位归约与、归约或并行计算 → 溢出判断组合 → 原始低位数据与饱和值选择 → 有符号/无符号模式选择 |
| 无符号饱和标志路径 | 高位归约或 → 模式选择 |
| 有符号饱和标志路径 | 高位归约与、归约或并行计算 → 溢出判断组合 → 模式选择 |

无符号模式对 `data_i[INPUT_WIDTH-1:OUTPUT_WIDTH]` 进行归约或，判断被截去的高位是否存在 `1`。

有符号模式对 `data_i[INPUT_WIDTH-1:OUTPUT_WIDTH-1]` 进行归约判断，该范围包含保留部分的符号位。仅当这些位既非全 `0`、也非全 `1` 时，判定发生溢出。饱和值根据输入最高位选择正向最大值或负向最小值。

按上述功能层次划分，无符号数据路径包含约 **3 层逻辑**，有符号数据路径包含约 **4 层逻辑**。

当 `INPUT_WIDTH == OUTPUT_WIDTH` 时，模块直接透传输入，`sat_flag_o` 固定为 `0`，不经过饱和判断及选择逻辑。