# CBB_SIMD_FP_UNPACK_UG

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

`CBB_SIMD_FP_UNPACK` 是一个 **通道数可参数化（`LANE_NUM`，默认 4）的 SIMD 浮点精度升级器**：每个周期接收 `LANE_NUM` 个低精度浮点数（如 FP16 / BF16 / FP8 E4M3 / FP8 E5M2），按无舍入语义逐通道升级为高精度浮点数（如 FP32 / FP16 / BF16）。升级路径通过**尾数零填充**与**指数偏置补偿**实现精确位扩展：源 normal 经 LZC 归一化后按目标指数区间输出 normal 或目标 denormal，源 denormal 同样按实际值精确映射（`Δbias ≥ 0` 时保持目标 denormal，`Δbias` 足够大时升为目标 normal，见 §2.3）；特殊值（±0 / ±Inf / NaN）保持语义映射；不引入舍入。

**核心特性：**

- `LANE_NUM` 通道 SIMD 并行升级（默认 4）：每通道一份独立的 `CBB_SIMD_FP_UNPACK_LANE` 例化，lane 之间无数据/控制耦合
- 源 / 目标浮点格式由编译期参数配置，支持 9 配置升级矩阵
- 无舍入（精确位扩展）；源 denormal 按目标指数区间映射为目标 normal 或目标 denormal（见 §2.3）
- 保留 NaN/Inf/±0 语义映射；BF16→FP16 单配置支持范围检查（上溢 Inf / 精确 denormal 输出 / 下溢 FTZ）
- 固定 1 拍寄存器输出，无 valid-ready 握手/反压，每拍吞吐 1 个 `LANE_NUM`-lane 向量
- 内部指数偏置补偿与范围检查均直接实现（不例化 CBB 整数原语）

**典型应用场景：**

- 浮点推理前精度还原（FP16 / BF16 → FP32）
- 混合精度训练中从低精度张量还原为高精度
- 异构浮点通路间的格式升档（如 FP8 E4M3 → FP16 / FP32）
- SIMD 数据通路中寄存器文件、总线层的精度还原

> **假设说明**：
> 1. 只实现"低精度 → 高精度"升级，不实现降级、同格式或运行时格式选择。
> 2. `LANE_NUM` 为顶层参数（默认 4），只决定通道路数，不改变单通道升级语义。
> 3. denormal 输入采用 IEEE-754 精确升级：源 `exp=0, man≠0` 经 LZC 规格化后按目标指数区间映射——`Δbias ≥ 0` 时保留目标 denormal（如 BF16→FP32、FP8 E5M2→FP16），`Δbias` 足够大时升为目标 normal（如 FP16/FP8→FP32）；仅 BF16→FP16 存在下溢 FTZ（见 §2.3/§2.4）。源 denormal 标志在 `status[1]` 保留。
> 4. 接口**无** `rnd_i` 端口：精度升级无信息损失，不引入舍入。
> 5. 9 配置矩阵中仅 **BF16→FP16** 因目标指数宽度收缩（exp 8→5）存在范围限制：`exp_dst ≥ 31` 上溢 → 目标 `±Inf`；落在目标 denormal 网格且 **LSB 对齐（可精确表示）** 的值输出目标 denormal；低于目标 denormal 下界或非对齐的值下溢 → FTZ `±0`（升级禁止舍入）。其余 8 配置为纯升级（目标可精确表示所有源值）。

**格式选择方式：** `SRC_*`/`DST_*` 参数在 elaboration/综合时确定本实例的格式。运行时没有格式选择端口；若系统需要同时支持多种源/目标格式，应在上层分别例化多个固定配置的 `CBB_SIMD_FP_UNPACK`，再由上层 mux 选择。
> 6. 状态输出布局沿用 `CBB_SIMD_FP_PACK`，仅 `[6]infinity / [5]inexact / [4]huge / [3]tiny / [1]denormal_in / [0]zero` 有效，其余恒 0。

---

## 2. 规格

### 2.0 规格汇总

