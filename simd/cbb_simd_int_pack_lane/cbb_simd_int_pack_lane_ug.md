# CBB_SIMD_INT_PACK_LANE_UG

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

`CBB_SIMD_INT_PACK_LANE` 是一个单通道、位宽可参数化的 SIMD 有符号整数压缩单元。模块把 `SRC_WIDTH` 位输入按算术方式固定右移 `SRC_WIDTH/2` 位，使用被移除的低半部分完成舍入，再将结果饱和到 `DST_WIDTH` 位有符号整数范围。

模块为纯组合逻辑，不包含时钟、复位、握手、寄存器、`always` 或 `initial`。默认配置为 `16 -> 8`，也可配置为 `32 -> 16`、`64 -> 32` 等宽位整数向窄位整数转换。

**核心特性：**

- 单通道有符号整数压缩，输入按二进制补码解释
- 固定算术右移 `SRC_WIDTH/2` 位
- 被丢弃位参与舍入，而不是简单截取输入高位
- 支持 RNU、RNE、RDN、ROD 四种整数舍入模式
- 对舍入后的完整结果执行有符号饱和
- 输出独立饱和标志 `sat_o`
- 参数化源位宽与目标位宽
- 纯组合、可综合实现

**典型应用场景：**

- SIMD 整数向量位宽压缩
- 定点数据缩放和重新量化
- AI 推理中累加结果向低位宽数据转换
- DSP 数据通路中的舍入与饱和窄化
- 宽整数运算结果写回窄寄存器或窄存储单元

> **假设说明**：当前 RTL 删除了运行时符号控制，始终按照有符号二进制补码处理。右移量也不是运行时输入，而是固定为 `SRC_WIDTH/2`。典型配置建议满足 `DST_WIDTH = SRC_WIDTH/2`。

---

## 2. 规格

### 2.0 规格汇总

| DS 编号 | 类型 | 简述 |
|---|---|---|
| DS.SIMD_INT_PACK_LANE.INTF.001 | INTF | 纯组合接口：`data_i`、`vxrm_i` 输入，`z_o`、`sat_o` 输出 |
| DS.SIMD_INT_PACK_LANE.CFG.001 | CFG | `SRC_WIDTH` 和 `DST_WIDTH` 在 elaboration/综合时确定 |
| DS.SIMD_INT_PACK_LANE.FUNC.001 | FUNC | 输入固定算术右移 `SRC_WIDTH/2` 位 |
| DS.SIMD_INT_PACK_LANE.FUNC.002 | FUNC | 支持 RNU、RNE、RDN、ROD 四种舍入模式 |
| DS.SIMD_INT_PACK_LANE.FUNC.003 | FUNC | 舍入结果超出目标有符号范围时钳位到最大值或最小值 |
| DS.SIMD_INT_PACK_LANE.FUNC.004 | FUNC | `sat_o=1` 表示结果发生正向或负向饱和 |
| DS.SIMD_INT_PACK_LANE.PERF.001 | PERF | 零拍寄存器延迟，输出仅受组合传播延迟影响 |

### 2.1 固定右移 — DS.SIMD_INT_PACK_LANE.FUNC.001

固定右移量为：

```text
FIXED_SHIFT = SRC_WIDTH / 2
```

输入按有符号二进制补码解释，并执行算术右移：

```verilog
shifted_data = $signed(data_i) >>> FIXED_SHIFT;
```

算术右移时，高位补原输入符号位。以 `SRC_WIDTH=32` 为例，模块固定右移 16 位：

```text
data_i[31:16] 形成右移后的基础结果
data_i[15]    为 guard bit
data_i[14:0] 参与 sticky bit 判断
```

因此，本模块不是简单输出 `data_i[31:16]`，低 16 位仍会影响最终舍入结果。

### 2.2 舍入模式 — DS.SIMD_INT_PACK_LANE.FUNC.002

`vxrm_i` 控制四种整数舍入方式：

| `vxrm_i` | 模式 | 舍入增量条件 | 含义 |
|:---:|---|---|---|
| `00` | RNU | `guard_bit` | 向最近值舍入，正好一半时向上 |
| `01` | RNE | `guard_bit & (sticky_bit \| shifted_data[0])` | 向最近值舍入，正好一半时取偶数 |
| `10` | RDN | `0` | 不增加舍入增量；算术右移结果保持不变 |
| `11` | ROD | `~shifted_data[0] & (guard_bit \| sticky_bit)` | 存在非零丢弃位时强制结果为奇数 |

舍入辅助位定义如下：

- `guard_bit`：被保留结果右侧的第一位，即 `data_i[FIXED_SHIFT-1]`
- `sticky_bit`：guard 以下所有丢弃位的按位或
- `discarded_nonzero`：`guard_bit | sticky_bit`，表示被丢弃部分是否非零

例如在 `32 -> 16` 配置下：

