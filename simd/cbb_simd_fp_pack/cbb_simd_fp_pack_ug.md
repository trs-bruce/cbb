# CBB_SIMD_FP_PACK_UG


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

`CBB_SIMD_FP_PACK` 是一个 **通道数可参数化（`LANE_NUM`，默认 4）的 SIMD 浮点精度降级器**：每个周期接收 `LANE_NUM` 个高精度浮点数（如 FP32），按同一个舍入模式逐通道降级为低精度浮点数（如 FP16、BF16、FP8 E4M3/E5M2），并输出每通道独立的 8 位状态标志。
单通道转换全部封装在 leaf 模块 `CBB_SIMD_FP_PACK_LANE` 内，顶层只做 lane 切片、参数化例化与输出寄存。

**核心特性：**

- `LANE_NUM` 通道 SIMD 并行转换（默认 4）：每通道一份独立的 `CBB_SIMD_FP_PACK_LANE` 例化，lane 之间无数据/控制耦合
- 源/目标浮点格式由编译期参数配置，支持标准降级矩阵
- 6 种舍入行为：5 个显式编码（RNE / RPI / RNI / RNA / RNO）+ 未匹配编码默认截断（等价 RZ）
- 保留 NaN/Inf 语义；有限数上溢输出目标 `±Inf`；下溢统一 FTZ
- 无握手数据通路：每个上升沿采样一组 `LANE_NUM`-lane 向量，固定 1 拍寄存器输出，逐拍满吞吐
- 尾数舍入进位、指数偏置补偿与 +1、边界比较全部在 leaf 内内联实现，不例化任何 CBB 整数原语

**典型应用场景：**

- 浮点 AI 推理精度降级（FP32 → FP16/BF16/FP8）
- 混合精度训练中的中间张量降精度
- 异构浮点数据通路之间的格式转换
- 需要逐通道状态上报（zero / inexact / huge / tiny / infinity）的低精度数据路径

> **假设说明**：只实现“高精度 → 低精度”降级矩阵，不实现上转、同格式转换或运行时格式选择；`LANE_NUM` 为顶层参数（默认 4），只决定通道路数，不改变单通道语义；输出下溢统一 flush-to-zero（FTZ），不输出目标格式 denormal；`status[2] invalid` 保留为 0。

**格式选择方式：** `SRC_*`/`DST_*` 参数在 elaboration/综合时确定本实例的格式。运行时没有格式选择端口；若系统需要同时支持多种目标格式，应在上层分别例化多个固定配置的 `CBB_SIMD_FP_PACK`，再由上层 mux 选择。

---

## 2. 规格

### 2.0 规格汇总

| DS 编号 | 类型 | 简述 |
|---|---|---|
| DS.SIMD_FP_PACK.INTF.001 | INTF | 时钟与复位：单 `clk` 域、上升沿有效、`rst_n` 低有效异步复位 |
| DS.SIMD_FP_PACK.INTF.002 | INTF | 无握手流水接口：每个上升沿采样 `data_i/rnd_i`，固定 1 拍寄存器输出，3 位 `rnd_i` 舍入模式输入 |
| DS.SIMD_FP_PACK.INTF.003 | INTF | 每通道 8 位状态标志（bit0 zero / bit1 denormal_in / bit3 tiny / bit4 huge / bit5 inexact / bit6 infinity） |
| DS.SIMD_FP_PACK.CFG.001 | CFG | 参数化降级矩阵：9 种合法格式对（FP32→BF16；FP32→FP16；FP32/FP16/BF16→FP8E4M3；FP32/FP16/BF16→FP8E5M2；FP16→BF16） |
| DS.SIMD_FP_PACK.CFG.002 | CFG | `LANE_NUM` 参数化通道数：单通道封装为 `CBB_SIMD_FP_PACK_LANE`，顶层按 lane generate 例化，通道间无耦合 |
| DS.SIMD_FP_PACK.FUNC.001 | FUNC | SIMD `LANE_NUM` 通道精度降级基本转换（每通道独立例化，尾数截断 + 指数偏置调整） |
| DS.SIMD_FP_PACK.FUNC.002 | FUNC | 舍入模式：5 显式编码（RNE/RPI/RNI/RNA/RNO）+ 未匹配编码默认截断（等价 RZ） |
| DS.SIMD_FP_PACK.FUNC.003 | FUNC | 特殊值处理：±0 / ±Inf / NaN → quiet NaN，符号保留 |
| DS.SIMD_FP_PACK.FUNC.004 | FUNC | 上溢 → ±Inf + huge/inexact/infinity、下溢 → FTZ + tiny |
| DS.SIMD_FP_PACK.PERF.001 | PERF | 1 拍延迟、背靠背吞吐（每周期 `LANE_NUM` lane） |

