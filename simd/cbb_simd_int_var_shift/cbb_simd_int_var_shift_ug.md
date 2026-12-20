# CBB_SIMD_INT_VAR_SHIFT_UG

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

### 1.1 核心功能

CBB_SIMD_INT_VAR_SHIFT 是一个可参数化配置的 SIMD（Single Instruction Multiple Data）定点可变移位器通用基础模块（Common Building Block, CBB）。它将 LANE_NUM 个并行通道的 packed 数据向量，按每通道独立的运行时移位量 `shift_amt` 进行移位；移位类型由 2-bit 运行时输入 `shift_mode` 在逻辑左移（SLL）、逻辑右移（SRL）、算术右移（SRA）之间动态选择，非法编码输出全 0 安全态。硬件上每通道综合为一套对数桶形移位器（三方向并存 + 模式 MUX），支持每通道在同一周期内执行互不相同的移位操作并随时切换模式。

### 1.2 解决的工程问题

- **每通道独立动态移位**：向量执行单元中各数据通道常常需要各自不同的移位量（如逐通道量化系数），本模块以单周期组合逻辑完成全部通道的独立移位，无需软件逐通道循环
- **运行时模式切换**：SLL/SRL/SRA 由 `shift_mode` 输入实时选择，单实例按指令操作码换向，消除多模式重复例化的面积成倍增长
- **纯组合零周期延迟嵌入**：核心无时钟无寄存器，可作为流水线级间组合单元直接嵌入任意深度流水线

### 1.3 应用场景

- **向量处理器 / SIMD 协处理器**：作为向量 ALU 流水线中的移位执行单元，支持每通道独立移位量 + 运行时移位类型
- **深度学习加速器 (DLA/NPU)**：用于卷积神经网络中的逐通道动态量化、非均匀缩放等操作
- **数字信号处理 (DSP)**：自适应滤波器中每通道独立增益调整、动态范围缩放
- **图像/视频处理**：逐像素通道的动态位宽调整、HDR 到 SDR 的动态映射
- **数据解包/重排**：变长数据流的位域提取，每通道独立移位量

---

## 2. 规格说明

本 CBB 为纯组合逻辑（IEEE 1800-2012，工业级 R-Rules + G-Guidelines 编码），运行时 shift_mode 选择 + 每通道对数桶形移位器，目标工艺 12nm FinFET (tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c)。

### 2.0 规格汇总表

| DS 编号 | 类型 | 简述 |
|---------|:---:|------|
| `DS.VAR_SHIFT.INTF.001` | INTF | Packed SIMD 向量接口：shift_mode / din / shift_amt / dout，小端通道打包，无握手信号 |
| `DS.VAR_SHIFT.INTF.002` | INTF | 无时钟无复位纯组合接口：无 clk/rst_n 端口，dout 组合跟随 shift_mode、din 与 shift_amt |
| `DS.VAR_SHIFT.CFG.001` | CFG | 通道与位宽参数化：LANE_NUM / DATA_WIDTH / AMT_WIDTH 编译期可配置，shift_amt 总线 = LANE_NUM × AMT_WIDTH |
| `DS.VAR_SHIFT.CFG.002` | CFG | 移位模式运行时选择：2-bit 输入 shift_mode=0/1/2 选 SLL/SRL/SRA；其他编码输出全 0 安全态 |
| `DS.VAR_SHIFT.CFG.003` | CFG | 移位量范围约束：每通道移位量有效范围 0 ~ 2^AMT_WIDTH-1，建议 AMT_WIDTH = ceil(log2(DATA_WIDTH)) |
| `DS.VAR_SHIFT.FUNC.001` | FUNC | 每通道独立可变移位：per-lane 桶形移位器并行隔离，通道间无数据依赖 |
| `DS.VAR_SHIFT.FUNC.002` | FUNC | 三种移位语义 + 安全默认：SLL 低位补 0 / SRL 高位补 0 / SRA 符号扩展（$signed 铸型）/ 保留编码全 0 |
| `DS.VAR_SHIFT.FUNC.003` | FUNC | 超界移位安全行为：shift_amt ≥ DATA_WIDTH 时输出全 0（SLL/SRL）或全 0/全 1（SRA，依符号位） |
| `DS.VAR_SHIFT.PERF.001` | PERF | 零周期延迟纯组合路径：din/shift_amt→dout 单周期有效；典型配置组合延迟 0.48 ns（12nm 实测） |