```text
data_i = 32'h0002_8000
基础结果 = 16'h0002
guard = 1
sticky = 0
```

对应结果：

| 模式 | 舍入后结果 |
|---|---|
| RNU | `16'h0003` |
| RNE | `16'h0002`，基础结果为偶数 |
| RDN | `16'h0002` |
| ROD | `16'h0003` |

### 2.3 完整位宽舍入

RTL 将右移结果扩展到 `SRC_WIDTH+1` 位后再加 `round_increment`：

```text
rounded_data = sign_extend(shifted_data) + round_increment
```

额外的一位用于保留符号或进位，避免在执行饱和判断前因提前截断而丢失溢出信息。

### 2.4 有符号饱和 — DS.SIMD_INT_PACK_LANE.FUNC.003

目标 `DST_WIDTH` 位有符号整数范围为：

```text
SIGNED_MAX =  2^(DST_WIDTH-1) - 1
SIGNED_MIN = -2^(DST_WIDTH-1)
```

默认 `DST_WIDTH=8` 时：

```text
SIGNED_MAX =  127 = 8'h7F
SIGNED_MIN = -128 = 8'h80
```

输出选择规则：

| 条件 | `z_o` | `sat_o` |
|---|---|:---:|
| `rounded_data > SIGNED_MAX` | `SIGNED_MAX` | 1 |
| `rounded_data < SIGNED_MIN` | `SIGNED_MIN` | 1 |
| 结果处于目标范围内 | `rounded_data[DST_WIDTH-1:0]` | 0 |

### 2.5 饱和标志 — DS.SIMD_INT_PACK_LANE.FUNC.004

`sat_o` 是当前通道的饱和状态：

```text
sat_o = positive_overflow | negative_overflow
```

舍入导致结果越过目标边界时同样置位。例如，目标为有符号 8 位，舍入前结果为 127，舍入增量为 1，则最终钳位为 127，且 `sat_o=1`。

---

## 3. 方案分析

### 3.1 原理分析

整数压缩不能只依靠位选，因为直接截取高位无法实现指定舍入，也无法对目标范围之外的结果执行饱和。本设计的数据路径分为以下步骤：

1. 将 `data_i` 解释为有符号二进制补码；
2. 固定算术右移 `SRC_WIDTH/2` 位；
3. 从被丢弃的低半部分提取 guard 和 sticky；
4. 根据 `vxrm_i` 生成一位舍入增量；
5. 在 `SRC_WIDTH+1` 位宽上完成加一；
6. 将完整舍入结果与目标最大值、最小值比较；
7. 输出正常截取结果或饱和值，并产生 `sat_o`。

### 3.2 设计方案

| 方法 | 优点 | 缺点 |
|---|---|---|
| 直接截取输入高位 | 逻辑最少 | 不支持舍入；越界时发生回绕，不能饱和 |
| 运行时可变移位 | 使用灵活 | 需要桶形移位器，面积和组合延迟较大 |
| 固定移位 + 舍入 + 饱和（本设计） | 运算语义明确；综合可对常量移位优化；满足定点压缩需求 | 右移量不能运行时改变 |

固定移位在 elaboration 时确定，综合工具通常可将其优化为连线重排；主要组合逻辑来自舍入增量选择、加法和上下界比较。

---

## 4. 配置参数

| 参数 | 合法设计范围 | 默认值 | 描述 |
|---|---|---:|---|
| `SRC_WIDTH` | 建议为大于等于 2 的偶数 | 16 | 源有符号整数位宽；固定右移量为其一半 |
| `DST_WIDTH` | `1 <= DST_WIDTH < SRC_WIDTH` | 8 | 目标有符号整数位宽 |

推荐成对配置：

| 压缩类型 | `SRC_WIDTH` | `DST_WIDTH` | `FIXED_SHIFT` |
|---|---:|---:|---:|
| 16 -> 8 | 16 | 8 | 8 |
| 32 -> 16 | 32 | 16 | 16 |
| 64 -> 32 | 64 | 32 | 32 |

> 当前 RTL 不含 `initial` 参数检查。集成和综合脚本应保证参数满足设计约束，尤其应避免 `DST_WIDTH >= SRC_WIDTH` 或奇数 `SRC_WIDTH`。

---

## 5. 接口

| 信号名 | 位宽 | I/O | 时钟域 | 描述 |
|---|---:|:---:|---|---|
| `data_i` | `SRC_WIDTH` | I | - | 单通道源有符号整数，二进制补码表示 |
| `vxrm_i` | 2 | I | - | 舍入模式：00 RNU、01 RNE、10 RDN、11 ROD |
| `z_o` | `DST_WIDTH` | O | - | 舍入并饱和后的窄位有符号整数 |
| `sat_o` | 1 | O | - | 饱和标志；1 表示输出被钳位到目标最大值或最小值 |

模块没有时钟和复位，所有接口均属于组合数据路径。

---

## 6. 时序说明

