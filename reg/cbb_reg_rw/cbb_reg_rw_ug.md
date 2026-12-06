# CBB_REG_RW_UG

---

## 目录

- 1. 功能及应用场景
- 2. 规格
- 3. 方案分析
- 4. 配置参数
- 5. 接口
- 6. 时序图

---

## 1. 功能及应用场景

CBB_REG_RW 是一个参数化读写寄存器。写端口同步写入，rdata 为寄存器输出，始终有效。适用于以下场景：

- **通用控制/状态寄存器**：CPU 通过总线读写单个寄存器。
- **数据暂存**：流水线间数据传递。

---
## 2. 规格

### 规格汇总

| DS 编号 | 类型 | 简述 |
|---|---|---|
| DS.REG_RW.INTF.001 | INTF | 寄存器读写接口 |
| DS.REG_RW.CFG.001 | CFG | 位宽可参数化 |
| DS.REG_RW.FUNC.001 | FUNC | 异步复位 |
| DS.REG_RW.FUNC.002 | FUNC | 写操作 |
| DS.REG_RW.FUNC.003 | FUNC | 读操作 |
| DS.REG_RW.PERF.001 | PERF | 综合 |

### 2.1 寄存器读写接口 — DS.REG_RW.INTF.001

模块提供标准的寄存器读写接口，通过地址（addr_i）、写数据（wdata_i）、读数据（rdata_o）、写使能（wen_o）、读使能（ren_o）信号进行寄存器访问。

### 2.2 位宽可参数化 — DS.REG_RW.CFG.001

`DATA_WIDTH` 数据位宽（≥1）。默认 DW=32。

### 2.3 异步复位 — DS.REG_RW.FUNC.001

`rst_n` 低有效异步复位。复位后寄存器清零。

### 2.4 写操作 — DS.REG_RW.FUNC.002

`wr_en=1` 时，寄存器在下一拍写入 `wdata`。`wr_en=0` 时保持。

### 2.5 读操作 — DS.REG_RW.FUNC.003

`rdata` 为寄存器输出，始终反映寄存器当前值，无需读使能门控。

### 2.6 综合 — DS.REG_RW.PERF.001

时序模块，1GHz 全部 MET（slack=0.49ns）。综合数据详见 §7。

---

## 3. 方案分析

### 3.1 原理分析

单寄存器 = D 触发器阵列 + 写使能门控，寄存器输出直接驱动 rdata：

```
写: rdata ← (wr_en) ? wdata : rdata    (posedge clk, async rst_n)
读: rdata 始终有效，无需读使能
```

### 3.2 设计方案

1. **写路径**：`always @(posedge clk or negedge rst_n)`，`wr_en=1` 时写入。
2. **读路径**：`rdata` 为寄存器输出，始终有效，无组合读选通。

---

## 4. 配置参数

| 参数 | 配置范围 | 默认值 | 描述 |
|------|----------|--------|------|
| DATA_WIDTH | ≥1 | 32 | 数据位宽 |

---

## 5. 接口

| 信号名 | 位宽 | I/O | 时钟域 | 描述 |
|--------|------|-----|--------|------|
| clk | 1 | I | clk | 模块工作时钟 |
| rst_n | 1 | I | clk | 异步复位，低有效 |
| wr_en | 1 | I | clk | 写使能，高有效 |
| wdata | DATA_WIDTH | I | clk | 写数据 |
| rdata | DATA_WIDTH | O | clk | 读数据，寄存器输出 |

---

## 6. 时序图

![reg_rw_read_write](figures/reg_rw_read_write.svg)

> 写：`wr_en=1` → `rdata` 下一拍更新。读：`rdata` 始终有效，无需读使能。

---

## 7. PPA（综合结果）

| 配置 | DATA_WIDTH | 面积(µm²) | 物理(ns) | slack(ns) | 功耗(µW) |
| :--- | :--------: | ---------: | :------: | :-------: | -------: |
| A    |     32     |   **63.50** |   0.21   |   0.49    | 485.60 |
| B    |     8      |   **15.94** |   0.21   |   0.49    | 127.66 |
| C    |     1      |   **2.03**  |   0.21   |   0.49    | 16.64  |

> TSMC 12nm，1GHz 全部 MET。`create_clock clk -period 1.0ns`，`set_input_delay`/`set_output_delay` 各 0.3ns。物理(ns)=data arrival time，slack=0.49ns。功耗=Total Dynamic Power。

---