### 2.1 Packed SIMD 向量接口 — DS.VAR_SHIFT.INTF.001

模块对外暴露一个 2-bit 模式控制与三条 packed 向量总线，数据总线均为小端（Little-Endian）通道打包，Lane 0 位于最低有效位：

- `shift_mode[1:0]`：运行时移位模式选择（全通道共享）
- `din[LANE_NUM*DATA_WIDTH-1:0]`：输入数据向量
- `shift_amt[LANE_NUM*AMT_WIDTH-1:0]`：输入移位量向量
- `dout[LANE_NUM*DATA_WIDTH-1:0]`：输出结果向量

各通道切片通过 `[lane*WIDTH +: WIDTH]` 索引部分选择访问，切片公式见第 5 节。总线间无 valid/ready 等握手信号——dout 组合跟随 shift_mode/din/shift_amt，数据有效性由使用者的流水线协议保证。

### 2.2 无时钟无复位纯组合接口 — DS.VAR_SHIFT.INTF.002

模块本体不包含 `clk` 与 `rst_n` 端口。数据通路为纯组合逻辑，dout 的有效窗口与控制/输入的稳定窗口完全重合。若使用者需要对输出同步采样，应在 dout 下游自行连接寄存器（或直接采用交付的 wrapper 形态，见第 3/7 节）。

### 2.3 通道与位宽参数化 — DS.VAR_SHIFT.CFG.001

| 参数 | 范围 | 默认值 | 说明 |
|------|------|--------|------|
| `LANE_NUM` | >= 1 | 4 | SIMD 并行通道数 |
| `DATA_WIDTH` | >= 1 | 16 | 每通道数据位宽 |
| `AMT_WIDTH` | >= 1（建议 ceil(log2(DATA_WIDTH))） | 4 | 每通道移位量位宽 |

三个参数均可在实例化时覆盖，总线位宽按 LANE_NUM × DATA_WIDTH / LANE_NUM × AMT_WIDTH 自动推导。典型配置为 4 通道 × 16-bit × 4-bit 移位量。

### 2.4 移位模式运行时选择 — DS.VAR_SHIFT.CFG.002

移位模式由 2-bit 运行时输入 `shift_mode` 选择，每通道例化一个 4-to-1 模式 MUX：

| shift_mode | 功能 |
|:---:|------|
| 2'd0 | SLL：lane_din << lane_amt |
| 2'd1 | SRL：lane_din >> lane_amt |
| 2'd2 | SRA：$signed(lane_din) >>> lane_amt |
| 2'd3 及其他 | 输出全 0（防御性安全态，覆盖保留编码） |

三条桶形移位通路在 Elaboration 阶段全部展开，运行时仅由 MUX 选其一输出——单实例支持全部模式，无编译期参数固化，也无需多实例切换。

### 2.5 移位量范围约束 — DS.VAR_SHIFT.CFG.003

每通道移位量由 AMT_WIDTH 位表示，有效范围为 0 到 2^AMT_WIDTH-1（AMT_WIDTH=4 时为 0~15）。AMT_WIDTH 建议配置为 ceil(log2(DATA_WIDTH)) 以覆盖满量程（DATA_WIDTH=16 时 AMT_WIDTH=4）。AMT_WIDTH 过小则最大移位量受限；过大则桶形移位器级数冗余，面积浪费。

### 2.6 每通道独立可变移位 — DS.VAR_SHIFT.FUNC.001

输入 `shift_amt` 视为 LANE_NUM 个独立通道的 packed 向量。每个通道使用各自的 AMT_WIDTH 位移位量切片独立驱动其桶形移位器，通道间完全并行且隔离，不存在跨通道数据依赖；`shift_mode` 为全通道共享控制。综合网表映射为 LANE_NUM 个并行桶形移位器 + 通道本地模式 MUX。

### 2.7 三种移位语义 + 安全默认 — DS.VAR_SHIFT.FUNC.002