### 2.1 SIMD 浮点精度降级 — DS.SIMD_FP_PACK.FUNC.001

每个周期接收 `LANE_NUM` 个源浮点数 `{sign, exp, man}`（lane 0 在最低位，lane `LANE_NUM-1` 在最高位），按目标格式逐通道降级并输出 `LANE_NUM` 个目标浮点数。每通道数值转换遵循 IEEE 754 布局：`V = (−1)^S × (1.M) × 2^(E−bias)`，源 denormal 按实际值参与转换。

### 2.2 舍入模式 — DS.SIMD_FP_PACK.FUNC.002

`LANE_NUM` 通道共用 3 位 `rnd_i`，编码与 `CBB_FP_F2I` 一致。RTL 对 **5 个编码做显式条件匹配**（RNE / RPI / RNI / RNA / RNO）；**其余 3 个编码（001 / 110 / 111）不匹配任何条件，`round_up` 取默认值 0，即截断（行为等价 round-toward-zero）**：

| rnd_i[2:0] | 模式 | 对数值做什么 | 进位（结果 +1 ulp）的条件 | 看符号？ | 典型用途 |
|:---:|---|---|---|:---:|---|
| 000 | RNE 就近趋偶 | 取最接近的可表示值；恰好卡在两数正中（平局）时取尾数最低位为**偶**的那个 | `guard & (round \| sticky \| lsb)` | 否（只看保留位 LSB 奇偶） | IEEE 754 默认模式；误差正负抵消、无系统偏置，AI 与通用首选 |
| 001 | RZ 截断 | 一律保留高位、把低位丢掉，即**朝 0 方向**舍 | 从不进位（`round_up = 0`） | 否 | 逻辑最省、延迟最短；误差单向，幅值只会变小 |
| 010 | RPI 向 +∞ | 结果恒 ≥ 真值：正数向上抬，负数向 0 收 | `~sign & inexact` | **是** | 上界估计/不低估（区间上端、保守放大） |
| 011 | RNI 向 −∞ | 结果恒 ≤ 真值：负数向上抬（远离 0），正数向 0 收 | `sign & inexact` | **是** | 下界估计（区间下端、防后续累加溢出） |
| 100 | RNA 就近趋大 | 取最接近的可表示值；平局时一律**远离 0** 进位 | `guard` | 否 | 只要"最近"且平局规则简单可预测，不引入奇偶概念 |
| 101 | RNO 就近趋奇 | 取最接近的可表示值；平局时取尾数最低位为**奇**的那个 | `guard & (round \| sticky \| ~lsb)` | 否（RNE 的奇偶反面） | 抵消反复舍入的趋偶偏置（迭代/反馈类算法） |
| 110/111 | 保留（行为同 RZ） | 未定义编码，不匹配任何条件 | 从不进位（`round_up = 0`） | 否 | 不推荐使用；仿真与综合均按截断处理 |

**判读要点**

- 就近三兄弟（RNE / RNA / RNO）都必须 `guard = 1` 才可能进位，彼此差异**只出现在平局**（`guard=1 & round=0 & sticky=0`，真值恰在两数正中）：RNE 取偶、RNA 一律进位、RNO 取奇。
- 定向两兄弟（RPI / RNI）不看 `guard`，只要有任何被丢的位（`inexact = 1`）就朝固定方向走，所以 `guard = 0` 时它们仍会与就近类不同（下表第 3、4 行即此情形）。
- 截断永不进位：正数时行为等价 RNI，负数时等价 RPI。
- 进位使保留位溢出 1.11…1 时，尾数归零、指数 +1；结果低于目标最小正规数时仍统一 FTZ，与舍入模式无关。