| DS 编号 | 类型 | 简述 |
|---|---|---|
| DS.SIMD_FP_UNPACK.INTF.001 | INTF | 时钟与复位：单 `clk` 域、上升沿有效、`rst_n` 低有效异步复位 |
| DS.SIMD_FP_UNPACK.INTF.002 | INTF | 固定 1 拍寄存器输出，无握手/反压：每拍上升沿采样 `data_i`，下一拍结果有效 |
| DS.SIMD_FP_UNPACK.INTF.003 | INTF | 每通道 8 位状态标志（bit0 zero / bit1 denormal_in / bit3 tiny / bit4 huge / bit5 inexact / bit6 infinity） |
| DS.SIMD_FP_UNPACK.CFG.001 | CFG | 参数化升级矩阵：9 种合法格式对（FP16→FP32；BF16→FP32/FP16；FP8E4M3→FP32/FP16/BF16；FP8E5M2→FP32/FP16/BF16） |
| DS.SIMD_FP_UNPACK.CFG.002 | CFG | `LANE_NUM` 参数化通道数：单通道封装为 `CBB_SIMD_FP_UNPACK_LANE`，顶层按 lane generate 例化，通道间无耦合 |
| DS.SIMD_FP_UNPACK.FUNC.001 | FUNC | SIMD `LANE_NUM` 通道精度升级基本转换（normal 零填充 + 指数偏置补偿，无舍入 bit-exact） |
| DS.SIMD_FP_UNPACK.FUNC.002 | FUNC | 特殊值映射：±0 / ±Inf / NaN → quiet NaN，符号保留 |
| DS.SIMD_FP_UNPACK.FUNC.003 | FUNC | Denormal 精确升级：目标 normal / 目标 denormal / 下溢 FTZ 三分流 |
| DS.SIMD_FP_UNPACK.FUNC.004 | FUNC | BF16→FP16 范围限制：上溢 → ±Inf、精确 LSB 对齐 denormal 输出、非对齐/低于下界 → FTZ |
| DS.SIMD_FP_UNPACK.PERF.001 | PERF | 1 拍延迟、背靠背吞吐（每周期 `LANE_NUM` lane） |

### 2.1 SIMD 浮点精度升级基本转换 — DS.SIMD_FP_UNPACK.FUNC.001

每个周期接收 `LANE_NUM` 个源浮点数 `{sign, exp, man}`（lane 0 在最低位，lane `LANE_NUM-1` 在最高位），按目标格式逐通道升级并输出 `LANE_NUM` 个目标浮点数。每通道数值转换遵循 IEEE 754 布局：`V = (−1)^S × (1.M) × 2^(E−bias)`，源 denormal 经规格化后参与转换，目标格式严格包含源格式的可表示值域（BF16→FP16 配置除外，见 §2.4）。

### 2.2 特殊值映射 — DS.SIMD_FP_UNPACK.FUNC.002

| 输入 | 输出 | status |
|---|---|---|
| ±0 | 目标格式 ±0 | zero |
| ±Inf | 目标格式 ±Inf | infinity |
| NaN | 目标格式 quiet NaN（保留符号、最高尾数位置 1） | 无标志 |
| 源 denormal | 按目标指数区间精确映射：`Δbias ≥ 0` → 目标 denormal（保持），`Δbias` 足够大 → 目标 normal（升格），BF16→FP16 → 下溢 FTZ（见 §2.3/§2.4） | denormal_in |

### 2.3 Denormal 与目标 denormal 输出 — DS.SIMD_FP_UNPACK.FUNC.003

升级器对 **normal 与 denormal 源共用同一归一化数据通路**（`sig_eff = {~exp_zero, man}` → LZC 规格化 → `sig_norm` 含隐藏位在最高位；`exp_eff = 1 − lzc`（denormal）或 `exp`（normal））。目标偏置指数 `exp_dst = exp_eff + (DST_BIAS − SRC_BIAS)`，输出按 `exp_dst` 的落点三选一：

| `exp_dst` 区间 | 输出 | 尾数 |
|---|---|---|
| `≥ 1` | 目标 normal | `M_dst = {sig_norm[SRC_SIG−1:0], (DST_SIG−SRC_SIG) 个 0}`（隐藏位隐含在高位） |
| `[DENORM_MIN, 0]` | 目标 denormal | `M_dst = sig_norm << shift`（`shift = exp_dst + DST_SIG − SRC_SIG − 1 ≥ 0`，**含隐藏位**精确映射，可退化为 `{man, zeros}`）；`shift < 0` 时 `M_dst = sig_norm >> (−shift)`，仅当低位移出全 0（LSB 对齐）才输出 |
| `< DENORM_MIN` | 下溢 FTZ（`±0` + `tiny + inexact + zero`）| — |

其中 **`DENORM_MIN = 1 − DST_SIG_WIDTH`** 是目标 denormal 网格的下界（目标 denormal 编码 `M × 2^(1 − DST_BIAS − DST_SIG_WIDTH)`，`M ∈ [1, 2^DST_SIG_WIDTH)`）。`exp_dst < DENORM_MIN` 或 `exp_dst < 1` 但 **LSB 不对齐目标 denormal 网格**（`M_dst = sig_norm >> (−shift)` 会损失非零低位）的值无法精确表示，升级器**禁止舍入**，统一 flush-to-zero；仅当右移不损失低位（低位移出全 0）时才输出目标 denormal。