| 模式 | 运算 | 补位规则 | 典型用途 |
|------|------|----------|----------|
| SLL | `din << shift_amt` | 低位补 0，高位丢弃 | 无符号数乘以 2^n |
| SRL | `din >> shift_amt` | 高位补 0，低位丢弃 | 无符号数除以 2^n |
| SRA | `$signed(din) >>> shift_amt` | 高位复制符号位（2 的补码语义） | 有符号数除以 2^n 并保持符号 |
| 保留编码 | — | 输出全 0 | 防御性安全态 |

SRA 通过 `$signed()` 铸型使 `>>>` 执行算术右移，对负数（MSB=1）进行符号扩展；正数行为与 SRL 一致。

### 2.8 超界移位安全行为 — DS.VAR_SHIFT.FUNC.003

当某通道 shift_amt ≥ DATA_WIDTH 时（AMT_WIDTH > log2(DATA_WIDTH) 的配置下可能出现），由 Verilog 移位运算符语义保证安全结果：

- SLL / SRL：输出全 0
- SRA：输出全 0（正数，MSB=0）或全 1（负数，MSB=1）

不存在 X 态传播或未定义行为。

### 2.9 零周期延迟纯组合路径 — DS.VAR_SHIFT.PERF.001

din/shift_amt 到 dout 为单周期组合路径，无流水线寄存器；运行时架构在桶形移位器后叠加 1 级模式 MUX。典型配置关键路径延迟 0.48 ns（12nm DC 实测，含 0.30 ns 输入外部延迟，详见第 7 节），dout 与控制/输入同拍有效，无流水线气泡。

---

## 3. 设计分析

### 3.1 原理分析

#### 3.1.1 可变移位器的主流实现架构对比

| 实现架构 | 原理 | 面积 | 延迟 | 复杂度 | 适用性 |
|----------|------|------|------|--------|--------|
| 对数桶形移位器（Logarithmic Barrel Shifter） | 按 2 的幂分级：第 k 级在 amt[k]=1 时整体移位 2^k 位，AMT_WIDTH 级 2:1 MUX 级联 | 中 | 低（log 级 MUX） | 低 | 通用，主流选择 |
| 一次性 2^AMT_WIDTH:1 大 MUX | 移位量全译码后一次选择 | 高（大 MUX 扇入） | 中 | 低 | 移位量位宽小（≤3） |
| 移位器 + 前导零计数组合 | 先规格化再移位 | 高 | 高 | 高 | 浮点/规格化专用 |
| 串行单步移位 | 每周期移 1 位，AMT_WIDTH 周期完成 | 极小 | 高（多周期） | 低 | 非单周期场合 |

**选定架构**：对数桶形移位器。其数学原理为任意移位量 amt 可唯一分解为 amt = Σ 2^k·amt[k]，因此按位分级、逐级累加移位即可用 AMT_WIDTH 级 2:1 MUX 覆盖 0 ~ 2^AMT_WIDTH-1 全部移位量，延迟仅 log2(DATA_WIDTH) 级 MUX，面积随 AMT_WIDTH 线性增长而非指数增长，是面积/延迟/复杂度的最优折中。

#### 3.1.2 运行时模式 MUX 与编译期模式固化的取舍

| 维度 | 编译期 SHIFT_MODE 参数（旧） | 运行时 shift_mode 输入（本设计） |
|------|------|------|
| 硬件 | 每实例仅一条移位通路，零模式逻辑 | 三通路并存 + 每通道 4-to-1 MUX |
| 多模式 | 需例化 3~5 个实例 | **单实例动态切换** |
| 面积（单模式应用） | 更小 | +MUX 与冗余通路 |
| 非法模式防护 | 编译期 default 绑 0（静态） | MUX 默认侧输出全 0（运行时可观测） |

应用侧模式按需切换（如 ALU 译码输出直接驱动）时，单实例收益远超 MUX 开销；本版本选定**运行时模式 MUX** 方案。

#### 3.1.3 SIMD 向量化切片

使用 Verilog-2001 索引部分选择 `[base +: width]` 实现通道数据与移位量的双总线切片提取：