`CBB_SIMD_INT_PACK_LANE` 为纯组合模块，不存在按时钟周期定义的采样和输出延迟：

- `data_i` 或 `vxrm_i` 改变后，`z_o` 和 `sat_o` 经组合传播延迟后更新；
- 模块不保存历史输入，也不存在输出保持功能；
- 若系统需要寄存器到寄存器的数据路径，应在模块外部增加输入、输出寄存器 wrapper；
- 静态时序分析应约束输入到输出的组合路径，或将本模块置于两个寄存器级之间分析。

---

## 7. PPA

### 7.1 综合环境

综合日期：2026-09-15。虚拟机：验证环境；工具：Synopsys Design Compiler W-2024.09-SP3，compile_ultra。

工艺库：TSMC 12nm `tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c`，corner `ssgnp0p9v125c`（SS，0.9 V，125°C）；ZeroWireload 零线负载模型。NAND2 等效门按实读库单元 `ND2RTND0BWP7D5T16P96CPD` 的面积 0.138240 µm² 折算。

综合顶层：`CBB_SIMD_INT_PACK_LANE_WRAP`。读取用户提供的 lane 和 wrapper，分别以 `SRC_WIDTH,DST_WIDTH=16,8 / 32,16 / 64,32` 展开。全部为单通道，包含数据及 vxrm 输入寄存器、z 及 sat 输出寄存器；面积不代表纯组合 lane 面积。未修改这两个 RTL 文件。

时序约束：clk 周期 1.000 ns（1 GHz 目标），理想时钟，uncertainty/transition=0；数据输入/输出 delay=0，输入 transition=0，输出 load=0；异步复位 rst_n 的路径设为 false path。寄存器不做 retiming。以上条件用于前端 PPA 比较，不包含布局布线寄生与真实时钟树。

### 7.2 面积与性能

| 配置 | 总单元面积 µm² | 组合面积 µm² | 寄存器面积 µm² | 单元数 | 寄存器数 | NAND2 等效门 | 最差 setup slack ns | 数据到达时间 ns | 组合级数 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| INT16→INT8 | 31.426559 | 5.299200 | 26.127359 | 58 | 27 | 227.33 | +0.774556 | 0.206257 | 10 |
| INT32→INT16 | 59.120639 | 9.768960 | 49.351679 | 109 | 51 | 427.67 | +0.608800 | 0.371977 | 18 |
| INT64→INT32 | 114.324477 | 18.524160 | 95.800318 | 209 | 99 | 827.00 | +0.264829 | 0.713820 | 39 |

最差 setup slack 取 report_timing 的带符号实际裕量（正值为满足），不是 report_qor 中截断为零的负裕量汇总 WNS。数据到达时间含发射触发器 clk→Q 和组合延迟，不含接收触发器 setup；组合级数取 report_qor。三组配置在上述 1 ns 条件下均满足 setup。

### 7.3 功耗估算

使用无向量（vectorless）活动传播：data_i/vxrm_i 静态概率 0.5，toggle_rate=0.1 次/时钟周期（1 ns 周期）；rst_n 固定为 1、不翻转。未导入 SAIF/VCD。动态功耗包含寄存器时钟引脚内部功耗，但没有布局后时钟树功耗；结果不能作为实际工作负载或签核功耗。

| 配置 | 动态功耗 µW | 漏电功耗 µW | 总功耗 µW |
|---|---:|---:|---:|
| INT16→INT8 | 85.5333 | 0.2034223 | 85.7367223 |
| INT32→INT16 | 159.4454 | 0.3354060 | 159.7808060 |
| INT64→INT32 | 309.0341 | 0.6508809 | 309.6849809 |

动态与漏电分别从 power_detail.rpt 读取并换算为 µW，总功耗为两项之和。

### 7.4 检查与限制

三组配置均完成技术映射，无黑盒；check_design/check_timing 原始报告随附。保留 RTL 的显式符号转换提示（VER-318）以及工具自动加入 DesignWare 的提示（UISN-40）。

| 配置 | 最差 hold slack ns | hold 违例路径数（report_qor） |
|---|---:|---:|
| INT16→INT8 | -0.007759 | 18 |
| INT32→INT16 | -0.006687 | 34 |
| INT64→INT32 | -0.006687 | 66 |

当前理想时钟及零 I/O delay 约束下存在 hold 违例，因此这里的 setup 达标不等于完整时序收敛；后续需结合真实 I/O 时序、时钟树及后端 hold 修复重新评估。set_max_area=0 仅作为尽量减小面积的优化目标，constraints.rpt 中 max_area 违例不表示综合失败。

输出负载设为零还导致输出端口 min_capacitance 违例，三组分别为 9、17、33 个；这些条件必须在真实输出负载下重新检查。

本模块没有 LANE_NUM 参数，未进行参考 FP 报告中的 1/2/4/8 通道扩展实验；这里仅比较实际综合的三种整数位宽。


