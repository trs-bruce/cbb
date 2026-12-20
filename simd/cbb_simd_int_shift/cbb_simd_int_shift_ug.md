# CBB_SIMD_INT_SHIFT_UG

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

CBB_SIMD_INT_SHIFT 是一个可参数化配置的 SIMD 定点固定移位通用基础模块（Common Building Block, CBB）。所有并行通道统一按编译期固定的移位量（SHIFT_VAL）执行移位操作，移位类型由 2-bit 运行时输入 `shift_mode` 在逻辑左移（SLL）、逻辑右移（SRL）、算术右移（SRA）之间动态选择，非法编码输出全 0 安全态。

移位量不依赖输入数据，因此三条移位数据通路均为纯布线连接（零逻辑门），运行时模式选择仅引入每通道一个 4-to-1 MUX——单实例即可动态切换三种模式，无需为每种模式重复例化。

**应用场景：**

- **向量处理器 / SIMD 协处理器**：作为向量 ALU 流水线中的移位执行单元，按指令操作码运行时选择移位类型
- **深度学习加速器 (DLA/NPU)**：用于卷积神经网络中定点量化数据的对齐、缩放、Batch Normalization 的融合系数归一化
- **数字信号处理 (DSP)**：FFT 蝶形运算中的指数缩放、FIR 滤波器中的系数固定位对齐
- **图像/视频处理**：像素数据的位宽转换（如 YUV 转换）、色彩空间变换中的固定缩放
- **数据打包/解包**：多通道数据流的位域提取与低位截断拼接

**移位模式说明**（由运行时输入 `shift_mode` 选择）：

| 模式 | shift_mode | 操作 | 说明 |
|------|-----------|------|------|
| SLL | 2'd0 | `<<` | 逻辑左移：低位补 0，高位丢弃。适用于无符号数乘以 2^n |
| SRL | 2'd1 | `>>` | 逻辑右移：高位补 0，低位丢弃。适用于无符号数除以 2^n |
| SRA | 2'd2 | `>>>` | 算术右移：高位符号扩展（复制最高位），低位丢弃。适用于有符号数除以 2^n 并保持符号 |
| — | 2'd3 及其他 | — | 安全态：dout 全 0（防御性默认，覆盖保留编码） |

---

## 2. 规格说明

本 CBB 为纯组合逻辑（IEEE 1800-2012，工业级 R-Rules + G-Guidelines 编码），编译期固定移位量（布线移位）+ 运行时模式选择 MUX，目标工艺 12nm FinFET (tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c)。

### 2.0 规格汇总表

| DS 编号 | 类型 | 简述 |
|---------|:---:|------|
| DS.SIMD_SHIFT.INTF.001 | INTF | Packed SIMD 向量接口：shift_mode / din / dout，小端通道打包，无握手信号 |
| DS.SIMD_SHIFT.INTF.002 | INTF | 无时钟无复位纯组合接口：无 clk/rst_n 端口，dout 组合跟随 shift_mode 与 din |
| DS.SIMD_SHIFT.CFG.001 | CFG | 通道与位宽参数化：LANE_NUM / DATA_WIDTH / SHIFT_VAL 编译期可配置 |
| DS.SIMD_SHIFT.CFG.002 | CFG | 移位模式运行时选择：2-bit 输入 shift_mode=0/1/2 选 SLL/SRL/SRA；其他编码输出全 0 安全态 |
| DS.SIMD_SHIFT.CFG.003 | CFG | 移位量范围约束：SHIFT_VAL 严格约束于 0 ~ DATA_WIDTH-1；SHIFT_VAL=0 时数据通路退化为导线直连 |
| DS.SIMD_SHIFT.FUNC.001 | FUNC | SIMD 通道并行隔离：LANE_NUM 个通道独立移位，无跨通道依赖 |
| DS.SIMD_SHIFT.FUNC.002 | FUNC | 三种移位语义 + 安全默认：SLL 低位补 0 / SRL 高位补 0 / SRA 符号扩展（$signed 铸型）/ 保留编码全 0 |
| DS.SIMD_SHIFT.PERF.001 | PERF | 纯组合逻辑与零周期延迟：din→dout 单拍有效，仅布线移位 + 1 级模式 MUX 延迟 |

### 2.1 Packed SIMD 向量接口 — DS.SIMD_SHIFT.INTF.001

模块对外暴露一个 2-bit 模式控制与两条 packed 向量总线，数据向量均为小端（Little-Endian）通道打包，Lane 0 位于最低有效位（详细切片公式见第 5 节）：