```verilog
assign lane_sll = lane_din << lane_amt;   // 通路并行生成，MUX 选通输出
```

- **优势**: 语法简洁，综合工具可直接映射为并行数据通路
- **通道隔离**: 各通道移位完全独立，无跨通道数据依赖

#### 3.1.4 与固定移位器对比

| 对比维度 | 固定移位器 (INT_SHIFT) | 可变移位器 (INT_VAR_SHIFT) |
|----------|----------------------|--------------------------|
| 移位量来源 | 编译期参数 SHIFT_VAL | 运行时端口 shift_amt（每通道独立） |
| 硬件实现 | 布线移位 + 模式 MUX | 桶形移位器（对数 MUX 级联）+ 模式 MUX |
| 面积 | 小（MUX 选通零门通路） | 中（MUX 树） |
| 延迟 | 极低（1 级 MUX） | 低（log 级 MUX + 模式 MUX） |
| 灵活性 | 中（固定移位量，运行时模式） | 高（每通道独立移位量 + 运行时模式） |

### 3.2 设计方案

#### 3.2.1 微架构框图

```
                     ┌──────────────────────────────────────────────────────────┐
                     │                 CBB_SIMD_INT_VAR_SHIFT                  │
                     │                                                         │
  din[63:0]  ──────► │  Lane 0: din[15:0], amt[3:0] ──►[ Barrel Shifter ]─┐   │
  amt[15:0]  ──────► │                              ──►[  SLL/SRL/SRA   ]─┤4:1 MUX──► dout[15:0]
  shift_mode ───────►│  Lane 1: din[31:16], amt[7:4] ─►[   ×3 通路        ]┘   │    │
                     │                       ...                                │
                     │  Lane 3: din[63:48], amt[15:12]─►  (mode==3 ⇒ 全 0)  ────┘
                     └──────────────────────────────────────────────────────────┘
```

#### 3.2.2 实现步骤

1. **参数推导**：由 LANE_NUM / DATA_WIDTH / AMT_WIDTH 计算总线总位宽 TOTAL_DATA_WIDTH = LANE_NUM×DATA_WIDTH、TOTAL_AMT_WIDTH = LANE_NUM×AMT_WIDTH
2. **通道循环展开**：generate-for 逐 lane 生成三条桶形移位通路，切片索引 `[lane_idx*WIDTH +: WIDTH]`
3. **逐通道移位**：每 lane 执行 `din 切片 <移位运算符> shift_amt 切片`，SRA 通路附加 `$signed()` 铸型
4. **运行时选通**：按共享输入 `shift_mode` 做 4-to-1 选择（SLL/SRL/SRA/全 0 安全默认）
5. **结果拼接**：各 lane 结果按位偏移写回 dout 对应切片

#### 3.2.3 桶形移位器分级原理（典型配置：DATA_WIDTH=16, AMT_WIDTH=4）

```
shift_amt[0]=1 → 第 0 级移 1 位    ┐
shift_amt[1]=1 → 第 1 级移 2 位    │  累计移位量 =
shift_amt[2]=1 → 第 2 级移 4 位    │  Σ 2^k · shift_amt[k]
shift_amt[3]=1 → 第 3 级移 8 位    ┘  (0 ~ 15 全覆盖)

示例: amt=13 = 8+4+1 → 第 0/2/3 级生效，一次组合穿越完成 13 位移位
```

每级 MUX 在控制位为 1 时将本级数据移过 2^k 位置（补位规则依通路方向），否则直通。4 级级联即覆盖全部 16 种移位量。

#### 3.2.4 典型场景走查（SRA 符号扩展 + 模式切换）

以 Lane1 输入 din=0x8000（负数）、shift_amt=2 为例：

1. 驱动 `shift_mode=2'd2`，Lane1 数据切片提取 0x8000，移位量切片提取 2
2. SRA 通路将数据 `$signed` 铸型为 16 位有符号数（值 -32768）
3. 算术右移 2 位：高位复制符号位 1，得 0xE000（值 -8192）；模式 MUX 选通 SRA 通路写回 dout[31:16]
4. 同拍改驱 `shift_mode=2'd1`（SRL），同一切换输入输出 0x2000——单实例换向，无重配置