**关键行为（修复后语义）：**
- **源 denormal → 目标 denormal（如 BF16→FP32、FP8 E5M2→FP16）**：`exp_dst = 1 − lzc + Δbias`，当 `Δbias ≥ 0` 时落在 `[DENORM_MIN, 0]`，`M_dst = {man, zeros}` 直接精确映射（如 BF16 `man=0x01` → FP32 `M=0x010000`）。`status[1] = 1`。
- **源 normal → 目标 denormal（仅 BF16→FP16 配置，见 §2.4）**：BF16 `exp ∈ {103..112}` 的 normal 只要尾数 LSB 对齐 FP16 denormal 网格即可精确映射——`exp ∈ {110,111,112}` 用左移（`M_dst = sig_norm << shift`），`exp ∈ {103..109}` 用右移（`M_dst = sig_norm >> (−shift)`，低位移出全 0）。`status[1] = 1`。
- **源 denormal → 目标 normal（如 FP16→FP32、FP8→FP32/FP16）**：`Δbias` 足够大时 `exp_dst ≥ 1`，输出目标 normal（如 FP16 最小 denormal `0x0001` → FP32 `0x33800000` = 2⁻²⁴）。`status[1] = 1`。

### 2.4 BF16→FP16 范围限制 — DS.SIMD_FP_UNPACK.FUNC.004

仅 **BF16 (7/8) → FP16 (10/5)** 配置存在范围限制（目标指数宽度 5 < 源指数宽度 8，`RANGE_SHRINK=1`，且 `BIAS_DELTA = −112`）：

- **上溢**：转换后目标偏置指数 `exp_dst ≥ 31`（FP16 全 1 指数），输出目标格式 `±Inf`，置 `huge + inexact + infinity`。
- **精确目标 denormal**：`exp_dst ∈ {−9, …, 0}` 内、尾数 LSB 对齐 FP16 denormal 网格的值（含 BF16 `exp ∈ {103..109}` 的右移精确映射，以及 `exp ∈ {110,111,112}` 的左移精确映射），输出目标 denormal（`M_dst = sig_norm << shift` 或 `>> (−shift)`），`status[1] = 1`。
- **下溢 FTZ**：`exp_dst < DENORM_MIN = −9`（BF16 `exp ≤ 102` 及对应 denormal 源），或 `exp_dst ∈ [−9, 0]` 但尾数 **LSB 不对齐**目标 denormal 网格（右移会丢失非零低位，如 BF16 `exp=103, man=1`），输出 `±0`（保留符号），置 `tiny + inexact + zero`。
- **其余 8 配置**：目标值域严格包含源值域，无上溢 / 下溢，denormal 源按 §2.3 精确升级。

### 2.5 时钟与复位 — DS.SIMD_FP_UNPACK.INTF.001

模块为单时钟域：`clk` 上升沿采样，`rst_n` 低有效异步复位。复位期间 `data_o` / `status_o` 清零；复位释放后每个上升沿照常采样 `data_i`，结果在下一拍出现。

### 2.6 状态标志 — DS.SIMD_FP_UNPACK.INTF.003

每通道独立 8 位 `status_o[8n+7:8n]`，布局沿用 `CBB_SIMD_FP_PACK` / `CBB_FP_F2I`：

| 位 | 名称 | 含义 |
|:---:|---|---|
| 7 | reserved | 恒 0 |
| 6 | infinity | 结果为 Inf（输入 Inf 或上溢） |
| 5 | inexact | 精度损失（仅 BF16→FP16 下溢时置位） |
| 4 | huge | 有限数上溢（仅 BF16→FP16 上溢时置位） |
| 3 | tiny | 下溢（仅 BF16→FP16 下溢时置位） |
| 2 | invalid | 保留，恒 0 |
| 1 | denormal_in | 源输入为 denormal，或结果落在目标 denormal 格（`to_denorm`；后者仅 BF16→FP16，实测 1022 例） |
| 0 | zero | 结果为零（输入零或 FTZ） |

### 2.7 时序与吞吐 — DS.SIMD_FP_UNPACK.INTF.002

无握手数据通路（与 `CBB_SIMD_FP_ADS` 等同家族模块一致）：