**实测对照（FP32 → FP16，与 90 项回归同一套 REF 模型）**：`0x3C00` = 1.0，`0x3C01` = 1 + 2⁻¹⁰（此量级 FP16 的 1 ulp = 2⁻¹⁰）

| FP32 输入 | 真值 | G,R,S / 保留位 LSB | RNE | RZ | RPI | RNI | RNA | RNO |
|---|---|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| `0x3F801000` | 1 + 2⁻¹³ | 1,0,0 / 0（平局） | 3C00 | 3C00 | 3C01 | 3C00 | 3C01 | 3C01 |
| `0xBF801000` | −(1 + 2⁻¹³) | 1,0,0 / 0（平局） | BC00 | BC00 | BC00 | BC01 | BC01 | BC01 |
| `0x3F800800` | 1 + 2⁻¹⁴ | 0,1,0 / 0（非平局） | 3C00 | 3C00 | 3C01 | 3C00 | 3C00 | 3C00 |
| `0xBF800800` | −(1 + 2⁻¹⁴) | 0,1,0 / 0（非平局） | BC00 | BC00 | BC00 | BC01 | BC00 | BC00 |
| `0x3F801800` | 1 + 3·2⁻¹⁴ | 1,1,0 / 0（偏向上一格） | 3C01 | 3C00 | 3C01 | 3C00 | 3C01 | 3C01 |

> 说明：`inexact`（`status[5]`）只由丢弃位 `\|discarded` 决定，与 `rnd_i` 编码无关——截断模式下只要存在被丢弃位（sticky/nonzero），`inexact` 仍会置 1。

### 2.3 特殊值处理 — DS.SIMD_FP_PACK.FUNC.003

| 输入 | 输出 | status |
|---|---|---|
| ±0 | 目标格式 ±0 | zero |
| ±Inf | 目标格式 ±Inf | infinity |
| NaN | 目标格式 quiet NaN（保留符号，最高尾数位置 1） | 无标志 |
| 源 denormal | 按实际值转换；低于目标最小正规数时 FTZ | denormal_in + tiny/inexact/zero |

### 2.4 上溢与下溢 — DS.SIMD_FP_PACK.FUNC.004

- 有限数转换后目标偏置指数达到全 1 编码：输出目标格式 `±Inf`，置 `huge + inexact + infinity`。
- 转换后目标偏置指数 < 1（低于目标最小正规数）：输出 `±0`（保留符号），置 `tiny + inexact + zero`。
- 上溢判定发生在**舍入之后**（leaf 内 `overflow = exp_final > EINF−1`，`exp_final` 已含尾数进位的 +1），因此"由进位顶出"的临界溢出会随舍入模式自然分流：不进位的模式停在 `±maxFinite`，进位的模式越过阈值成为 `±Inf`。
- 但**不做按舍入方向的溢出饱和替换**：当目标指数字段本身已越过 `EINF−1`（真实值远超目标可表示范围）时，6 种编码一律输出 `±Inf`，`rnd_i` 不参与该选择。这与 IEEE 754-2019 §7.4 "定向舍入（towardZero/towardPositive/towardNegative）下溢出替换为 `±maxFinite`" 的要求不同，本模块语义为"溢出即 Inf"；需要饱和到最大有限值的系统应由上层数据通路另行处理。
- 输入本身就是 `±Inf` 时走上溢之前的 `is_inf` 分支：输出 `±Inf`，只置 `infinity`（`status=0x40`），不置 `huge`/`inexact`；输入 NaN 优先级更高，`status` 全 0（见 §2.3）。

### 2.5 时钟与复位 — DS.SIMD_FP_PACK.INTF.001

模块为单时钟域：`clk` 上升沿采样，`rst_n` 低有效异步复位。复位期间 `data_o` / `status_o` 被异步清零（即使 `data_i` 上有有效数据也不透传）；复位释放后的第一个上升沿起，每拍采样一组输入并输出一拍前的结果，无启动/排空延迟。

### 2.6 状态标志 — DS.SIMD_FP_PACK.INTF.003

每通道独立 8 位 `status_o[8n+7:8n]`，布局沿用 `CBB_FP_F2I`：