边界走查：shift_amt=0 时桶形移位各级直通，三通路输出均=din；shift_amt=15 时 SRA 仅保留符号位（0xFFFF/0x0000）、SRL=0x0001、SLL=0x8000；`shift_mode=2'd3` 任一 lane 输出强制 0x0000。

---

## 4. 配置参数

| 参数 | 范围 | 默认值 | 说明 |
|------|------|--------|------|
| `LANE_NUM` | [1:64] | 4 | SIMD 并行通道数 |
| `DATA_WIDTH` | [1:64] | 16 | 每通道数据位宽 (bit) |
| `AMT_WIDTH` | [1:6] | 4 | 每通道移位量位宽 (bit)，建议 ceil(log2(DATA_WIDTH))；决定移位量范围 0 ~ 2^AMT_WIDTH-1 |

移位模式不再是编译期参数，改由 2-bit 运行时输入端口 `shift_mode` 选择（见第 5 节）。

**配置示例：**

```verilog
// 8 通道 32-bit 可变移位（每通道 5-bit 移位量），运行时模式选择
CBB_SIMD_INT_VAR_SHIFT #(
  .LANE_NUM(8), .DATA_WIDTH(32), .AMT_WIDTH(5)
) u_var_shift (
  .shift_mode (op_mode),      // 2'd0=SLL / 2'd1=SRL / 2'd2=SRA / 2'd3=0
  .din        (din_vec),
  .shift_amt  (amt_vec),
  .dout       (dout_vec)
);

// 4 通道 16-bit 可变移位（每通道 4-bit 移位量），固定用作算术右移
CBB_SIMD_INT_VAR_SHIFT #(
  .LANE_NUM(4), .DATA_WIDTH(16), .AMT_WIDTH(4)
) u_var_sra (
  .shift_mode (2'd2),          // 固定驱 SRA；或接上游译码输出
  .din        (din_vec),
  .shift_amt  (amt_vec),
  .dout       (dout_vec)
);
```

---

## 5. 接口

纯组合逻辑核心模块，无时钟域与复位端口；下表"时钟域"列以 `-` 标注。

| 信号名 | 位宽 | 方向 | 时钟域 | 说明 |
|--------|------|:----:|:------:|------|
| `shift_mode` | 2 | I | - | 运行时移位模式选择：2'd0=SLL, 2'd1=SRL, 2'd2=SRA, 其他=输出全 0（全通道共享） |
| `din` | LANE_NUM*DATA_WIDTH | I | - | 输入 packed SIMD 数据向量，Lane 0 位于 LSB |
| `shift_amt` | LANE_NUM*AMT_WIDTH | I | - | 输入 packed 移位量向量，Lane i 的移位量控制 Lane i 的桶形移位器 |
| `dout` | LANE_NUM*DATA_WIDTH | O | - | 输出 packed SIMD 移位结果向量，组合跟随 shift_mode、din 与 shift_amt |

**Packed 向量布局**:

```
din[LANE_NUM*DATA_WIDTH-1:0]
  Lane 0: din[0*DATA_WIDTH +: DATA_WIDTH]
  Lane 1: din[1*DATA_WIDTH +: DATA_WIDTH]
  ...

shift_amt[LANE_NUM*AMT_WIDTH-1:0]
  Lane 0: shift_amt[0*AMT_WIDTH +: AMT_WIDTH]
  Lane 1: shift_amt[1*AMT_WIDTH +: AMT_WIDTH]
  ...
```

---

## 6. 时序图

纯组合逻辑，dout 组合跟随 shift_mode、din 与 shift_amt 变化，中间仅存在综合报告的组合路径延迟（Tpd ≈ 0.48 ns @12nm 典型配置）：


 ![图片描述](figures/cbb_simd_int_var_shift.png)
 
  (无时钟/使能，输出与控制/输入同拍有效)


关键时序行为：