- `shift_mode[1:0]`：运行时移位模式选择
- `din[LANE_NUM*DATA_WIDTH-1:0]`：输入数据向量
- `dout[LANE_NUM*DATA_WIDTH-1:0]`：输出结果向量

总线间无 valid/ready 等握手信号——dout 组合跟随 shift_mode 与 din，控制与数据的有效性对齐由使用者的流水线协议保证。

### 2.2 无时钟无复位纯组合接口 — DS.SIMD_SHIFT.INTF.002

模块本体不包含 `clk` 与 `rst_n` 端口。数据通路为纯组合逻辑，dout 的有效窗口与 shift_mode/din 的稳定窗口完全重合。若使用者需要对输出同步采样，应在 dout 下游自行连接寄存器（或直接采用交付的 wrapper 形态，见第 3/7 节）。

### 2.3 通道与位宽参数化 — DS.SIMD_SHIFT.CFG.001

| 参数 | 范围 | 默认值 | 说明 |
|------|------|--------|------|
| `LANE_NUM` | >= 1 | 4 | SIMD 并行通道数 |
| `DATA_WIDTH` | >= 1 | 16 | 每通道数据位宽 |
| `SHIFT_VAL` | 0 ~ DATA_WIDTH-1 | 2 | 固定移位量（编译期常量） |

三个参数均可在实例化时覆盖，总线位宽按 LANE_NUM × DATA_WIDTH 自动推导。典型配置为 4 通道 × 16-bit × 移位 2 位。

### 2.4 移位模式运行时选择 — DS.SIMD_SHIFT.CFG.002

移位模式由 2-bit 运行时输入 `shift_mode` 选择，每通道例化一个 4-to-1 模式 MUX：

| shift_mode | 功能 |
|:---:|------|
| 2'd0 | SLL：lane_din << SHIFT_VAL |
| 2'd1 | SRL：lane_din >> SHIFT_VAL |
| 2'd2 | SRA：$signed(lane_din) >>> SHIFT_VAL |
| 2'd3 及其他 | 输出全 0（防御性安全态，覆盖保留编码，替代原编译期 default 分支） |

三条移位数据通路在 Elaboration 阶段全部展开（每条均为零门布线移位），运行时仅由 MUX 选其一输出——单实例支持全部模式，无编译期参数固化，也无需多实例切换。

### 2.5 移位量范围约束 — DS.SIMD_SHIFT.CFG.003

移位量 SHIFT_VAL 被严格约束在 0 到 DATA_WIDTH-1 范围内，综合时为常量，不可运行时改变。当 SHIFT_VAL=0 时，SLL/SRL/SRA 三条数据通路均退化为导线直连（lane_sll=lane_srl=lane_sra=din），模式 0/1/2 下 dout=din；仅保留编码（2'd3）输出全 0。

### 2.6 SIMD 通道并行隔离 — DS.SIMD_SHIFT.FUNC.001

输入 `din` 视为 LANE_NUM 个独立通道的 packed 向量。每个通道的移位操作完全并行且隔离，不存在跨通道数据依赖；`shift_mode` 为全通道共享控制。综合工具将每通道切片映射为独立的布线移位数据通路 + 通道本地模式 MUX，无通道间争用或冲突。

### 2.7 三种移位语义 + 安全默认 — DS.SIMD_SHIFT.FUNC.002

| 模式 | 运算 | 补位规则 | 典型用途 |
|------|------|----------|----------|
| SLL | `din << SHIFT_VAL` | 低位补 0，高位丢弃 | 无符号数乘以 2^n |
| SRL | `din >> SHIFT_VAL` | 高位补 0，低位丢弃 | 无符号数除以 2^n |
| SRA | `$signed(din) >>> SHIFT_VAL` | 高位复制符号位（2 的补码语义） | 有符号数除以 2^n 并保持符号 |
| 保留编码 | — | 输出全 0 | 防御性安全态 |

SRA 通过 `$signed()` 铸型使 `>>>` 执行算术右移，对负数（MSB=1）进行符号扩展；正数行为与 SRL 一致。

### 2.8 纯组合逻辑与零延迟 — DS.SIMD_SHIFT.PERF.001

模块本体为纯组合逻辑设计。`din` 经布线移位（零逻辑级）与 1 级模式 MUX 到达 `dout`，零周期延迟，单拍有效。运行时架构引入的真实组合开销仅为一层 MUX 延迟（12nm 实测关键路径组合增量约 0.28 ns，见第 7 节）。wrapper 交付形态在 1 GHz 下 slack 充裕。

---

## 3. 设计分析

### 3.1 原理分析

