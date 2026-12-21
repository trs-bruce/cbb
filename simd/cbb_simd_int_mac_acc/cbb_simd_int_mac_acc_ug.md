# CBB_SIMD_INT_MAC_ACC_UG

## 目录

- 1. 功能及应用场景
- 2. 规格
- 3. 方案分析
- 4. 配置参数
- 5. 接口
- 6. PPA（综合结果）

---

## 1. 功能及应用场景

CBB_SIMD_INT_MAC_ACC 是一个 SIMD 定点扩展版乘累加器。逐通道执行 `out[lane] = acc[lane] + a[lane] × b[lane]`，累加向量来自外部输入，可将多轮卷积结果逐轮累加合并。适配 INT8/INT16。适用于以下场景：

- **深度卷积多层特征图累加**：多层卷积结果逐层累加合并，acc 输入接上一轮 out。
- **分批矩阵乘法结果合并**：分批计算的矩阵乘法部分积合并。
- **残差连接**：卷积输出与 shortcut 分支逐元素相加。

---

## 2. 规格

### 规格汇总

| DS 编号 | 类型 | 简述 |
|---|---|---|
| DS.SIMD_MAC_ACC.INTF.001 | INTF | SIMD 向量接口 |
| DS.SIMD_MAC_ACC.CFG.001 | CFG | 通道数可参数化 |
| DS.SIMD_MAC_ACC.CFG.002 | CFG | 元素位宽 8/16 |
| DS.SIMD_MAC_ACC.CFG.003 | CFG | 累加位宽可参数化 |
| DS.SIMD_MAC_ACC.FUNC.001 | FUNC | 纯组合逻辑 |
| DS.SIMD_MAC_ACC.FUNC.002 | FUNC | 逐通道乘累加（外部累加向量） |
| DS.SIMD_MAC_ACC.FUNC.003 | FUNC | 有符号/无符号运行时选择 |
| DS.SIMD_MAC_ACC.PERF.001 | PERF | 综合 |

### 2.1 SIMD 向量接口 — DS.SIMD_MAC_ACC.INTF.001

打包小端总线：lane 0 在 LSB。与 `cbb_simd_int_mult` 等 SIMD 模块一致。

### 2.2 通道数可参数化 — DS.SIMD_MAC_ACC.CFG.001

`NUM_LANES` 可参数化配置，范围 2~64。

### 2.3 元素位宽 8/16 — DS.SIMD_MAC_ACC.CFG.002

`DATA_WIDTH` 仅支持 8（int8/uint8）和 16（int16/uint16）。

### 2.4 累加位宽可参数化 — DS.SIMD_MAC_ACC.CFG.003

`ACC_WIDTH` 可参数化配置，约束 ≥ 2×DATA_WIDTH（乘积全精度无截断）。默认 32。

### 2.5 纯组合逻辑 — DS.SIMD_MAC_ACC.FUNC.001

模块为纯组合逻辑，无时钟和复位端口。

### 2.6 逐通道乘累加 — DS.SIMD_MAC_ACC.FUNC.002

`out[lane] = acc[lane] + a[lane] × b[lane]`，各通道独立并行。

### 2.7 有符号/无符号运行时选择 — DS.SIMD_MAC_ACC.FUNC.003

`tc_i` 运行时控制：0=无符号，1=有符号。乘积按符号扩展至 ACC_WIDTH 后与 acc_i 相加。

---

## 3. 方案分析

### 3.1 原理分析

扩展版 MAC = 逐通道乘法 + 外部累加。与 `cbb_simd_int_mac`（内置累加寄存器）的差异：累加向量来自端口输入，无状态，可任意多轮合并。

![架构图](figures/cbb_simd_int_mac_acc_arch.svg)

### 3.2 设计方案

1. **逐通道乘法**：`generate` 循环内每通道例化 `CBB_INT_MULT`，按 `tc_i` 符号/零扩展至 `ACC_WIDTH`。
2. **外部累加**：扩展后的积与 `acc_i` 对应通道切片相加，结果打包回 `data_o`。
3. **参数约束**：`ACC_WIDTH ≥ 2×DATA_WIDTH`。

---

## 4. 配置参数

| 参数 | 配置范围 | 默认值 | 描述 |
|------|----------|--------|------|
| NUM_LANES | 2~64 | 8 | SIMD 通道数 |
| DATA_WIDTH | 8 / 16 | 8 | 每元素位宽 |
| ACC_WIDTH | ≥ 2×DATA_WIDTH | 32 | 累加位宽 |

---

## 5. 接口

| 信号名 | 位宽 | I/O | 时钟域 | 描述 |
|--------|------|-----|--------|------|
| data_a_i | NUM_LANES×DATA_WIDTH | I | - | 操作数 A 向量（lane0@LSB） |
| data_b_i | NUM_LANES×DATA_WIDTH | I | - | 操作数 B 向量（lane0@LSB） |
| acc_i | NUM_LANES×ACC_WIDTH | I | - | 外部累加向量（多轮合并输入） |
| tc_i | 1 | I | - | 0=unsigned, 1=signed |
| data_o | NUM_LANES×ACC_WIDTH | O | - | out = acc + a×b（lane0@LSB） |

---

## 6. PPA（综合结果）

> 纯组合逻辑，TSMC 12nm ssgnp0p9v125c，`compile_ultra`（无面积目标）+ I/O 约束（`create_clock vclk -period 1.0` + `set_input_delay 0.3` + `set_output_delay 0.3`）。
>
> 合并后重测（2026-09-14）：与合并前数值一致（偏差 <0.1%）。

| 配置 | NUM_LANES | DATA_WIDTH | ACC_WIDTH | 面积(µm²) | slack(ns) | 功耗 |
| :--- | :-------: | :--------: | :-------: | ---------: | :-------: | -------: |
| A | 4 | 8 | 16 | 440.7 | 0.00 MET | 469.7 µW |
| B | 4 | 8 | 32 | 834.9 | 0.00 MET | 901.2 µW |
| C | 8 | 16 | 32 | 5717.6 | -0.01 VIOLATED | 9.07 mW |
| D | 3 | 5 | 10 | 135.9 | 0.00 MET | 119.4 µW |
| E | 2 | 16 | 40 | 1737.0 | -0.06 VIOLATED | 2.63 mW |

> **VIOLATED 说明**：纯组合路径 I/O 预算仅 0.4ns，DW=16 大通道配置的乘加链延迟超出。NPU 场景 acc_i 来自前级寄存器（reg→reg 1.0ns 预算），slack 转正。此为 I/O 预算限制，非逻辑慢。

---