| 位 | 名称 | 含义 |
|:---:|---|---|
| 7 | reserved | 恒 0 |
| 6 | infinity | 结果为 Inf（输入 Inf 或上溢） |
| 5 | inexact | 舍入/溢出/下溢导致精度损失 |
| 4 | huge | 有限数上溢 |
| 3 | tiny | 下溢/FTZ |
| 2 | invalid | 保留，恒 0 |
| 1 | denormal_in | 源输入为 denormal |
| 0 | zero | 结果为零（输入零或 FTZ） |

### 2.7 时序与吞吐 — DS.SIMD_FP_PACK.INTF.002

无握手固定流水（与 `CBB_SIMD_FP_ADS` 等纯数据通路 CBB 一致）：

- 每个 `clk` 上升沿都采样一次 `data_i/rnd_i`，被采样的那一拍的结果在下一个上升沿出现在 `data_o/status_o`（固定 1 拍延迟）
- 没有 `valid/ready`，因此没有反压、没有气泡、也没有“输出保持”语义：上游必须每拍给出有效数据，或接受“无效拍按普通数据转换”的结果（全 0 输入即 `+0`，`status=0x01`）
- 吞吐 = 每拍 1 个 `LANE_NUM`-lane 向量，输入吞吐等于输出吞吐
- `rst_n` 异步低有效；复位期间 `data_o=0`、`status_o=0`

### 2.8 参数化格式矩阵 — DS.SIMD_FP_PACK.CFG.001

| 源格式 | 目标格式 |
|---|---|
| FP32 (23/8) | FP16 (10/5)、BF16 (7/8)、FP8 E4M3 (3/4)、FP8 E5M2 (2/5) |
| FP16 (10/5) | BF16 (7/8)、FP8 E4M3 (3/4)、FP8 E5M2 (2/5) |
| BF16 (7/8) | FP8 E4M3 (3/4)、FP8 E5M2 (2/5) |

参数不合法组合在仿真 0 时刻由 `PARAM_CHECK_PROC` 触发 `$fatal` 终止仿真（不是只打印一条告警继续跑）；综合侧 `scripts/synth.sh/cbb_simd_fp_pack_syn.sh` 在调用 DC 之前用 `scripts/synth.sh/cbb_simd_fp_format_pairs.sh` 按同一张 9 对格式矩阵复核，非法配置 `exit 2`，`LANE_NUM<1` 同样拒跑。

### 2.9 性能 — DS.SIMD_FP_PACK.PERF.001

固定 1 拍寄存器输出延迟，输入可每拍背靠背，输出吞吐 = 输入吞吐 = 每拍 `LANE_NUM` 通道。

### 2.10 参数化通道数 — DS.SIMD_FP_PACK.CFG.002

`LANE_NUM` 是顶层参数，决定 `CBB_SIMD_FP_PACK_LANE`（单通道降级内核）的例化份数：顶层 `PACK_LANE_LOOP` 生成块按 `lane_idx` 切片 `data_i[lane_idx*SRC_TOTAL +: SRC_TOTAL]`，并把本通道结果写回 `data_o/status_o` 的对应位段。因此：

- 通道之间没有数据或控制耦合，任意一通道的输入/输出与其余通道取值无关；
- 单通道设计规模（`SRC_*`/`DST_*` 位宽组合）与 `LANE_NUM` 相互独立，改通道数不需要修改任何转换逻辑；
- 输出 `data_comb/status_comb` 仅做位段拼装，输出寄存（第 7 步）在顶层统一实现一次。

`tb_cbb_simd_fp_lanes.v` 用 `LANE_NUM=4` 顶层与 4 份 `LANE_NUM=1` 独立例化做逐通道比对，作为该解耦属性的回归证据。

`scripts/sim.sh/cbb_simd_fp_lanes_param_check.sh` 另做参数化展开检查：在 `LANE_NUM=1/2/3/4/5/8/16` 下 elaboration 本模块（格式固定为 FP32→FP16，与 RTL 默认的 FP32→BF16 有意不同，用以证明通道数与格式两个维度互不约束），21/21 PASS、0 Error/0 Warning，`data_i`/`data_o`/`status_o` 宽度恒为 `32/16/8 × LANE_NUM`（线性扩展，含非 2 的幂通道数，证明通道数与单通道规模互不约束），日志 `scripts/sim.sh/logs/cbb_simd_fp_lanes/cbb_simd_fp_lanes_param_check.log`。

---