在数字电路中，固定移位不需要任何逻辑门。对于左移 N 位，只需将输入信号的低 (W-N) 位直接连接到输出的高 (W-N) 位，输出低 N 位接地（0）。对于右移，则反向连接。这种"布线移位"（Wire-shift）的延迟仅来自线延迟，远小于逻辑门延迟。

与可变移位方案的对比：

| 对比维度 | 固定移位器 (INT_SHIFT，本设计) | 可变移位器 (INT_VAR_SHIFT) |
|----------|------|------|
| 移位量来源 | 编译期参数 SHIFT_VAL | 运行时端口 shift_amt |
| 硬件实现 | 固定连线移位（零面积） | 桶形移位器（对数 MUX 级联） |
| 面积 | 极小（仅布线） | 中等（MUX 树） |
| 延迟 | 极低（布线延迟） | 低（MUX 级联延迟） |
| 灵活性 | 低（固定移位量） | 高（每通道独立移位量） |

移位量不依赖输入数据的场景下，选定**布线移位 + 运行时模式 MUX**方案：三条移位通路仍为零门布线连接，模式切换仅需每通道一层 4-to-1 MUX，单实例支持全模式，兼顾面积效率与使用灵活性。若应用只需单一模式且追求极致面积，可回退使用编译期 generate-case 消除的旧形态（本模块历史版本）。

### 3.2 设计方案

**（1）运行时模式 MUX + 布线移位数据通路**：每通道展开三条零门移位通路，运行时由 2-bit 选择信号选通：

```verilog
generate
  for (lane_idx = 0; lane_idx < LANE_NUM; lane_idx = lane_idx + 1)
  begin : LANES_LOOP
    assign lane_din = din[lane_idx*DATA_WIDTH +: DATA_WIDTH];
    assign lane_sll = lane_din  << SHIFT_VAL;              // 布线移位，零门
    assign lane_srl = lane_din  >> SHIFT_VAL;              // 布线移位，零门
    assign lane_sra = $signed(lane_din) >>> SHIFT_VAL;     // 符号扩展移位

    assign dout[lane_idx*DATA_WIDTH +: DATA_WIDTH]
             = (shift_mode == SHIFT_MODE_SLL) ? lane_sll
             : (shift_mode == SHIFT_MODE_SRL) ? lane_srl
             : (shift_mode == SHIFT_MODE_SRA) ? lane_sra
             :                                  {DATA_WIDTH{1'b0}};  // 保留编码安全态
  end
endgenerate
```

**（2）SIMD 向量化切片**：使用 Verilog 的索引部分选择操作符 `[base +: width]` 实现干净的通道提取与分配：

```verilog
// 适用于 Lane i 的移位映射
dout[lane_idx*DATA_WIDTH +: DATA_WIDTH] =
  din[lane_idx*DATA_WIDTH +: DATA_WIDTH] << SHIFT_VAL;
```

此法可确保综合工具识别出并行的多通道数据路径，避免产生意外的循环依赖。

**（3）典型场景示例**：配置 SHIFT_VAL=2 时，驱动 `shift_mode=2'd0`（SLL），Lane 输入 0x0F0F 一次组合穿越输出 0x3C3C（低位补 0，高位丢弃）；同一拍改驱 `shift_mode=2'd2`（SRA），0x8000 输出 0xE000（符号扩展）——单实例动态切换，无需重配置。

**（4）竞争与风险规避**：

- **无亚稳态风险**：核心本体无时钟和复位，不存在亚稳态传播问题
- **无 X 态传播问题**：纯组合逻辑中 X 态会直接透传，但在实际硅片中均为确定 0/1 电平，仿真行为与硅片严格一致
- **模式切换毛刺**：shift_mode 变化会引起 dout 组合级毛刺，下游寄存器采样须保证 din 与 shift_mode 同拍稳定（或由使用者在控制侧寄存对齐）

---

## 4. 配置参数

| 参数 | 范围 | 默认值 | 说明 |
|------|------|--------|------|
| LANE_NUM | >= 1 | 4 | integer，SIMD 并行通道数 |
| DATA_WIDTH | >= 1 | 16 | integer，每个通道的数据位宽 (bit) |
| SHIFT_VAL | 0 ~ DATA_WIDTH-1 | 2 | integer，固定移位量。综合时为常量，不可运行时改变 |

移位模式不再是编译期参数，改由 2-bit 运行时输入端口 `shift_mode` 选择（见第 5 节）。

**配置示例：**

