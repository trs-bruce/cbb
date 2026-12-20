# CBB_SIMD_INT_UNPACK_LANE_UG

---

## 目录

- [1. 功能及应用场景](#1-功能及应用场景)
- [2. 规格](#2-规格)
- [3. 方案分析](#3-方案分析)
- [4. 配置参数](#4-配置参数)
- [5. 接口](#5-接口)
- [6. 时序说明](#6-时序说明)
- [7. PPA](#7-ppa)

---

## 1. 功能及应用场景

`CBB_SIMD_INT_UNPACK_LANE` 是一个单通道、位宽可参数化的 SIMD 整数扩展单元。模块首先把 `SRC_WIDTH` 位无符号输入零扩展到 `DST_WIDTH` 位，然后固定左移 `DST_WIDTH-SRC_WIDTH` 位，在输出低位补零。

模块为纯组合逻辑，不包含时钟、复位、握手、寄存器、`always` 或 `initial`。默认配置为 `8 -> 16`，也可配置为 `16 -> 32`、`32 -> 64` 等窄位整数向宽位整数转换。

**核心特性：**

- 单通道无符号整数扩展
- 输入首先执行零扩展，高位补 0
- 固定左移 `DST_WIDTH-SRC_WIDTH` 位
- 左移后的输出低位补 0
- 无舍入、无饱和、无状态标志
- 参数化源位宽与目标位宽
- 纯组合、可综合实现

**典型应用场景：**

- SIMD 整数向量位宽扩展
- 定点数小数位位置调整
- 窄数据进入宽运算通路前的格式整理
- AI/DSP 数据通路中的低位补零扩展
- 与固定右移压缩模块配套的数据格式转换

> **假设说明**：当前 RTL 已删除 `sign_i`，只执行零扩展，不支持符号扩展。左移量也不是运行时输入，而是由两个位宽参数的差值固定确定。

---

## 2. 规格

### 2.0 规格汇总

| DS 编号 | 类型 | 简述 |
|---|---|---|
| DS.SIMD_INT_UNPACK_LANE.INTF.001 | INTF | 纯组合接口：`data_i` 输入，`z_o` 输出 |
| DS.SIMD_INT_UNPACK_LANE.CFG.001 | CFG | `SRC_WIDTH` 和 `DST_WIDTH` 在 elaboration/综合时确定 |
| DS.SIMD_INT_UNPACK_LANE.FUNC.001 | FUNC | 输入从 `SRC_WIDTH` 位零扩展到 `DST_WIDTH` 位 |
| DS.SIMD_INT_UNPACK_LANE.FUNC.002 | FUNC | 零扩展结果固定左移 `DST_WIDTH-SRC_WIDTH` 位 |
| DS.SIMD_INT_UNPACK_LANE.FUNC.003 | FUNC | 输出低 `DST_WIDTH-SRC_WIDTH` 位补 0 |
| DS.SIMD_INT_UNPACK_LANE.PERF.001 | PERF | 零拍寄存器延迟，输出仅受组合传播延迟影响 |

### 2.1 零扩展 — DS.SIMD_INT_UNPACK_LANE.FUNC.001

扩展位数为：

```text
EXT_WIDTH = DST_WIDTH - SRC_WIDTH
```

输入高位补 `EXT_WIDTH` 个 0：

```verilog
extended_data = {{EXT_WIDTH{1'b0}}, data_i};
```

因为执行的是零扩展，所以输入始终按无符号数处理。即使 `data_i[SRC_WIDTH-1]=1`，扩展后的高位仍然补 0，不会复制输入最高位。

### 2.2 固定左移 — DS.SIMD_INT_UNPACK_LANE.FUNC.002

固定左移量为：

```text
FIXED_SHIFT = DST_WIDTH - SRC_WIDTH
```

零扩展后的数据在 `DST_WIDTH` 位范围内左移：

```verilog
z_o = extended_data << FIXED_SHIFT;
```

以默认 `8 -> 16` 配置为例：

```text
data_i        = 8'h35
extended_data = 16'h0035
FIXED_SHIFT   = 8
z_o           = 16'h3500
```

### 2.3 低位补零 — DS.SIMD_INT_UNPACK_LANE.FUNC.003

由于固定左移量正好等于目标位宽与源位宽之差，最终功能等价于：

```verilog
z_o = {data_i, {(DST_WIDTH-SRC_WIDTH){1'b0}}};
```

也就是说：

- `data_i` 被放置在 `z_o` 的高 `SRC_WIDTH` 位；
- `z_o` 的低 `DST_WIDTH-SRC_WIDTH` 位固定补 0；
- 输入的全部 `SRC_WIDTH` 位都被保留；
- 不产生舍入或饱和。

典型配置的位映射如下：

| 配置 | 输入映射 | 输出补零区域 |
|---|---|---|
| 8 -> 16 | `data_i[7:0] -> z_o[15:8]` | `z_o[7:0]=0` |
| 16 -> 32 | `data_i[15:0] -> z_o[31:16]` | `z_o[15:0]=0` |
| 32 -> 64 | `data_i[31:0] -> z_o[63:32]` | `z_o[31:0]=0` |

### 2.4 数值含义

若把输入和输出解释为普通无符号整数，则该操作等价于：

```text
z_o = data_i × 2^(DST_WIDTH-SRC_WIDTH)
```

如果输入、输出属于具有不同小数位定义的定点格式，该位移也可以用于调整二进制小数点位置。具体数值是否保持不变取决于上下游采用的定点格式约定。

> 本模块名称中的 UNPACK 表示数据位宽展开，不表示能够恢复此前 PACK 舍入、截断或饱和丢失的信息。

---

## 3. 方案分析

### 3.1 原理分析

本模块的数据路径只有两个步骤：

1. 在输入高位补 0，将 `SRC_WIDTH` 位数据扩展到 `DST_WIDTH` 位；
2. 将扩展结果固定左移 `DST_WIDTH-SRC_WIDTH` 位，使原输入落在输出高位、输出低位补 0。

由于移位量是编译期常量，并且正好等于位宽差值，综合结果通常可以直接化简为位拼接和常量连线，不需要运行时桶形移位器。

### 3.2 设计方案

| 方法 | 优点 | 缺点 |
|---|---|---|
| 运行时可变左移 | 使用灵活 | 需要移位控制端口和桶形移位器 |
| 符号/零扩展运行时选择 | 同时支持有符号和无符号 | 增加控制和选择逻辑 |
| 固定零扩展 + 固定左移（本设计） | 接口简单；逻辑规模小；综合易优化 | 不支持符号扩展和运行时移位 |

---

## 4. 配置参数

| 参数 | 合法设计范围 | 默认值 | 描述 |
|---|---|---:|---|
| `SRC_WIDTH` | `SRC_WIDTH >= 1` | 8 | 输入窄整数位宽 |
| `DST_WIDTH` | `DST_WIDTH > SRC_WIDTH` | 16 | 输出宽整数位宽 |

推荐成对配置：

| 扩展类型 | `SRC_WIDTH` | `DST_WIDTH` | `EXT_WIDTH/FIXED_SHIFT` |
|---|---:|---:|---:|
| 8 -> 16 | 8 | 16 | 8 |
| 16 -> 32 | 16 | 32 | 16 |
| 32 -> 64 | 32 | 64 | 32 |

> 当前 RTL 不含 `initial` 参数检查。集成和综合脚本必须保证 `DST_WIDTH > SRC_WIDTH`，否则重复拼接次数或位宽计算将不符合设计意图。

---

## 5. 接口

| 信号名 | 位宽 | I/O | 时钟域 | 描述 |
|---|---:|:---:|---|---|
| `data_i` | `SRC_WIDTH` | I | - | 单通道源无符号整数 |
| `z_o` | `DST_WIDTH` | O | - | 零扩展并固定左移后的宽位结果 |

模块没有控制信号、时钟或复位，所有接口均属于组合数据路径。

---

## 6. 时序说明

`CBB_SIMD_INT_UNPACK_LANE` 为纯组合模块，不存在按时钟周期定义的采样和输出延迟：

- `data_i` 改变后，`z_o` 经组合传播延迟后更新；
- 模块不保存历史输入，也不存在输出保持功能；
- 固定移位可由综合工具优化为连线，实际延迟主要来自布线；
- 若系统需要寄存器到寄存器的数据路径，应在模块外部增加输入、输出寄存器 wrapper。

---

## 7. PPA

### 7.1 综合环境

综合日期：2026-09-15；验证环境；工具 Synopsys Design Compiler W-2024.09-SP3，compile_ultra。

工艺库：TSMC 12nm `tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c`，corner `ssgnp0p9v125c`（SS，0.9 V，125°C）。使用 ZeroWireload 零线负载模型。NAND2 等效门按库中 `ND2RTND0BWP7D5T16P96CPD` 的实读面积 0.138240 µm² 折算。

综合输入为用户提供的 cbb_simd_int_unpack_lane.v 和 cbb_simd_int_unpack_lane_wrap.v，未修改 RTL。顶层为 CBB_SIMD_INT_UNPACK_LANE_WRAP；分别以 SRC_WIDTH,DST_WIDTH=8,16 / 16,32 / 32,64 展开，均为单通道。

时钟周期 1.000 ns（1 GHz 目标），理想时钟，clock uncertainty/transition=0；数据输入/输出 delay=0、输入 transition=0、输出负载=0；rst_n 异步复位路径设为 false path。未使用 retiming。结果为前端逻辑综合估算，包含 wrapper 寄存器，不包含布局布线寄生与真实时钟树。

### 7.2 面积与性能

| 配置 | 总单元面积 µm² | 组合面积 µm² | 时序单元面积 µm² | 单元数 | 寄存器数 | NAND2 等效门 | 最差 setup slack ns | 数据到达时间 ns | 组合级数 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| INT8→INT16 | 15.667200 | 0.184320 | 15.482880 | 17 | 16 | 113.33 | +0.942993 | 0.040681 | 0 |
| INT16→INT32 | 31.150079 | 0.184320 | 30.965759 | 33 | 32 | 225.33 | +0.937947 | 0.045018 | 0 |
| INT32→INT64 | 62.115839 | 0.184320 | 61.931519 | 65 | 64 | 449.33 | +0.937947 | 0.045018 | 0 |

最差 setup slack 直接取 report_timing 的带符号实际裕量；正值表示满足 1 ns setup 约束，不是 report_qor 截断为零的负裕量汇总。数据到达时间包含发射触发器 clk→Q；组合级数取 report_qor。

lane 实现的补零和固定移位等价于将 data_i 接到 z_o 高位、低位接零。综合网表确认三组分别保留 16/32/64 个触发器，以及各 1 个 TIELBWP7D5T16P96CPD 常零单元（0.184320 µm²）；低位常零输出的寄存器被优化。关键寄存器路径没有组合逻辑，表中非零组合面积来自常零单元。面积近似为 1.935360 × SRC_WIDTH + 0.184320 µm²，尾数差异来自报告精度。

### 7.3 功耗估算

无向量（vectorless）活动传播，data_i 静态概率 0.5、toggle_rate=0.1 次/周期（周期 1 ns）；rst_n 固定为 1 且不翻转。未导入 SAIF/VCD。动态功耗包括寄存器时钟引脚内部功耗，但不含后端时钟树；不代表实际工作负载或签核功耗。

| 配置 | 动态功耗 µW | 漏电功耗 µW | 总功耗 µW |
|---|---:|---:|---:|
| INT8→INT16 | 49.6060 | 0.1047979 | 49.7107979 |
| INT16→INT32 | 98.3927 | 0.1836672 | 98.5763672 |
| INT32→INT64 | 196.7757 | 0.3673306 | 197.1430306 |

功耗取自 power_detail.rpt，按其单位换算为 µW；总功耗为动态功耗与漏电功耗之和。

### 7.4 时序与约束检查

| 配置 | 最差 hold slack ns | hold 违例路径数（report_qor） |
|---|---:|---:|
| INT8→INT16 | -0.007759 | 8 |
| INT16→INT32 | -0.006687 | 16 |
| INT32→INT64 | -0.006687 | 32 |

setup 达标不等于完整时序收敛。上述理想时钟及零 I/O delay 条件下的 hold 违例需在实际接口约束和后端实现中重新评估；输出零负载条件下的 min_capacitance 违例见 constraints.rpt。set_max_area=0 是面积优化目标，因此 max_area 违例不表示综合失败。

check_design 中 LINT-31（共用输出连线）与 LINT-52（常量输出）来自低位输出统一接零，分别为 7/15/31 条和 8/16/32 条，符合此模块的功能。导出网表时 VO-4 提示包含 assign 连线；UISN-40 提示自动加入 DesignWare。check_timing 未报告未约束端点或组合环路。

本报告仅比较三种实际综合的单通道整数位宽。模块无 LANE_NUM 参数，未执行参考 FP 报告中的 1/2/4/8 通道扩展实验。原始 check_design、check_timing 及完整工具警告均保留。