- 每个 `clk` 上升沿采样一次 `data_i`，固定 1 拍后 `data_o`/`status_o` 有效
- 无反压、无 valid：每拍吞入 1 个 `LANE_NUM`-lane 向量，输入不存在“不消费”的概念
- 上游无数据的拍次按普通数据转换：全 0 输入 → 全 `+0`、`status=0x01`，不会污染后续拍
- `rst_n` 异步低有效；复位期间 `data_o/status_o` 清零

### 2.8 参数化升级矩阵 — DS.SIMD_FP_UNPACK.CFG.001

| 源格式 | 目标格式 | 范围限制 |
|---|---|---|
| FP16 (10/5) | FP32 (23/8) | 无 |
| BF16 (7/8) | FP32 (23/8) | 无 |
| FP8 E4M3 (3/4) | FP32 (23/8) | 无 |
| FP8 E5M2 (2/5) | FP32 (23/8) | 无 |
| BF16 (7/8) | FP16 (10/5) | **有**（exp 8→5；上溢 Inf / 精确 denormal 输出 / 下溢 FTZ，见 §2.4） |
| FP8 E4M3 (3/4) | FP16 (10/5) | 无 |
| FP8 E5M2 (2/5) | FP16 (10/5) | 无 |
| FP8 E4M3 (3/4) | BF16 (7/8) | 无 |
| FP8 E5M2 (2/5) | BF16 (7/8) | 无 |

参数不合法组合（DST_SIG_WIDTH < SRC_SIG_WIDTH 等）在仿真 0 时刻由 `PARAM_CHECK_PROC` 触发 `$fatal` 终止仿真（不是只打印一条告警继续跑）；综合侧 `scripts/synth.sh/cbb_simd_fp_unpack_syn.sh` 在调用 DC 之前用 `scripts/synth.sh/cbb_simd_fp_format_pairs.sh` 按同一张 9 对格式矩阵复核，非法配置 `exit 2`，`LANE_NUM<1` 同样拒跑。`RANGE_SHRINK = (DST_EXP_WIDTH < SRC_EXP_WIDTH)` 时例化上溢比较器；`NEED_DENORM_OUT = (BIAS_DELTA_INT < SRC_SIG_WIDTH)` 时例化下溢/目标 denormal 比较器（`DENORM_MIN = 1 − DST_SIG_WIDTH`，见 §2.3）；`NEED_RIGHT_SHIFT = (BIAS_DELTA_INT < 0)` 时才产生右移精确映射逻辑（仅 BF16→FP16）。

### 2.9 性能 — DS.SIMD_FP_UNPACK.PERF.001

固定 1 拍寄存器输出延迟，输入可每拍背靠背，输出吞吐 = 输入吞吐 = 每拍 `LANE_NUM` 通道。

### 2.10 参数化通道数 — DS.SIMD_FP_UNPACK.CFG.002

`LANE_NUM` 是顶层参数，决定 `CBB_SIMD_FP_UNPACK_LANE`（单通道升级内核）的例化份数：顶层 `UNPACK_LANE_LOOP` 生成块按 `lane_idx` 切片 `data_i[lane_idx*SRC_TOTAL +: SRC_TOTAL]`，再把本通道 `z_o/status_o` 拼装进 `data_o/status_o`。因此：

- 通道之间无数据/控制耦合，单通道输出与其余通道取值无关；
- 单通道位宽（`SRC_*`/`DST_*`）与 `LANE_NUM` 解耦，`RANGE_SHRINK`、`NEED_DENORM_OUT`、`NEED_RIGHT_SHIFT` 等 generate 门控条件只取决于格式参数，与通道数无关；
- 输出寄存器只在顶层实现一份（无握手信号）。

`tb_cbb_simd_fp_lanes.v` 用 `LANE_NUM=4` 顶层与 4 份 `LANE_NUM=1` 独立例化逐通道比对，作为解耦属性的回归证据。

`scripts/sim.sh/cbb_simd_fp_lanes_param_check.sh` 另做参数化展开检查：在 `LANE_NUM=1/2/3/4/5/8/16` 下 elaboration 本模块（默认 FP16→FP32 格式），21/21 PASS、0 Error/0 Warning，`data_i`/`data_o`/`status_o` 宽度恒为 `16/32/8 × LANE_NUM`（线性扩展，含非 2 的幂通道数，证明通道数与单通道规模互不约束），日志 `scripts/sim.sh/logs/cbb_simd_fp_lanes/cbb_simd_fp_lanes_param_check.log`。

---

## 3. 方案分析

### 3.1 原理分析

浮点升级的本质是把源浮点拆成 `{符号, 偏置指数, 尾数}`，然后：

