# CBB_REG_RC_UG

## 目录

- 1. 功能及应用场景
- 2. 规格
- 3. 方案分析
- 4. 配置参数
- 5. 接口
- 6. 时序图

---

## 1. 功能及应用场景

CBB_REG_RC 是一个参数化读清零寄存器（Read-Clear Register）。软件读操作后自动清零，硬件可置位。读返回当前值并同时清除所有位。适用于以下场景：

- **中断标志寄存器**：ISR 读取中断标志后自动清除。
- **事件标志清除**：软件确认事件后自动清标志。
- **FIFO 状态**：读空/满标志后自动恢复。

---
## 2. 规格

### 规格汇总

| DS 编号 | 类型 | 简述 |
|---|---|---|
| DS.REG_RC.INTF.001 | INTF | 寄存器读写接口 |
| DS.REG_RC.CFG.001 | CFG | 位宽可参数化 |
| DS.REG_RC.FUNC.004 | FUNC | 时序逻辑 |
| DS.REG_RC.FUNC.001 | FUNC | 异步复位 |
| DS.REG_RC.FUNC.002 | FUNC | 硬件置位 |
| DS.REG_RC.FUNC.003 | FUNC | 读清零 |
| DS.REG_RC.PERF.001 | PERF | 综合 |

### 2.1 寄存器读写接口 — DS.REG_RC.INTF.001

模块提供标准的寄存器读写接口，通过地址（addr_i）、写数据（wdata_i）、读数据（rdata_o）、写使能（wen_o）、读使能（ren_o）信号进行寄存器访问。

### 2.2 位宽可参数化 — DS.REG_RC.CFG.001

`DATA_WIDTH` 可参数化配置，≥1，默认 32。

### 2.3 时序逻辑 — DS.REG_RC.FUNC.004

模块为时序逻辑实现，包含时钟（clk）和异步复位（rst_n）端口，所有输出为寄存器输出。

### 2.4 异步复位 — DS.REG_RC.FUNC.001

`rst_n` 低有效异步复位。复位后寄存器清零。

### 2.5 硬件置位 — DS.REG_RC.FUNC.002

`hw_set=1` 时，`hw_set_data` 在 `clk` 上升沿存入 DFF。优先级高于读清零。

| hw_set | 行为 |
|:--:|------|
| 0 | 见 §2.4 |
| 1 | `reg_q ← hw_set_data`（posedge clk） |

### 2.6 读清零 — DS.REG_RC.FUNC.003

`rd_en=1` 时读+清零：`rdata` 组合当拍返回当前值，下一拍 `reg_q ← 0`（清零）。`rdata` 恒等于 `reg_q`，`rd_en=0` 时仅不触发清零，仍返回当前值。

| rd_en | hw_set | 行为 |
|:--:|:--:|------|
| 0 | 0 | `rdata=reg_q`，`reg_q` 保持 |
| 1 | 0 | `rdata=reg_q`，下一拍 `reg_q←0` |
| × | 1 | `rdata=reg_q`；`reg_q←hw_set_data`（优先） |

### 2.7 综合 — DS.REG_RC.PERF.001

时序模块，1GHz 全部 MET。综合数据详见 VR 文档 §3。

---

## 7. PPA（综合结果）

| 配置 | DATA_WIDTH | 面积(µm²) | 物理(ns) | slack(ns) | 功耗(µW) |
| :--- | :--------: | ---------: | :------: | :-------: | -------: |
| A    |     32     |   **63.54** |   0.51   |   0.49   | 511.08   |
| B    |      8     |   **15.99** |   0.51   |   0.49   | 132.73   |
| C    |     64     |  **126.95** |   0.54   |   0.46   | 1089.50  |
| D    |      1     |    **1.98** |   0.50   |   0.50   | 16.75    |

> TSMC 12nm，1GHz 全部 MET。物理(ns) = 1.0ns − slack，均为 reg→reg 路径。面积与 DATA_WIDTH 线性正比（约 1.98µm²/bit），功耗随位宽线性增长。

---

## 3. 方案分析

### 3.1 原理分析

读清零寄存器 = D 触发器 + 同拍清零：

```
reg_q ← (hw_set) ? hw_set_data : (rd_en) ? 0 : reg_q    (posedge clk, NBA)
rdata = reg_q                                             (combinational)
```

`rd_en=1` 时组合读返回当前值；同一周期 NBA 将 `reg_q ← 0`，在周期末生效。连续读多拍：第一拍返回旧值，第二拍返回 0。`hw_set` 优先级高于 `rd_en`。

### 3.2 设计方案

1. **复位**：`rst_n=0` → `reg_q` 清零。
2. **读路径**：`rdata = reg_q`（组合当拍返回，恒有效）。
3. **清零路径**：`rd_en=1` → `reg_q ← 0`（NBA，同拍周期末生效）。
4. **置位路径**：`hw_set=1` → `reg_q ← hw_set_data`（优先于清零）。
5. **参数约束**：`DATA_WIDTH ≥ 1`。

---

## 4. 配置参数

| 参数 | 配置范围 | 默认值 | 描述 |
|------|----------|--------|------|
| DATA_WIDTH | ≥1 | 32 | 寄存器位宽 |

---

## 5. 接口

| 信号名 | 位宽 | I/O | 时钟域 | 描述 |
|--------|------|-----|--------|------|
| clk | 1 | I | clk | 时钟 |
| rst_n | 1 | I | clk | 异步复位，低有效 |
| hw_set | 1 | I | clk | 硬件置位使能 |
| hw_set_data | DATA_WIDTH | I | clk | 硬件置位数据 |
| rd_en | 1 | I | - | 读使能（读+清零，高有效） |
| rdata | DATA_WIDTH | O | - | 读数据（恒等于 `reg_q`，组合输出） |

---

## 6. 时序图

![reg_rc_hw_set_clear](figures/reg_rc_hw_set_clear.svg)

---