- **同拍有效**：shift_mode/din/shift_amt 稳定后，经桶形移位器 + 模式 MUX 组合传播延迟 Tpd，dout 立即稳定
- **mode/amt 中途切换**：任一控制/输入变化时 dout 组合跟随变化，无毛刺防护逻辑；若下游有寄存器采样，应确保三者同拍稳定后再采样
- **零移位透传**：shift_amt=0 时三通路均输出 din（mode=0/1/2 下 dout=din）
- **无流水线气泡**：外部逻辑可每拍送入新数据，输出端在同拍周期内获得对应结果
- **注意**：核心模块不含寄存器，外部若需同步采样，应在 dout 后端连接寄存器

---

## 7. PPA

综合环境：Synopsys Design Compiler W-2024.09-SP3，目标工艺库 tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c.db（12nm FinFET，0.9V，125°C worst-case，ssgnp0p9v125c），综合命令 compile_ultra，输出负载 0.005 pf。当前交付形态的综合顶层为 CBB_SIMD_INT_VAR_SHIFT_WRAPPER（输入/输出寄存器打拍 + 纯组合移位核心，1 GHz 真实时钟，I/O 延迟 input max 0.3 / min 0.1 ns、output max 0.3 / min 0.1 ns；shift_mode 随 din/shift_amt 一同打拍）。

### 7.1 配置 A：典型配置（LANE_NUM=4, DATA_WIDTH=16, AMT_WIDTH=4，运行时模式）

**参数设置：**

| 参数 | 值 | 说明 |
|------|-----|------|
| LANE_NUM | 4 | SIMD 通道数 |
| DATA_WIDTH | 16 | 每通道数据位宽 |
| AMT_WIDTH | 4 | 每通道移位量位宽 |

**PPA 数据（Wrapper 级，2026-09-15 实测，运行时模式架构）：**

| 项目 | 值 |
|----------|--------|
| 频率 | 1000 MHz (clk -period 1.0，关键路径 dout_reg→dout 0.05 ns，slack 0.65 ns MET) |
| 面积 | 304.59 um^2（组合 163.31 + 时序 141.28；1027 个标准单元 = 时序 146 + 组合 881） |
| 功耗 | 553.96 uW 动态 + 1.674 uW 泄漏 |

**与旧编译期模式架构的开销对照（同配置 wrapper）：**

| 项目 | 旧：参数固化单模式 | 新：运行时模式 MUX | 增量去向 |
|------|------|------|------|
| 面积 | 204.04 um^2 | 304.59 um^2 | +100.55：三方向桶形移位通路并存 + 模式 MUX（组合 64.70→163.31） |
| 单元数 | 488 | 1027 | +539 组合单元；时序 144→146（mode 寄存器） |
| 动态功耗 | 514.73 uW | 553.96 uW | +7.6%：冗余通路翻转 |
| 模式切换 | 需 3~5 实例 | **单实例动态切换** | — |

### 7.2 配置 B：最小配置（LANE_NUM=1, DATA_WIDTH=16, AMT_WIDTH=4）

**参数设置：**

| 参数 | 值 | 说明 |
|------|-----|------|
| LANE_NUM | 1 | 单通道 |
| DATA_WIDTH | 16 | 每通道数据位宽 |
| AMT_WIDTH | 4 | 每通道移位量位宽 |

**PPA 数据（工程估算）：**

| 项目 | 值 |
|----------|--------|
| 频率 | 1000 MHz（关键路径与典型配置相同） |
| 面积 | 组合约为典型配置的 1/4（约 41 um^2）+ 时序约 35 um^2，合计约 76 um^2 |
| 功耗 | 约为典型配置的 1/4 |

适用于标量移位或面积敏感场合。

### 7.3 配置 C：最大配置（LANE_NUM=8, DATA_WIDTH=32, AMT_WIDTH=5）

**参数设置：**

| 参数 | 值 | 说明 |
|------|-----|------|
| LANE_NUM | 8 | SIMD 通道数 |
| DATA_WIDTH | 32 | 每通道数据位宽 |
| AMT_WIDTH | 5 | 每通道移位量位宽 |

**PPA 数据（工程估算）：**

| 项目 | 值 |
|----------|--------|
| 频率 | 1000 MHz（组合深度 +1 级 MUX，打拍后裕度仍充裕） |
| 面积 | 组合约为典型配置的 8~9 倍（约 1300 um^2 量级）；寄存器 322 bit，时序同步增长 |
| 功耗 | 按通量比例增加（数据通量 4 倍于典型配置） |