1. **尾数低位零填充**：源 `SIG_SRC` 位尾数左对齐到目标 `SIG_DST` 位，低位补 0；不引入舍入。
2. **指数偏置补偿**：偏置指数从 `SRC_BIAS` 调整到 `DST_BIAS`：`exp_dst = exp_src_eff + (DST_BIAS − SRC_BIAS)`，其中 `exp_src_eff = exp == 0 ? 1 − lzc : exp`（denormal 经规格化）。
3. **Denormal 规格化**：源 `exp=0` 的 denormal 通过前导 1 检测（count-lz）重新规格化，将源尾数的最高有效位移到隐含位 1 的位置，目标偏置指数相应调整为 `1 − lzc + Δbias`；`sig_norm` 始终携带隐藏位，供 normal / target-denormal 两种尾数打包复用。
4. **目标范围分流**（按 `exp_dst` 落点三选一，见 §2.3）：`≥ 1` 输出 normal；`[DENORM_MIN, 0]` 且 LSB 对齐输出目标 denormal（`M_dst = sig_norm << shift` 或右移 `sig_norm >> (−shift)`，精确无舍入）；`< DENORM_MIN` 或非对齐下溢 FTZ。
5. **特殊值直通**：±0 / ±Inf / NaN 经分类后映射为目标格式对应特殊值。

主流实现方式：

| 方法 | 优点 | 缺点 |
|---|---|---|
| 直接新写完整 float→float | 无依赖 | RTL 体量与验证负担重复，浮点升级虽比降级简单仍需 LZC |
| 复用 `CBB_FP_F2I + CBB_FP_I2F` | 开发最快 | 中间过整数丢失 NaN/denormal；面积、延迟、语义均不满足 |
| 单通道本地实现并封装为 leaf 模块，顶层参数化例化（本设计） | 无外部 CBB 整数原语依赖；通道数与单通道设计规模解耦，leaf 可独立复用/验证 | 需要本地实现 count_lz 与特殊值分类 / 打包胶合逻辑；面积与功耗随 `LANE_NUM` 线性增长 |

### 3.2 设计方案

顶层 `CBB_SIMD_FP_UNPACK` 只做三件事：按 `lane_idx` 切出本 lane 的 `data_i` 位段、参数化例化一份 `CBB_SIMD_FP_UNPACK_LANE`、把本 lane 的 `z_o/status_o` 写回 `data_o/status_o` 对应位段。`LANE_NUM` 个生成块 `UNPACK_LANE_LOOP[lane_idx]` 结构完全相同，lane 之间不共享任何中间信号。单通道 leaf 内部数据通路：

1. **分类与拆包**：提取 `sign/exp/man`，识别 `exp_zero / exp_all1 / man_zero / is_zero / is_denorm / is_inf / is_nan`。NaN 与 ±Inf 走特殊值分支；denormal 与 normal 进入主路径。
2. **尾数零填充**：`sig_eff = {~exp_zero, man}`（normal 含隐含 1，denormal 含隐含 0），对 `sig_eff` 做 `count_lz` 得到 `lzc`；`sig_norm = sig_eff << lzc`；目标尾数 `{sig_norm[SRC_SIG_WIDTH−1:0], {(DST_SIG_WIDTH − SRC_SIG_WIDTH){1'b0}}}`。
3. **指数偏置补偿**：直接计算 `exp_eff = (exp_zero ? 1 − lzc : exp) + (DST_BIAS − SRC_BIAS)`，带符号模式，结果宽度 `EXP_INT_W = max(SRC_EXP_WIDTH, DST_EXP_WIDTH) + 2`。
4. **边界检查**（`generate if (RANGE_SHRINK)`）：BF16→FP16 单配置激活，直接用有符号比较 `exp_dst` 与 `EINF`（上溢）、与 `1`（下溢），输出 `huge / tiny` 标志。
5. **打包与状态**：
   - NaN → `{sign, all-ones exp, 1 followed by 0s man}`，status 全 0；
   - ±Inf → `{sign, all-ones exp, 0 man}`，status `0x40`；
   - ±0 → `{sign, 0 exp, 0 man}`，status `0x01`；
   - 上溢 → `{sign, all-ones exp, 0 man}`，status `0x70`（infinity + inexact + huge）；
   - 下溢 → `{sign, 0 exp, 0 man}`，status `0x29`（tiny + inexact + zero）；
   - 否则 `{sign, exp_dst[DST_EXP_WIDTH−1:0], man_dst[DST_SIG_WIDTH−1:0]}`，status = `{is_denorm, 0}`。
