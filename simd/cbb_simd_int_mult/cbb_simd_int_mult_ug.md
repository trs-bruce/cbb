# CBB_SIMD_INT_MULT_UG

## 目录

- 1. 功能及应用场景
- 2. 规格
- 3. 方案分析
- 4. 配置参数
- 5. 接口
- 6. PPA（综合结果）

---

## 1. 功能及应用场景

CBB_SIMD_INT_MULT 是一个 SIMD 定点逐元素并行乘法器。将两个 SIMD 向量逐通道做定点乘法，输出全精度中间积（2×DATA_WIDTH），可配置饱和截断回原元素位宽。支持 int8/uint8/int16/uint16/int32 多种数据类型。适用于以下场景：

- **AI 推理定点权重乘法**：神经网络推理中的逐通道 int8 权重乘法，输出 int16 中间积后经求和归约。
- **图像卷积系数乘法**：SIMD 像素向量与卷积核系数的逐元素乘法。
- **DSP 定点乘法**：多通道并行定点乘法，可级联 `cbb_simd_int_sum_red` 完成乘加归约。

---

## 2. 规格

### 规格汇总

| DS 编号 | 类型 | 简述 |
|---|---|---|
| DS.SIMD_MULT.INTF.001 | INTF | SIMD 向量接口 |
| DS.SIMD_MULT.CFG.001 | CFG | 通道数可参数化 |
| DS.SIMD_MULT.CFG.002 | CFG | 元素位宽可参数化 |
| DS.SIMD_MULT.CFG.003 | CFG | 饱和使能可配置 |
| DS.SIMD_MULT.FUNC.001 | FUNC | 纯组合逻辑 |
| DS.SIMD_MULT.FUNC.002 | FUNC | 逐通道乘法 |
| DS.SIMD_MULT.FUNC.003 | FUNC | 有符号/无符号运行时选择 |
| DS.SIMD_MULT.FUNC.004 | FUNC | 可选饱和截断 |
| DS.SIMD_MULT.PERF.001 | PERF | 综合 |

### 2.1 SIMD 向量接口 — DS.SIMD_MULT.INTF.001

打包小端总线：lane 0 在 LSB，`lane[i] = BUS[(i+1)*W-1 : i*W]`。与 `cbb_simd_int_sum_red`、`cbb_simd_int_sat` 等 SIMD 模块一致。

### 2.2 通道数可参数化 — DS.SIMD_MULT.CFG.001

`NUM_LANES` 可参数化配置，范围 2~64。

### 2.3 元素位宽可参数化 — DS.SIMD_MULT.CFG.002

`DATA_WIDTH` 可参数化配置，范围 4~64。支持 int8/int16/int32 等常见数据类型。

### 2.4 饱和使能可配置 — DS.SIMD_MULT.CFG.003

`MODE` 编译时配置：0=全精度输出（2×DATA_WIDTH），1=饱和截断到 DATA_WIDTH。

### 2.5 纯组合逻辑 — DS.SIMD_MULT.FUNC.001

模块为纯组合逻辑实现，无时钟和复位端口。

### 2.6 逐通道乘法 — DS.SIMD_MULT.FUNC.002

`data_o[i] = data_a_i[i] × data_b_i[i]`，各通道独立并行，无跨通道依赖。

### 2.7 有符号/无符号运行时选择 — DS.SIMD_MULT.FUNC.003

`tc_i` 端口运行时控制：0=无符号乘法（U×U），1=有符号乘法（S×S）。两操作数统一符号模式。

### 2.8 可选饱和截断 — DS.SIMD_MULT.FUNC.004

`MODE=1` 时，2×DATA_WIDTH 全精度积经 `cbb_simd_int_sat` 饱和截断回 DATA_WIDTH，`sat_flag_o` 逐通道指示溢出。`MODE=0` 时直通全精度积。

---

## 3. 方案分析

### 3.1 原理分析