适用于高吞吐向量处理场合。

*注：7.2/7.3 为基于典型配置实测数据的工程估算，供选型参考；签核数据以 7.1 实测值为准。*

### 7.4 时序说明

综合交付形态为 wrapper（输入/输出寄存器打拍，2 级流水），系统级时序要点：

- **内部组合深度**：每通道 4 级 2:1 桶形移位 MUX 级联（AMT_WIDTH=4 时）+ 1 级模式 MUX + 缓冲；单独综合关键路径实测 0.48 ns（含 0.30 ns 输入外部延迟，净组合延迟约 0.18 ns）
- **Wrapper 级流水**：shift_mode/din/shift_amt 打入第一级寄存器 → 组合移位 + 模式选通 → dout 打入第二级寄存器，延迟 2 拍；1 GHz 下关键路径为 dout_reg→dout 输出路径（0.05 ns，slack 0.65 ns MET）
- **外部组合路径裕量**：若使用者不使用 wrapper 而将纯组合核心直接嵌入系统，在目标频率 f 下需满足：前后级组合延迟之和 ≤ 1/f − 0.48 ns
- **多通道等延迟**：各通道结构相同，通道间延迟偏差仅来自布线差异，无系统性偏斜

---

## 附录 A: 文件清单

| 文件 | 路径 | 说明 |
|------|------|------|
| cbb_simd_int_var_shift.v | RTL/ | 可变移位 RTL（运行时 shift_mode） |
| CBB_SIMD_INT_VAR_SHIFT_WRAPPER.v | RTL/ | 综合 Wrapper（输入/输出寄存器打拍，mode 随数据打拍，1 GHz 时序收敛用） |
| cbb_simd_int_var_shift_tb.v | TB/ | 可变移位 Testbench |
| cbb_simd_int_var_shift_rtl.f | ./ | RTL 源文件清单（DC 综合 / Lint 用） |
| cbb_simd_int_var_shift_tb.f | ./ | RTL+TB 文件清单（VCS 仿真用） |
| cbb_simd_int_var_shift_synth.tcl | ./ | DC 综合脚本 |
| cbb_simd_int_var_shift_synth.sh | ./ | DC 综合运行脚本 |
| cbb_simd_int_var_shift_lint.sh | ./ | SpyGlass Lint 脚本 |
| cbb_simd_int_var_shift_sim.sh | ./ | VCS 仿真脚本 |
| cbb_simd_int_var_shift_VR.md | doc/ | 验证报告（追溯本文档 DS 条目） |

---

## 附录 B: 修订历史

| 版本 | 日期 | 作者 | 变更说明 |
|------|------|------|----------|
| v3.0 | 2026-09-15 | CBB Team | 对接运行时模式改造：SHIFT_MODE 由编译期参数改为 2-bit 输入端口 shift_mode（CFG.002/INTF.001 语义重写、接口表增行、generate-case 消除改为运行时 MUX 选通描述、2'd3 保留编码安全态并入 FUNC.002）；AMT_WIDTH 保持显式每通道参数（SHIFT_AMT_BUS_WIDTH 派生实验已回退）；PPA 更新为 2026-09-15 运行时架构 wrapper 实测（304.59 um² / 1027 单元 / 553.96 uW，附与旧架构对照）；时序图/走查补充模式切换场景 |
| v2.2 | 2026-09-11 | CBB Team | 按公司 UG 模板重排版式（内容无实质变更） |
| v2.1 | 2026-09-08 | CBB Team | PPA 章节更新为 Wrapper 综合实测数据（2026-09-08 编译期模式架构） |
| v2.0 | 2026-09-04 | CBB Team | 按 UG 文档规范重构（DS 四类编号、汇总表、设计分析两段式） |
| v1.2 | 2026-09-04 | CBB Team | 补充 DS 规格条目、非法模式安全分支说明 |
| v1.1 | 2026-09-02 | CBB Team | 更新 PPA 实测数据，补充脚本环境配置 |
| v1.0 | 2026-09-01 | CBB Team | 初始版本 |