6. **顶层时序**：所有输出固定 1 拍寄存器；无握手与反压，复位期间 `data_o`/`status_o` 清零。

---

## 4. 配置参数

| 参数 | 配置范围 | 默认值 | 描述 |
|------|----------|--------|------|
| `LANE_NUM` | ≥ 1（整数） | 4 | SIMD 通道数，决定 `CBB_SIMD_FP_UNPACK_LANE` 例化份数 |
| `SRC_SIG_WIDTH` | 2 / 3 / 7 / 10 | 10 | 源格式尾数位宽（FP8 E5M2 / E4M3 / BF16 / FP16） |
| `SRC_EXP_WIDTH` | 4 / 5 / 8 | 5 | 源格式指数位宽（FP8 E4M3 / FP8 E5M2 & FP16 / BF16） |
| `DST_SIG_WIDTH` | 3 / 7 / 10 / 23 | 23 | 目标格式尾数位宽（FP8 E4M3 / BF16 / FP16 / FP32） |
| `DST_EXP_WIDTH` | 4 / 5 / 8 | 8 | 目标格式指数位宽 |

参数约束：`DST_SIG_WIDTH ≥ SRC_SIG_WIDTH`（升级语义）。合法组合限于 §2.8 表中 9 配置；`LANE_NUM` 只改变通道路数，不影响单通道语义（见 §2.10）。

---

## 5. 接口

| 信号名 | 位宽 | I/O | 时钟域 | 描述 |
|--------|------|-----|--------|------|
| `clk` | 1 | I | clk | 模块工作时钟 |
| `rst_n` | 1 | I | - | 异步复位，低有效 |
| `data_i` | `LANE_NUM*(SRC_SIG_WIDTH+SRC_EXP_WIDTH+1)` | I | clk | `LANE_NUM`-lane 源浮点向量（lane 0 在最低位），每拍采样 |
| `data_o` | `LANE_NUM*(DST_SIG_WIDTH+DST_EXP_WIDTH+1)` | O | clk | `LANE_NUM`-lane 目标浮点向量，寄存器输出 |
| `status_o` | `LANE_NUM*8` | O | clk | 每通道 8 位状态向量（第 n 通道 `[8n+7:8n]`），寄存器输出 |

---

## 6. 时序图

### 6.1 正常升级（固定 1 拍延迟，满吞吐）

![cbb_simd_fp_unpack_normal](figures/cbb_simd_fp_unpack_normal.svg)

- T1 / T4：`data_i` 呈现两组 4 通道 BF16 向量，该拍末尾上升沿被采样（两组之间夹一个全 0 空拍，结果为 `+0`，见 T2/T5 之后的空拍输出）
- T2 / T5：`data_o`/`status_o` 给出对应结果，固定 1 拍延迟，无需任何握手配合
- 实测数据（`lane0..lane3`，BF16 7/8 → FP32 23/8）：`{1.0,1.5,-1.0,+Inf}` → `{0x3F800000, 0x3FC00000, 0xBF800000, 0x7F800000}`、`status={0x00,0x00,0x00,0x40}`；`{-0.5,+0,-0,-Inf}` → `{0xBF000000, 0x00000000, 0x80000000, 0xFF800000}`、`status={0x00,0x01,0x01,0x40}`
- 上转精确无损，`inexact` 恒 0；`status[0]=zero`（±0）、`status[6]=infinity`（±Inf）

波形的 WaveDrom JSON 源文件与 SVG 同目录（`timing/cbb_simd_fp_unpack_normal.json`）；`doc/ug/timing/` 与 `doc/vr/timing/` 下同名 JSON/SVG 逐字节一致（SHA256 相同），`data_o`/`status_o` 均为 DUT 实测值。

---

## 7. PPA

### 7.1 综合环境

综合环境：TSMC 12nm（`tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c`），corner `ssgnp0p9v125c`（SS, 0.9V, 125°C），时钟约束 1.000 ns（1 GHz 目标），零线负载模型。面积/功耗均为 Design Compiler 前端逻辑综合报告数值；NAND2 等效门以库中 2 输入与非门 `ND2RTND0BWP7D5T16P96CPD` 面积 0.13824 µm² 折算。

下表 A/B/C 三组数据为**接口去握手后**（`LANE_NUM=4` 默认值）于 2026-09-15 重新综合的结果，elaboration 传参 `-parameters "LANE_NUM=4,..."`，产物设计名 `CBB_SIMD_FP_UNPACK_LANE_NUM4_*`。