## 3. 方案分析

### 3.1 原理分析

浮点降级的本质是把源浮点拆成 `{符号, 偏置指数, 尾数}`，然后：

1. 尾数截位到目标尾数宽度，并依据丢弃的 guard/round/sticky 位决定是否 +1；
2. 偏置指数从源 bias 调整到目标 bias；
3. 舍入进位导致尾数溢出时，尾数归零、指数 +1；
4. 对目标指数做上溢/下溢边界判断并生成状态。

主流实现方式：

| 方法 | 优点 | 缺点 |
|---|---|---|
| 直接新写完整 float→float | 无依赖 | 重复开发与验证，RTL 体量大 |
| 复用 `CBB_FP_F2I + CBB_FP_I2F` | 开发最快 | 中间过整数丢失 NaN/denormal，面积与延迟大，语义不满足 |
| 单通道逻辑本地实现并封装为 leaf 模块，顶层参数化例化（本设计） | 无外部整数原语依赖；通道数与单通道设计规模解耦，leaf 可独立复用/验证 | 多一层例化；面积与功耗随 `LANE_NUM` 线性增长 |

### 3.2 设计方案

顶层 `CBB_SIMD_FP_PACK` 只做三件事：按 `lane_idx` 切出本 lane 的 `data_i` 位段、参数化例化一份 `CBB_SIMD_FP_PACK_LANE`、把本 lane 的 `z_o/status_o` 写回 `data_o/status_o` 对应位段。`LANE_NUM` 个生成块 `PACK_LANE_LOOP[lane_idx]` 结构完全相同，lane 之间不共享任何中间信号，也不存在跨通道的进位/饱和传播。单通道 leaf 内部数据通路：

1. **分类与规格化**：提取 `sign/exp/man`，识别 zero/denormal/Inf/NaN；denormal 用 LZC 左移规格化并把有效偏置指数调整为 `1 − lzc`。
2. **指数偏置调整**：直接计算 `exp_src_eff + (dst_bias − src_bias)`。
3. **尾数舍入**：取规格化有效尾数的高 `DST_SIG_EXT` 位，提取 G/R/S 与 LSB；顶层小逻辑按 5 个显式编码计算 `round_up`（001/110/111 无匹配 → `round_up=0` 截断），RTL 直接执行 `kept + round_up`（加宽 1 bit 保留进位）。
4. **舍入进位指数修正**：尾数溢出时直接对指数 +1。
5. **边界判断**：直接有符号比较 `exp_final < 1`（下溢 FTZ）与 `exp_final > EINF−1`（上溢输出 Inf）。
6. **结果打包**：按 NaN/Inf/zero/overflow/underflow/normal 优先级选择输出，生成每通道 status。
7. **顶层时序**：组合转换结果每拍寄存一次，下一个上升沿输出；顶层只有 `data_o/status_o` 两组寄存器，无握手组合逻辑。

复用模块清单：

| 模块 | 作用 |
|---|---|
| `CBB_SIMD_FP_PACK_LANE` | 单通道降级内核，顶层按 `LANE_NUM` generate 例化；指数偏置、+1、边界比较均内联实现，无外部整数原语依赖 |

---

## 4. 配置参数

| 参数 | 配置范围 | 默认值 | 描述 |
|---|---|---:|---|
| LANE_NUM | ≥ 1（整数） | 4 | SIMD 通道数，决定 `CBB_SIMD_FP_PACK_LANE` 例化份数 |
| SRC_SIG_WIDTH | 23 / 10 / 7 | 23 | 源浮点尾数位宽 |
| SRC_EXP_WIDTH | 8 / 5 / 8 | 8 | 源浮点指数位宽 |
| DST_SIG_WIDTH | 10 / 7 / 3 / 2 | 7 | 目标浮点尾数位宽 |
| DST_EXP_WIDTH | 5 / 8 / 4 / 5 | 8 | 目标浮点指数位宽 |

> 格式参数组合必须属于 §2.8 标准降级矩阵；`LANE_NUM` 只改变通道路数，不改变单通道转换语义（见 §2.10）。

---

## 5. 接口