```verilog
// 示例 1：8 通道 32-bit 固定移位 4 位，运行时模式选择（用于无符号特征图放大/缩放）
CBB_SIMD_INT_SHIFT #(
  .LANE_NUM(8), .DATA_WIDTH(32), .SHIFT_VAL(4)
) u_fixed_shift (
  .shift_mode (op_mode),      // 2'd0=SLL / 2'd1=SRL / 2'd2=SRA / 2'd3=0
  .din        (din_vec),
  .dout       (dout_vec)
);

// 示例 2：4 通道 16-bit 固定移位 3 位，用于有符号数缩放（仅用作算术右移）
CBB_SIMD_INT_SHIFT #(
  .LANE_NUM(4), .DATA_WIDTH(16), .SHIFT_VAL(3)
) u_fixed_sra (
  .shift_mode (2'd2),          // 固定驱 SRA；或接上游译码输出
  .din        (din_vec),
  .dout       (dout_vec)
);
```

---

## 5. 接口

纯组合逻辑核心模块，无时钟与复位端口；下表"时钟域"列以 `-` 标注。

| 信号名 | 位宽 | 方向 | 时钟域 | 说明 |
|--------|------|:----:|:------:|------|
| `shift_mode` | 2 | I | - | 运行时移位模式选择：2'd0=SLL, 2'd1=SRL, 2'd2=SRA, 其他=输出全 0 |
| `din` | LANE_NUM × DATA_WIDTH | I | - | 输入 packed SIMD 数据向量，Lane 0 位于 LSB |
| `dout` | LANE_NUM × DATA_WIDTH | O | - | 输出 packed SIMD 移位结果向量，组合跟随 shift_mode 与 din |

**Packed 向量布局**（小端打包，Lane 0 位于最低有效位 LSB）：

```
din[LANE_NUM*DATA_WIDTH-1:0]
  Lane 0: din[0*DATA_WIDTH +: DATA_WIDTH]
  Lane 1: din[1*DATA_WIDTH +: DATA_WIDTH]
  ...
  Lane N-1: din[(N-1)*DATA_WIDTH +: DATA_WIDTH]
```

---

## 6. 时序图

由于模块为组合逻辑，dout 跟随 shift_mode 与 din 变化，中间仅存在综合工具报告的组合路径延迟（Tpd）：


     
  ![图片描述](figures/cbb_simd_int_var_shift.png)

  (纯组合逻辑，无时钟/使能，输出与控制/输入同拍有效)


- **同拍有效**：shift_mode 与 din 稳定后，经布线移位 + 模式 MUX（组合延迟 Tpd），dout 立即稳定
- **模式切换**：shift_mode 变化时 dout 组合跟随，无毛刺防护；下游若为寄存器采样，须保证 mode 与 din 同拍稳定
- **无流水线气泡**：外部逻辑可每拍送入新数据，输出端在同拍周期内获得对应结果
- **注意**：由于核心模块本身不含寄存器，外部若需同步采样，应在 dout 后端连接寄存器

---

## 7. PPA

综合环境：Synopsys Design Compiler W-2024.09-SP3，目标工艺库 tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c.db（12nm FinFET，0.9V，125°C worst-case，ssgnp0p9v125c），综合命令 compile_ultra，输出负载 0.005 pf。

### 7.1 配置 A：典型配置 + Wrapper（LANE_NUM=4, DATA_WIDTH=16, SHIFT_VAL=2；运行时 shift_mode 端口随 din 一同打拍，输入/输出两级寄存器，1 GHz 真实时钟）

**参数设置：**

| 参数 | 值 | 说明 |
|------|-----|------|
| LANE_NUM | 4 | SIMD 通道数 |
| DATA_WIDTH | 16 | 每通道数据位宽 |
| SHIFT_VAL | 2 | 固定移位量 |

**PPA 数据（2026-09-15 实测，运行时模式架构）：**

| 项目 | 值 |
|----------|--------|
| 频率 | 1000 MHz (clk -period 1.0，关键路径 dout_reg→dout 0.05 ns，slack 0.65 ns MET) |
| 面积 | 145.84 um^2（组合 20.04 + 时序 125.80；203 个标准单元 = 时序 130 + 组合 73） |
| 功耗 | 452.32 uW 动态 + 873.19 nW 泄漏 |

关键路径：dout_reg → dout（寄存器到输出端口）。I/O 约束：input max 0.3 / min 0.1 ns，output max 0.3 / min 0.1 ns。

### 7.2 与旧编译期模式架构的开销对照

运行时 `shift_mode` 改造（2026-09-15）相对旧编译期 SHIFT_MODE 参数固化架构（2026-09-08 wrapper 实测）的增量：

