# CBB_REG_WS_UG

## 目录

- 1. 功能及应用场景
- 2. 规格
- 3. 方案分析
- 4. 配置参数
- 5. 接口
- 6. 时序图

---

## 1. 功能及应用场景

CBB_REG_WS 是一个参数化写1置位寄存器（Write-1-Set Register）。软件写1置位对应位，写0保持不变。硬件可置位（优先于写置位）。支持按位独立置位。适用于以下场景：

- **控制位使能**：软件逐位开启功能模块。
- **标志位逐位置位**：软件触发特定标志位。
- **中断使能寄存器**：逐位使能中断源。

---
## 2. 规格

### 规格汇总

| DS 编号 | 类型 | 简述 |
|---|---|---|
| DS.REG_WS.INTF.001 | INTF | 寄存器读写接口 |
| DS.REG_WS.CFG.001 | CFG | 位宽可参数化 |
| DS.REG_WS.FUNC.005 | FUNC | 时序逻辑 |
| DS.REG_WS.FUNC.001 | FUNC | 异步复位 |
| DS.REG_WS.FUNC.002 | FUNC | 硬件置位 |
| DS.REG_WS.FUNC.003 | FUNC | 写1置位 |
| DS.REG_WS.FUNC.004 | FUNC | 软件读取 |
| DS.REG_WS.PERF.001 | PERF | 综合 |

### 2.1 寄存器读写接口 — DS.REG_WS.INTF.001

模块提供标准的寄存器读写接口，通过地址（addr_i）、写数据（wdata_i）、读数据（rdata_o）、写使能（wen_o）、读使能（ren_o）信号进行寄存器访问。

### 2.2 位宽可参数化 — DS.REG_WS.CFG.001

`DATA_WIDTH` 可参数化配置，≥1，默认 32。

### 2.3 时序逻辑 — DS.REG_WS.FUNC.005

模块为时序逻辑实现，包含时钟（clk）和异步复位（rst_n）端口，所有输出为寄存器输出。

### 2.4 异步复位 — DS.REG_WS.FUNC.001

`rst_n` 低有效异步复位。复位后寄存器清零。

### 2.5 硬件置位 — DS.REG_WS.FUNC.002

`hw_set=1` 时 `reg_q ← hw_set_data`（posedge clk），优先级高于写置位。

### 2.6 写1置位 — DS.REG_WS.FUNC.003

`wr_en=1` 时 `reg_q ← reg_q | wdata`：`wdata[i]=1` 置位 bit i，`wdata[i]=0` 保持。同拍 `hw_set=1` 则写置位无效。

| wr_en | wdata[i] | 行为 |
|:--:|:--:|------|
| 0 | × | bit i 保持 |
| 1 | 0 | bit i 保持 |
| 1 | 1 | bit i ← 1 |

### 2.7 软件读取 — DS.REG_WS.FUNC.004

`rdata` 恒等于 `reg_q`（组合当拍），无需读使能门控。

### 2.8 综合 — DS.REG_WS.PERF.001

时序模块，1GHz 全部 MET。综合数据详见 VR 文档 §3。

---

## 7. PPA（综合结果）

| 配置 | DATA_WIDTH | 面积(µm²) | 物理(ns) | slack(ns) | 功耗(µW) |
| :--- | :--------: | ---------: | :------: | :-------: | -------: |
| A    |     32     |   **69.49** |   0.52   |   0.48   | 667.53   |
| B    |      8     |   **17.51** |   0.51   |   0.49   | 163.16   |
| C    |     64     |  **139.07** |   0.51   |   0.49   | 1294.00  |
| D    |      1     |    **2.17** |   0.51   |   0.49   | 20.58    |

> TSMC 12nm，1GHz 全部 MET。物理(ns) = 1.0ns − slack，均为 reg→reg 路径。面积与 DATA_WIDTH 线性正比（约 2.17µm²/bit），功耗随位宽线性增长。

---

## 3. 方案分析

### 3.1 原理分析

写1置位 = D 触发器 + 按位OR置位 + 硬件覆盖：

```
reg_q ← (hw_set) ? hw_set_data : (wr_en) ? (reg_q | wdata) : reg_q    (posedge clk)
rdata = reg_q                                                              (combinational)
```

### 3.2 设计方案

1. **复位**：`rst_n=0` → `reg_q` 清零。
2. **置位优先**：`hw_set=1` → `reg_q ← hw_set_data`。
3. **写置位**：`wr_en=1` → `reg_q ← reg_q | wdata`。
4. **读路径**：`rdata = reg_q`（组合输出，恒有效）。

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
| wr_en | 1 | I | clk | 写使能 |
| wdata | DATA_WIDTH | I | clk | 写数据（1=置位，0=保持） |
| rdata | DATA_WIDTH | O | - | 读数据（恒等于 `reg_q`，组合输出） |

---

## 6. 时序图

![reg_ws_hw_set_wr_set](figures/reg_ws_hw_set_wr_set.svg)

---