| 信号名 | 位宽 | I/O | 时钟域 | 描述 |
|---|---|---|---|---|
| clk | 1 | I | clk | 模块工作时钟 |
| rst_n | 1 | I | - | 异步复位，低有效 |
| data_i | LANE_NUM×(SRC_SIG_WIDTH+SRC_EXP_WIDTH+1) | I | clk | `LANE_NUM`-lane 源浮点向量 |
| rnd_i | 3 | I | clk | `LANE_NUM` 通道共用舍入模式 |
| data_o | LANE_NUM×(DST_SIG_WIDTH+DST_EXP_WIDTH+1) | O | clk | `LANE_NUM`-lane 目标浮点向量（寄存器输出） |
| status_o | LANE_NUM×8 | O | clk | 每通道 8 位状态向量（寄存器输出），第 n 通道为 `[8n+7:8n]` |

lane 顺序：lane 0 在最低位，lane `LANE_NUM-1` 在最高位。

---

## 6. 时序图

### 6.1 正常转换（固定 1 拍延迟）

![cbb_simd_fp_pack_normal](figures/cbb_simd_fp_pack_normal.svg)

- T2：`data_i`/`rnd_i` 有效，T2 末的上升沿完成采样（T0–T1 为复位释放后的空闲拍，同样被当作 `+0` 转换）
- T3：`data_o`/`status_o` 输出该拍的寄存器结果（固定 1 拍延迟）

### 6.2 背靠背连续吞吐

![cbb_simd_fp_pack_back2back](figures/cbb_simd_fp_pack_back2back.svg)

- 无反压信号：T1–T3 连续三拍各压入一组 4 通道向量（`rnd_i` 逐拍改变），T2–T4 输出逐拍跟随，无气泡、无重复（1 拍寄存器延迟）
- 特殊值与状态位：第 1 组 lane3 `+Inf` → `0x7F80` 且 `status[6]=1`（`0x40`）；第 2 组 lane3 `NaN` → quiet NaN `0x7FC0`、状态 `0x00`；第 3 组 lane3 `+0` → `0x0000` 且 `status[0]=1`（`0x01`）
- 图中三组数据/状态为 DUT 实测值（`LANE_NUM=4`、FP32→BF16、`rnd_i=000` RNE），波形源 `doc/ug/timing/cbb_simd_fp_pack_back2back.json`，`doc/vr/timing/` 下同名文件与之一致

§6.1/§6.2 两图的 `data_i`/`data_o`/`status_o` 同源且为 DUT 实测（`lane0..lane3` 顺序，`LANE_NUM=4`、FP32→BF16、`rnd_i=000` RNE）；`doc/ug/timing/` 与 `doc/vr/timing/` 下同名 JSON/SVG 逐字节一致（SHA256 相同）。

---

## 7. PPA

### 7.1 综合环境

综合环境：TSMC 12nm（`tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c`），corner `ssgnp0p9v125c`（SS, 0.9V, 125°C），时钟约束 1.000 ns（1 GHz 目标），零线负载模型。面积/功耗均为 Design Compiler 前端逻辑综合报告数值；NAND2 等效门以库中 2 输入与非门 `ND2RTND0BWP7D5T16P96CPD` 面积 0.13824 µm² 折算。

下表 A/B/C 三组数据为**接口去握手后**（`LANE_NUM=4` 默认值）于 2026-09-15 重新综合的结果，综合 elaboration 使用 `-parameters "LANE_NUM=4,..."`，产物设计名为 `CBB_SIMD_FP_PACK_LANE_NUM4_*`。

**通道数线性扩展实测**（`bash scripts/synth.sh/cbb_simd_fp_lane_ppa_sweep.sh sweep`，3 配置 × `LANE_NUM{1,2,4,8}` = 12 次独立综合，产物 `output/synth/dc/ssgnp0p9v125c/laneSweep_pack/cfg{A,B,C}_L{1,2,4,8}/`，汇总 `lane_matrix.tsv` / `lane_matrix.log`）：