**通道数线性扩展实测**（`bash scripts/synth.sh/cbb_simd_fp_lane_ppa_sweep.sh sweep`，3 配置 × `LANE_NUM{1,2,4,8}` = 12 次独立综合，产物 `output/synth/dc/ssgnp0p9v125c/laneSweep_unpack/cfg{A,B,C}_L{1,2,4,8}/`，汇总 `lane_matrix.tsv` / `lane_matrix.log`）：

| 配置 | L=1 µm² | L=2 µm² | L=4 µm² | L=8 µm² | 单元数 1/2/4/8 | WNS ns 1/2/4/8 | 级数 1/2/4/8 |
|---|---:|---:|---:|---:|---|---|---|
| A FP16→FP32 | 36.863999 | 73.543679 | 147.087357 | 294.174715 | 115/227/454/908 | +0.5183/+0.5183/+0.5201/+0.5201 | 11/11/11/11 |
| B BF16→FP32 | 33.592319 | 67.000319 | 133.816318 | 267.816955 | 105/209/417/835 | +0.5511/+0.5539/+0.5539/+0.5539 | 11/11/11/11 |
| C FP8 E4M3→FP16 | 15.575040 | 31.150079 | 62.300159 | 124.415998 | 38/76/152/303 | +0.7441/+0.7441/+0.7441/+0.7441 | 5/5/5/5 |

面积是 `LANE_NUM` 的仿射函数（对 1/2/4/8 四点最小二乘）：cfg A ≈ `36.7630 µm² × LANE_NUM + 0.0561 µm²`，cfg B ≈ `33.4625 × L + 0.0721`，cfg C ≈ `15.5478 × L + 0.0561`，拟合最大偏差 0.12%/0.17%/0.19%，面积比 `L8/L1` 为 7.980/7.973/7.988。截距缩到 0.08 µm² 以内（不足 2 个标准单元面积位 0.0561 µm²），即去握手之后顶层已几乎不存有与通道数无关的固定开销——升级路径本身就是逐通道并行的位拼接。WNS 在 1→8 通道间波动 ≤ 2.8 ps（cfg A 0.5183~0.5201、cfg B 0.5511~0.5539、cfg C 恒 0.7441）且始终 ≥ 0.51 ns，组合级数恒为 11 级（cfg C 5 级），关键路径深度不随通道数增长，印证通道间无逻辑耦合。

### 7.2 配置A：FP16 (10/5) → FP32 (23/8)

参数设置：

| 参数 | 设置值 | 说明 |
|---|---|---|
| SRC_SIG_WIDTH | 10 | FP16 尾数 |
| SRC_EXP_WIDTH | 5 | FP16 指数 |
| DST_SIG_WIDTH | 23 | FP32 尾数 |
| DST_EXP_WIDTH | 8 | FP32 指数 |

PPA 数据：

| 项目 | 数值 |
|---|---|
| 频率 | 1000 MHz（时钟周期 1.0 ns，slack +0.520137 ns） |
| 面积 | 147.087357 µm²（约 1064 NAND2 等效门，454 单元） |
| 功耗 | 308.1145 µW（动态 307.2739 + 漏电 0.8406） |

### 7.3 配置B：BF16 (7/8) → FP32 (23/8)

参数设置：

| 参数 | 设置值 | 说明 |
|---|---|---|
| SRC_SIG_WIDTH | 7 | BF16 尾数 |
| SRC_EXP_WIDTH | 8 | BF16 指数 |
| DST_SIG_WIDTH | 23 | FP32 尾数 |
| DST_EXP_WIDTH | 8 | FP32 指数 |

PPA 数据：

| 项目 | 数值 |
|---|---|
| 频率 | 1000 MHz（时钟周期 1.0 ns，slack +0.553898 ns） |
| 面积 | 133.816318 µm²（约 968 NAND2 等效门，417 单元） |
| 功耗 | 279.5652 µW（动态 278.8139 + 漏电 0.7513） |

### 7.4 配置C：FP8 E4M3 (3/4) → FP16 (10/5)

参数设置：

| 参数 | 设置值 | 说明 |
|---|---|---|
| SRC_SIG_WIDTH | 3 | FP8 E4M3 尾数 |
| SRC_EXP_WIDTH | 4 | FP8 E4M3 指数 |
| DST_SIG_WIDTH | 10 | FP16 尾数 |
| DST_EXP_WIDTH | 5 | FP16 指数 |

PPA 数据：