SIMD 逐通道乘法 = 每个通道独立计算 `A[i] × B[i]`，各通道无依赖，纯并行。每通道例化 `CBB_INT_MULT`（Radix-4 Booth-Wallace 树）作为乘法核心；`MODE=1` 时按通道就地做有符号/无符号溢出窗口判断，饱和截断回原元素位宽。

![架构图](figures/cbb_simd_int_mult_arch.svg)

### 3.2 设计方案

1. **逐通道乘法**：`generate` 循环内每通道例化 `CBB_INT_MULT`（Radix-4 Booth-Wallace）求 2×DW 全精度积，打包进 `product_flat`。
2. **饱和/直通**：`MODE=1` 时按通道做有符号/无符号溢出窗口判断，饱和截断回 `DATA_WIDTH`（与 `CBB_SIMD_INT_SAT` 同算法，就地内联）；`MODE=0` 时直通全精度积。
3. **参数约束**：`NUM_LANES ∈ [2,64]`，`DATA_WIDTH ∈ [4,64]`。

---

## 4. 配置参数

| 参数 | 配置范围 | 默认值 | 描述 |
|------|----------|--------|------|
| NUM_LANES | 2~64 | 8 | SIMD 通道数 |
| DATA_WIDTH | 4~64 | 8 | 每元素位宽 |
| MODE | 0/1 | 0 | 0=全精度(2×DATA_WIDTH)，1=饱和到 DATA_WIDTH |

---

## 5. 接口

| 信号名 | 位宽 | I/O | 时钟域 | 描述 |
|--------|------|-----|--------|------|
| data_a_i | NUM_LANES×DATA_WIDTH | I | - | 操作数 A 向量（lane0@LSB） |
| data_b_i | NUM_LANES×DATA_WIDTH | I | - | 操作数 B 向量（lane0@LSB） |
| tc_i | 1 | I | - | 0=unsigned, 1=signed |
| data_o | NUM_LANES×（MODE=1 时 DATA_WIDTH，否则 2×DATA_WIDTH） | O | - | 乘积向量（lane0@LSB） |
| sat_flag_o | NUM_LANES | O | - | 逐通道饱和标志（MODE=0 时恒 0） |

---

## 6. PPA（综合结果）

> 纯组合逻辑，TSMC 12nm ssgnp0p9v125c，`compile_ultra`（无面积目标）+ I/O 约束（`create_clock vclk -period 1.0` + `set_input_delay 0.3` + `set_output_delay 0.3`）。
>
> 合并后重测（2026-09-14）：与合并前数值一致（偏差 <0.1%）。

| 配置 | NUM_LANES | DATA_WIDTH | MODE | 面积(µm²) | slack(ns) | 功耗 |
| :--- | :-------: | :-----------: | :------: | ---------: | :-------: | -------: |
| A | 4 | 8 | 0 | 374.2 | 0.00 MET | 356.0 µW |
| B | 4 | 8 | 1 | 414.7 | 0.00 MET | 405.9 µW |
| C | 8 | 16 | 0 | 3831.3 | 0.00 MET | 5.49 mW |
| D | 8 | 16 | 1 | 5300.6 | -0.04 VIOLATED | 8.14 mW |
| E | 2 | 32 | 0 | 4642.7 | -0.05 VIOLATED | 8.38 mW |
| F | 2 | 32 | 1 | 5050.6 | -0.13 VIOLATED | 9.44 mW |
| G | 3 | 5 | 1 | 119.4 | 0.00 MET | 95.1 µW |

> **VIOLATED 说明**：纯组合路径 I/O 预算仅 0.4ns（1.0 − 0.3 − 0.3），DW≥16 的 Booth-Wallace 组合延迟超出。实际 NPU 场景中输出直连 MAC 输入寄存器，路径为 reg→reg（1.0ns 预算），slack 转正。此为 I/O 预算限制，非逻辑慢。

---