| 配置 | L=1 µm² | L=2 µm² | L=4 µm² | L=8 µm² | 单元数 1/2/4/8 | WNS ns 1/2/4/8 | 级数 1/2/4/8 |
|---|---:|---:|---:|---:|---|---|---|
| A FP32→BF16 | 40.458239 | 80.732159 | 161.464318 | 322.928635 | 131/259/518/1036 | +0.3094/+0.3093/+0.3090/+0.3080 | 29/29/29/29 |
| B FP32→FP16 | 38.200319 | 76.216319 | 152.432637 | 305.049594 | 121/239/478/957 | +0.3162/+0.3135/+0.3028/+0.3010 | 28/28/28/28 |
| C FP32→FP8 E4M3 | 26.449920 | 52.899839 | 105.799678 | 211.783676 | 88/176/352/705 | +0.4424/+0.4289/+0.4128/+0.4110 | 25/25/25/25 |

面积是 `LANE_NUM` 的仿射函数（对 1/2/4/8 四点最小二乘）：cfg A ≈ `40.3573 µm² × LANE_NUM + 0.0561 µm²`，cfg B ≈ `38.1266 × L + 0.0000`，cfg C ≈ `26.4772 × L − 0.0561`，拟合最大偏差 0.11%/0.19%/0.11%。斜率即单通道增量成本，截距已缩到 ±0.06 µm² 以内（不足一个标准单元面积位 0.0561 µm²）——去握手删掉 `valid_o` 寄存器与 `ready_o` 组合门之后，顶层不再留有与通道数无关的固定开销，面积比 `L8/L1` 为 7.982/7.986/8.007（几乎严格 8 倍）。单元数逐通道翻倍（131→259→518→1036），1→8 通道 WNS 仅收窄 1.4~31.4 ps 且始终 ≥ +0.30 ns，组合级数恒为 29/28/25、不随通道数增长，说明关键路径不会跨通道堆叠——通道间确实无逻辑耦合。

### 7.2 配置A：FP32→BF16（默认）

参数设置：

| 参数 | 设置值 | 说明 |
|---|---|---|
| SRC_SIG_WIDTH / SRC_EXP_WIDTH | 23 / 8 | FP32 |
| DST_SIG_WIDTH / DST_EXP_WIDTH | 7 / 8 | BF16 |

PPA 数据：

| 项目 | 数值 |
|---|---|
| 频率 | 1000 MHz（时钟周期 1.0 ns，slack +0.308955 ns） |
| 面积 | 161.464318 µm²（约 1168 NAND2 等效门，518 单元） |
| 功耗 | 319.8144 µW（动态 318.8954 + 漏电 0.9190） |

### 7.3 配置B：FP32→FP16

参数设置：

| 参数 | 设置值 | 说明 |
|---|---|---|
| SRC_SIG_WIDTH / SRC_EXP_WIDTH | 23 / 8 | FP32 |
| DST_SIG_WIDTH / DST_EXP_WIDTH | 10 / 5 | FP16 |

PPA 数据：

| 项目 | 数值 |
|---|---|
| 频率 | 1000 MHz（时钟周期 1.0 ns，slack +0.302828 ns） |
| 面积 | 152.432637 µm²（约 1103 NAND2 等效门，478 单元） |
| 功耗 | 304.7404 µW（动态 303.9492 + 漏电 0.7912） |

### 7.4 配置C：FP32→FP8 E4M3

参数设置：

| 参数 | 设置值 | 说明 |
|---|---|---|
| SRC_SIG_WIDTH / SRC_EXP_WIDTH | 23 / 8 | FP32 |
| DST_SIG_WIDTH / DST_EXP_WIDTH | 3 / 4 | FP8 E4M3 |

PPA 数据：

| 项目 | 数值 |
|---|---|
| 频率 | 1000 MHz（时钟周期 1.0 ns，slack +0.412848 ns） |
| 面积 | 105.799678 µm²（约 765 NAND2 等效门，352 单元） |
| 功耗 | 210.5246 µW（动态 209.9619 + 漏电 0.5627） |

### 7.5 时序说明

| 配置 | 时钟约束 | 最大逻辑级数 | 关键路径长度 | Slack | 时序收敛 |
|---|---|---:|---:|---:|---|
| A (FP32→BF16) | 1.0 ns | 29 | 0.631950 ns | +0.308955 ns | 通过 |
| B (FP32→FP16) | 1.0 ns | 28 | 0.634702 ns | +0.302828 ns | 通过 |
| C (FP32→FP8 E4M3) | 1.0 ns | 25 | 0.524177 ns | +0.412848 ns | 通过 |