| 项目 | 数值 |
|---|---|
| 频率 | 1000 MHz（时钟周期 1.0 ns，slack +0.744078 ns） |
| 面积 | 62.300159 µm²（约 451 NAND2 等效门，152 单元） |
| 功耗 | 167.5663 µW（动态 167.2059 + 漏电 0.3604） |

### 7.5 时序说明

| 配置 | 时钟约束 | 最大逻辑级数 | 关键路径长度 | Slack | 时序收敛 |
|---|---|---|---:|---:|---|
| A (FP16→FP32) | 1.0 ns | 11 | 0.416966 ns | +0.520137 ns | 通过 |
| B (BF16→FP32) | 1.0 ns | 11 | 0.383352 ns | +0.553898 ns | 通过 |
| C (FP8 E4M3→FP16) | 1.0 ns | 5 | 0.194879 ns | +0.744078 ns | 通过 |

关键路径：`data_i` lane 拆包 → 隐含位拼装 → `count_lz` → 指数偏置加减（直接加法）→ 尾数零填充 → 特殊值 / 上溢下溢优先级 mux → 打包 → 输出寄存器。BF16→FP16 单配置额外做一次有符号比较。

通道局部性证据（`bash scripts/synth.sh/cbb_simd_fp_lane_path_audit.sh`，逐条解析 `cfg*_*/reports/timing_max.rpt` 首条路径）：cfg A/B 第一条关键路径各 12 个单元，其中 11 个组合单元全部落在**同一个** `UNPACK_LANE_LOOP[3].U_CBB_SIMD_FP_UNPACK_LANE` 实例内，顶层只剩终点寄存器（`data_o_reg[117]` / `data_o_reg[115]`）；cfg C 更浅，首条关键路径 6 个单元、5 个组合单元同样落在单个 lane leaf 内（终点 `data_o_reg[57]`）。去握手之后顶层已没有任何成为关键路径的组合门（原先 `ready_i` → 握手门控那条顶层路径随端口一起消失），也不存在跨通道串联逻辑。

结论：3 个配置在 1 GHz 约束下 WNS ≥ 0、TNS = 0、违例路径数 = 0（cfg A/B/C 单元数 454/417/152），本次前端逻辑综合满足目标频率。

### 7.6 结果边界

面积是标准单元面积之和，不包含布线、填充、时钟树和物理利用率。功耗为 Design Compiler 基于设定活动率的无向量估算。数据为单一慢角 + 零线负载模型的前端逻辑综合结果，用于方案比较与基本 PPA 判断，不替代多角 STA、布局布线后时序与功耗 signoff。

**覆盖率口径**：发布口径为 9 格式对全量 merge（90 VDB = 9 配置 × 10 用例），实例与模块定义口径的 Line/Cond/Toggle/Branch/Score 均为 100.00%（顶层 TOGGLE 412/412 位、lane leaf 376/376 位）。单配置 merge 有 8 个配置 TOGGLE 落在 82.33%~98.43%（仅 `bf16_fp16` 单配即 100.00%），缺口全部是**配置相关的恒 0 对象**而非通道耦合：四个比较结果线网 `exp_gt_thresh`/`exp_lt_one`/`exp_lt_ftz`/`denorm_shift_neg` 在纯升级方向上恒不成立（源值不会超过目标上限、不会低于目标 1.0、不会落入 FTZ 窗口、移位量不会为负）；`status_o[8n+5:8n+3]`（inexact/huge/tiny）只在缩位或跨大范围配置翻转；目标 denormal 尾数寄存器的零扩展区（如 BF16→FP32 的 `man_dst_denorm[15:0]`）与移位量高位 `denorm_shift_cnt[7:5]` 同理。这些位在别的配置里必然翻转，跨配置 union 后 TOGGLE 100.00%。逐位清单见 `doc/vr/cbb_simd_fp_unpack_vr.md` §2.2.2。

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

数值保留 6 位小数，与报告一致；WNS ≥ 0 且 TNS = 0 且违例路径数 = 0 判定为「通过」；所有数据必须从 DC 报告逐列解析，禁止手填。

运行方式：`bash scripts/synth.sh/cbb_simd_fp_unpack_syn.sh signoff`（汇总 `output/synth/dc/ssgnp0p9v125c/synthesis_summary_cbb_simd_fp_unpack.log`）；通道数扫描用 `bash scripts/synth.sh/cbb_simd_fp_lane_ppa_sweep.sh sweep`（或 `harvest` 只重解析已有报告），产物另存于 `output/synth/dc/ssgnp0p9v125c/laneSweep_unpack/cfg<X>_L<N>/`，逐点数值与仿射拟合见 `lane_matrix.tsv` / `lane_matrix.log`。