| 项目 | 旧架构（参数固化单模式） | 新架构（运行时模式 MUX） | 增量去向 |
|------|------|------|------|
| Wrapper 总面积 | 109.30 um^2 | 145.84 um^2 | +36.54：3 条移位通路并存 + 每通道 4-to-1 MUX |
| 标准单元总数 | 121 | 203 | +82：组合 9→73（MUX 树），时序 112→130（mode 寄存器并入流水） |
| 动态功耗 | 385.38 uW | 452.32 uW | +17%：MUX 与三路数据通路翻转 |
| 模式切换能力 | 需 3~5 个实例分载模式 | **单实例动态切换** | — |

*注：旧架构 109.30 um^2 为历史实测存档（当时 TB 以 5 实例覆盖各模式）；新架构以单实例换约 33% 面积，换取运行时无限次模式切换与实例数收敛。*

### 7.3 与可变移位器对比

| 对比项 | 可变移位器 (var_shift) | 本模块 (fixed_shift) | 优化比例 |
|--------|----------------------|---------------------|----------|
| Wrapper 总面积 | 304.59 um^2 | 145.84 um^2 | ~52% 节省 |
| 标准单元总数 | 1027 | 203 | ~80% 节省 |
| 动态功耗 | 553.96 uW | 452.32 uW | ~18% 节省 |
| 灵活性 | 高（每通道独立移位量） | 中（固定移位量，运行时模式） | — |

*注：以上对比为两模块同为运行时模式架构、典型配置（4×16-bit wrapper）的 2026-09-15 DC 实测值。*

### 7.4 时序说明

- **组合核心**（CBB_SIMD_INT_SHIFT 本体）：输入/输出均为非寄存信号。内部逻辑深度为布线移位（零门）+ 1 级模式 MUX 选择；1 GHz wrapper 形态下核心路径裕度充裕（slack 0.65 ns MET）。使用者直接嵌入时，外部可容纳的组合逻辑深度接近整条流水级预算。
- **Wrapper 交付形态**：din 与 shift_mode 打入第一级寄存器 → 组合移位 + MUX → dout 打入第二级寄存器，延迟 2 拍；1 GHz 下关键路径为 dout_reg→dout 输出路径（0.05 ns，slack 0.65 ns MET）。
- **注意**：核心模块本身不含寄存器，外部若需同步采样，应在 dout 后端连接寄存器（或直接选用 wrapper 形态）。

---

## 附录 A: 文件清单

| 文件 | 路径 | 说明 |
|------|------|------|
| cbb_simd_int_shift.v | RTL/ | 固定移位 RTL 源码（运行时 shift_mode） |
| CBB_SIMD_INT_SHIFT_WRAPPER.v | RTL/ | 综合 Wrapper（输入/输出寄存器打拍，mode 随数据打拍，1 GHz 时序收敛用） |
| cbb_simd_int_shift_tb.v | TB/ | Testbench 验证环境 |
| cbb_simd_int_shift_rtl.f | ./ | RTL 源文件清单（DC 综合 / Lint 用） |
| cbb_simd_int_shift_tb.f | ./ | RTL+TB 文件清单（VCS 仿真用） |
| cbb_simd_int_shift_synth.tcl | ./ | DC 综合脚本 |
| cbb_simd_int_shift_synth.sh | ./ | DC 综合运行脚本 |
| cbb_simd_int_shift_lint.sh | ./ | SpyGlass Lint 检查脚本 |
| cbb_simd_int_shift_sim.sh | ./ | VCS 仿真脚本 |

---

## 附录 B: 修订历史

| 版本 | 日期 | 作者 | 变更说明 |
|------|------|------|----------|
| v2.0 | 2026-09-15 | CBB Team | 对接运行时模式改造：SHIFT_MODE 由编译期参数改为 2-bit 输入端口 shift_mode（CFG.002/INTF.001 语义重写、接口表增行、generate-case 消除改为运行时 MUX 描述、2'd3 保留编码安全态）；PPA 更新为 2026-09-15 运行时架构 wrapper 实测（145.84 um² / 203 单元 / 452.32 uW，附与旧编译期架构对照）；时序图补充模式切换行为；与 var_shift 对比表同步重测数据 |
| v1.4 | 2026-09-11 | CBB Team | DS 编号按 INTF/CFG/FUNC/PERF 重分类（4→8 条，编译期模式架构） |
| v1.3 | 2026-09-11 | CBB Team | 按公司 UG 模板重排版式（内容无实质变更） |
| v1.2 | 2026-09-08 | CBB Team | PPA 章节更新为 Wrapper 综合实测数据（编译期模式架构） |
| v1.1 | 2026-09-02 | CBB Team | 重构文档结构，补充规格与时序分析，更新 PPA 实测数据 |
| v1.0 | 2026-09-01 | CBB Team | 初始版本发布 |