关键路径：`data_i` lane 拆包 → 特殊值分类/LZC → 指数偏置加减（直接加法）→ 尾数舍入进位（直接加法）→ 指数 +1（直接加法）→ 上溢/下溢比较（直接有符号比较）→ 结果打包 → 输出寄存器。

通道局部性证据（`bash scripts/synth.sh/cbb_simd_fp_lane_path_audit.sh`，逐条解析 `cfg*_*/reports/timing_max.rpt` 首条路径）：cfg A 第一条关键路径共 30 个单元，其中 29 个组合单元全部落在**同一个** `PACK_LANE_LOOP[3].U_CBB_SIMD_FP_PACK_LANE` 实例内，顶层只剩终点寄存器 `status_o_reg[29]`；cfg B/C 同为 29/26 个单元（28/25 个组合单元落在单个 lane leaf，终点 `data_o_reg[57]` / `data_o_reg[25]`）。顶层除终点寄存器外没有任何门，跨通道串联逻辑为零，关键路径深度与 `LANE_NUM` 无关（见 §7.1 的 1/2/4/8 通道对照）。

结论：3 个配置在 1 GHz 约束下 WNS ≥ 0、TNS = 0、违例路径数 = 0（cfg A/B/C 单元数 518/478/352），本次前端逻辑综合满足目标频率。

### 7.6 结果边界

面积是标准单元面积之和，不包含布线、填充、时钟树和物理利用率。功耗为 Design Compiler 基于设定活动率的无向量估算。数据为单一慢角 + 零线负载模型的前端逻辑综合结果，用于方案比较与基本 PPA 判断，不替代多角 STA、布局布线后时序与功耗 signoff。

**覆盖率口径**：发布口径为 9 格式对全量 merge（90 VDB = 9 配置 × 10 用例，实例与模块定义口径的 Line/Cond/Toggle/Branch/Score 均为 100.00%）。单配置 merge 的 TOGGLE 不追求 100%，两处残留都不是通道耦合：`10_5_7_8`（FP16→BF16，92.95%）为**结构不可达**——5 位指数→8 位指数是范围扩大，`overflow`/`underflow` 恒 0，被它们驱动的 `status_o[8n+4:8n+3]`（huge/tiny）与 11 位指数中间量高位在该配置下任何通道都不会翻转；`23_8_7_8`（FP32→BF16，99.44%）为单配置激励的通道排布——`status_o[8n+4]`（huge）在该配置内只落在 lane0/lane3。这些位在其余配置下必然翻转，跨配置 union 后 TOGGLE 1050/1050。逐位清单见 `doc/vr/cbb_simd_fp_pack_vr.md` §2.2.2/§2.2.3。

### 7.7 数据来源

PPA 表格逐列取自 DC 报告，路径 `output/synth/dc/ssgnp0p9v125c/cfg{A,B,C}_*/reports/`：

| 列 | 来源文件 | 字段 |
|---|---|---|
| WNS / TNS / 违例路径 / 单元数 | `machine_summary.txt` | `wns_ns` / `tns_ns` / `violating_paths` / `cell_count` |
| 面积 | `area.rpt` | `Total cell area` |
| 动态/漏电功耗 | `power.rpt` | `Total Dynamic Power` / `Cell Leakage Power` |
| 关键路径长度 | `machine_summary.txt` | `critical_delay_ns` |
| 最大逻辑级数 | `qor.rpt` | `Levels of Logic`（与 `timing_max.rpt` 首条路径去重实例数一致） |
| NAND2 等效门 | 计算 | 总单元面积 ÷ 0.13824 µm² |

运行方式：`bash scripts/synth.sh/cbb_simd_fp_pack_syn.sh signoff`（3 配置，逐配置日志 `cfg*_*/logs/dc_synth.log`，汇总 `output/synth/dc/ssgnp0p9v125c/synthesis_summary_cbb_simd_fp_pack.log`）。通道数扫描用 `bash scripts/synth.sh/cbb_simd_fp_lane_ppa_sweep.sh sweep`（或 `harvest` 只重解析已有报告），产物另存于 `output/synth/dc/ssgnp0p9v125c/laneSweep_pack/cfg<X>_L<N>/`，逐点数值与仿射拟合见同一目录下的 `lane_matrix.tsv` 与 `lane_matrix.log`。
