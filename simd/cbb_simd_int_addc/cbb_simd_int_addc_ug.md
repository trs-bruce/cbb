# CBB_SIMD_INT_ADDC_UG

---

## 目录

- [1. 功能及应用场景](#1-功能及应用场景)
- [2. 规格](#2-规格)
- [3. 方案分析](#3-方案分析)
- [4. 配置参数](#4-配置参数)
- [5. 接口](#5-接口)
- [6. 时序图](#6-时序图)
- [7. PPA](#7-ppa)

---

## 1. 功能及应用场景

### 1.1 核心功能

`CBB_SIMD_INT_ADDC` 是参数化纯组合 SIMD 带进位整数加法器。模块根据实例参数 `LANE_NUM` 将输入向量 `a` 和 `b` 划分为固定数量的等宽 lane，并在各 lane 内执行相互独立的并行加法。

每个 lane 具有独立的输入进位和输出进位，运算结果通过向量 `z` 和 `cout` 输出。

### 1.2 关键特性

- 支持通过实例参数配置 SIMD lane 数量，实例运行期间 lane 划分保持不变。
- 输入向量划分为多个等宽 lane，各 lane 独立执行加法。
- 每个 lane 具有独立的输入进位和输出进位，lane 之间不自动传递进位。
- `cin` 和 `cout` 与各 lane 一一对应，所有进位位均具有有效接口含义。
- 采用参数化纯组合接口，不包含时钟、复位或握手控制。

### 1.3 应用场景与适用边界

| 场景 | 适用性 | 说明 |
|---|:---:|---|
| 需要独立输入、输出进位的并行整数加法 | 适用 | 每个 lane 可以独立接收输入进位并产生输出进位。 |
| 需要固定并行粒度的整数加法 | 适用 | 可将输入向量划分为多个等宽 lane，并行完成独立加法。 |
| 需要 lane 之间自动级联进位 | 不适用 | 输出进位不会在模块内部自动传递到相邻 lane。 |
| 需要饱和处理或有符号溢出判断 | 不适用 | 模块只提供等宽结果和无符号输出进位。 |
| 需要寄存、流水线或握手接口 | 不适用 | 模块为纯组合逻辑，相关控制需由上层实现。 |

---

## 2. 规格

**规格汇总：**

| 规格 ID | 类型 | 规格项 | 描述 |
|---|---|---|---|
| `DS.SIMD_INT_ADDC.INTF.001` | INTF | 组合接口 | 模块不含时钟、复位或握手端口，`z` 和 `cout` 是当前输入对应的组合结果。 |
| `DS.SIMD_INT_ADDC.INTF.002` | INTF | 逐 lane 进位接口 | `cin[i]` 和 `cout[i]` 分别对应第 `i` 个 lane 的输入进位和输出进位。 |
| `DS.SIMD_INT_ADDC.FUNC.001` | FUNC | 固定 SIMD 分段 | `LANE_NUM` 将输入向量划分为固定数量的等宽 lane。 |
| `DS.SIMD_INT_ADDC.FUNC.002` | FUNC | 逐 lane 带进位加法 | 每个 lane 使用对应的输入进位，独立计算等宽结果和输出进位。 |

### 2.1 固定 SIMD 分段 — DS.SIMD_INT_ADDC.FUNC.001

当 `LANE_NUM=N` 时，输入向量划分为 `N` 个等宽 lane：

```text
lane_count = N
lane_width = DATA_WIDTH / N
```

第 `j` 个 lane 占据位段：

```text
[(j+1) × lane_width - 1 : j × lane_width]
```

其中 `0 <= j < N`，lane 0 位于向量最低位。lane 数量和位宽由实例参数确定，在模块运行期间保持不变。

当 `DATA_WIDTH=32` 时，典型配置如下：

| `LANE_NUM` | lane 数量 | lane 位宽 | SIMD 分段 |
|---:|---:|---:|---|
| 1 | 1 | 32 | 1×32 位 |
| 2 | 2 | 16 | 2×16 位 |
| 4 | 4 | 8 | 4×8 位 |

### 2.2 逐 lane 进位接口 — DS.SIMD_INT_ADDC.INTF.002

`cin` 和 `cout` 的位宽均为 `LANE_NUM`。第 `i` 个 lane 使用 `cin[i]` 作为输入进位，并通过 `cout[i]` 输出进位：

```text
cin_lane = cin[i]
cout[i]  = cout_lane
```

各 lane 的进位接口彼此独立，不会在模块内部自动级联。

### 2.3 逐 lane 带进位加法 — DS.SIMD_INT_ADDC.FUNC.002

对于第 `i` 个 lane，使用对应的输入进位执行加法：

```text
{cout[i], z_lane} = a_lane + b_lane + cin[i]
```

`z_lane` 为加法结果的低 `lane_width` 位，`cout[i]` 为最高位产生的无符号输出进位。各 lane 的结果按原位段组合为输出向量 `z`。

各 lane 独立运算，一个 lane 的输出进位不会在模块内部作为相邻 lane 的输入进位。

当 `a`、`b` 和 `z` 按二进制补码有符号数解释时，`z_lane` 仍为相同的等宽位结果；`cout[i]` 仍表示无符号输出进位，不能作为有符号溢出标志。

### 2.4 组合接口 — DS.SIMD_INT_ADDC.INTF.001

`a`、`b` 和 `cin` 为组合输入，`z` 和 `cout` 为当前输入对应的组合结果。

模块没有时钟、采样沿或握手语义。任一输入发生变化时，输出随组合逻辑更新；下游逻辑应在组合路径稳定后采样 `z` 和 `cout`，具体时序要求以实际实现的时序分析为准。

---

## 3. 方案分析

### 3.1 原理分析与方案选择

本模块将输入向量划分为固定数量的等宽 lane，并为每个 lane 提供独立的输入进位和输出进位。主要方案比较如下：

| 设计项 | 可选方案 | 主要取舍 | 本设计选择 |
|---|---|---|---|
| SIMD 带进位加法 | 使用共享扩展加法器并处理 lane 边界 / 为每个 lane 设置独立加法器 | 共享加法器需要额外处理进位隔离和映射；独立加法器可以直接表达各 lane 的数据与进位关系。 | 为每个 lane 例化独立带进位加法单元。 |
| 进位接口组织 | 对进位进行编码或索引映射 / 使进位向量与 lane 一一对应 | 编码接口需要额外映射逻辑；一一对应的接口关系直接。 | `cin[i]` 和 `cout[i]` 分别连接第 `i` 个 lane。 |

输入向量 `a` 和 `b` 按 lane 位段切分后，与对应的 `cin` 一起送入各自的带进位加法单元。各 lane 的等宽结果按原位段组合为 `z`，输出进位组合为 `cout`。

### 3.2 总体架构

![CBB_SIMD_INT_ADDC 总体架构](figures/cbb_simd_int_addc_architecture.svg)

`a`、`b` 与 `cin` 进入由 `LANE_NUM` 确定的独立带进位 lane 加法单元，其中 `cin[i]` 对应第 `i` 个 lane。各 lane 的等宽结果组合为 `z`，输出进位组合为 `cout`；lane 间无进位级联，整个路径均为组合逻辑。

---

## 4. 配置参数

| 参数 | 配置范围 | 默认值 | 描述 |
|---|---|---:|---|
| `DATA_WIDTH` | 整数，`>=2`，且能被 `LANE_NUM` 整除 | 32 | SIMD 向量总位宽，也是 `a`、`b` 和 `z` 的位宽。 |
| `LANE_NUM` | 整数，`>=1`，且 `DATA_WIDTH/LANE_NUM>=2` | 4 | SIMD lane 数量；每个 lane 的位宽为 `DATA_WIDTH/LANE_NUM`。 |

---

## 5. 接口

| 信号名 | 位宽 | I/O | 时钟域 | 描述 |
|---|---:|:---:|---|---|
| `a` | `DATA_WIDTH` | I | — | 输入加数 A，划分为 `LANE_NUM` 个等宽 lane。 |
| `b` | `DATA_WIDTH` | I | — | 输入加数 B，lane 划分方式与 `a` 相同。 |
| `cin` | `LANE_NUM` | I | — | 各 lane 的输入进位，`cin[i]` 对应第 `i` 个 lane。 |
| `z` | `DATA_WIDTH` | O | — | 组合输出；逐 lane 等宽加法结果。 |
| `cout` | `LANE_NUM` | O | — | 组合输出；各 lane 的输出进位，`cout[i]` 对应第 `i` 个 lane。 |

---

## 6. 时序图

### 6.1 4×8 位逐 lane 带进位加法（`LANE_NUM=4`）

![4×8 位逐 lane 带进位加法](figures/cbb_simd_int_addc-lane-carry-addition.svg)

结论：每个 `cin` 位参与对应 8 位 lane 的加法，`z` 和 `cout` 在输入变化后的 `tPD` 内稳定。

### 6.2 lane 间进位隔离（`LANE_NUM=4`）

![lane 间进位隔离](figures/cbb_simd_int_addc-carry-isolation.svg)

结论：各 lane 的进位仅由本 lane 加法产生，不向相邻 lane 传播。

---

## 7. PPA

以下两组 PPA 均以 `CBB_SIMD_INT_ADDC_REG` 为综合顶层，目标频率为 2 GHz（0.5 ns 时钟周期）。

### 7.1 配置 A：4×8 位

**参数设置：**

| 参数 | 设置值 | 说明 |
|---|---:|---|
| `DATA_WIDTH` | 32 | SIMD 向量总位宽。 |
| `LANE_NUM` | 4 | 配置为 4×8 位 SIMD 加法。 |

**PPA 数据：**

| 项目 | 数值 |
|---|---|
| 频率 | 2 GHz 目标通过（WNS +0.0170 ns，TNS 0.0000 ns） |
| 面积 | 131.051517 µm² |
| 功耗 | 815.7683 µW 动态；774.7242 nW 漏电 |

### 7.2 配置 B：1×32 位

**参数设置：**

| 参数 | 设置值 | 说明 |
|---|---:|---|
| `DATA_WIDTH` | 32 | SIMD 向量总位宽。 |
| `LANE_NUM` | 1 | 配置为 1×32 位加法。 |

**PPA 数据：**

| 项目 | 数值 |
|---|---|
| 频率 | 2 GHz 目标通过（WNS +0.0493 ns，TNS 0.0000 ns） |
| 面积 | 148.055037 µm² |
| 功耗 | 796.3314 µW 动态；999.5592 nW 漏电 |

### 7.3 时序说明

综合顶层为 `CBB_SIMD_INT_ADDC_REG`。目标库为 TSMC12 `tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c.db`（0.9 V、125 °C worst corner）。统一约束为 0.5 ns 物理时钟周期、0.10 ns clock uncertainty、0 ns input/output delay、0.01 pF output load、max fanout 16。
