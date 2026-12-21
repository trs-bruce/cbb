# CBB_SIMD_INT_MINMAX_UG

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

### 1.1 功能

`CBB_SIMD_INT_MINMAX` 是一个 **SIMD 定点逐通道最值选择器**（Per-Lane Min/Max Selector）。
它对两条等宽的 SIMD 定点数据向量 `a`、`b` 执行**逐通道**取最值，每个通道**同时输出**
最小值 `z_min` 与最大值 `z_max`，支持有符号（补码）与无符号两种解释：

```
z_min[i] = min(a[i], b[i])   按 signed_mode 指定的解释
z_max[i] = max(a[i], b[i])   按 signed_mode 指定的解释
```

- 每个通道独立完成"比较 + 选值"，通道间无任何数据交互；
- **双输出同时给出** min 与 max，**无"min/max 二选一"控制输入**（使用方按需取用）；
- 支持 `signed_mode` 运行时组合切换（0=无符号，1=有符号补码）；
- **纯组合逻辑，单周期完成**，无时钟、无使能、无握手、无流水线；
- 在内部完成"比较 + 选择"，**不产生、不消费外部比较标志**；是 `cmp → sel` 级联链的**单级替代实现**。

### 1.2 应用场景

| 场景 | 用法 |
|---|---|
| 定点 CNN 最大池化层（Max Pooling） | 取 `z_max`，对窗口沿做逐通道最大 |
| 最小滤波 / 阈值裁剪 | 取 `z_min` |
| 定点 ReLU（`max(x,0)`） | `a=x`、`b=0`，有符号模式取 `z_max` |
| 逐通道 clamp 上/下界 | `z_min` 与 `z_max` 双路配合 |
| 替代 `cmp → sel` 链 | 与 `cmp_mode=001(>)` + sel 的逐通道 `max(a,b)` 结果等价（见总纲 §7） |

---

## 2. 规格

本节每个规格点以 `DS.MINMAX.XXX.NNN` 命名（TYPE ∈ {FUNC, INTF, CFG, PERF}）。

### 2.1 逐通道同时输出 min 与 max — DS.MINMAX.FUNC.001

每个通道 `i`：`z_min[i] = min(a[i], b[i])`、`z_max[i] = max(a[i], b[i])`，
两路输出同拍有效、互不依赖；`a[i] == b[i]` 时 `z_min[i] == z_max[i]`，无需 `equal` 输出。

### 2.2 双输出等宽数据 — DS.MINMAX.INTF.001

`z_min`、`z_max` 均与 `a`/`b` 等宽，为 `DATA_WIDTH`；输出值是输入切片的**原值**（不做任何
位宽/符号变换，仅重新选路）。通道 `i` 的切片分别为 `z_min[i*DW +: DW]`、`z_max[i*DW +: DW]`。

### 2.3 无 min/max 二选一控制输入 — DS.MINMAX.INTF.002

模块不设"选择输出 min 还是 max"的控制端口；`z_min`/`z_max` 双路最值**同时输出**，
由使用方按需取用。

### 2.4 signed_mode 组合输入（0=无符号，1=有符号补码） — DS.MINMAX.INTF.003

`signed_mode`（1bit，组合输入，运行时切换）控制各通道数值解释：
`signed_mode=0` 按无符号比较取最值；`signed_mode=1` 按有符号补码比较取最值。
输出值**始终为原始切片值**，与解释方式无关——`signed_mode` 只影响"哪一路是 min/max"。

### 2.5 符号偏置 + 无符号比较方案（MSB 翻转，方案 1） — DS.MINMAX.FUNC.002

有符号解释采用总纲 §6.2 **方案 1（MSB 偏置）**：把各通道操作数符号位取反（`^ 2^(DW-1)`），
得到与补码序严格一致的单调递增无符号序，再按无符号比较确定大小关系。`signed_mode` 仅作为
一组异或门的使能，不在运行时切换比较运算符，也无需专用有符号比较器。过程：

```
bias = 2^(DW-1)                       // {1'b1, {(DW-1){1'b0}}}
lt   = signed_mode ? ((a_i ^ bias) < (b_i ^ bias)) : (a_i < b_i)
```

*注：早期文档写法「符号位扩展到 `DW+1` 位后无符号比较」（`{sign,data}`）对正负混符号比较会方向颠倒，已在 Gate 1 审查中定位为设计错误并替换为本方案。*

### 2.6 通道打包：lane0 在 LSB — DS.MINMAX.INTF.004

通道 `i` 的数据切片为 `a[i*DW +: DW]`（`DW = DATA_WIDTH / CH_NUM`），通道 0 固定位于
LSB 侧，与 cmp/sel 的打包约定严格一致。

### 2.7 通道独立性 — DS.MINMAX.FUNC.003

任一通道的 `z_min`/`z_max` 只取决于本通道的 `a[i]`、`b[i]`、`signed_mode`，通道间无任何耦合。

### 2.8 纯组合、单周期完成 — DS.MINMAX.PERF.001

`a`/`b`/`signed_mode` 到 `z_min`/`z_max` 为纯组合路径，单周期完成，无内部寄存器、无内部状态。

### 2.9 参数化校验（编译期） — DS.MINMAX.CFG.001

`DATA_WIDTH >= 1`、`CH_NUM >= 1`、`DATA_WIDTH % CH_NUM == 0` 三者不满足时，
elaboration 期 `$error` 报错并停止编译。

### 2.10 默认参数 — DS.MINMAX.CFG.002

`DATA_WIDTH = 32`、`CH_NUM = 4`（即 `DW=8`）。其余合法配置见 §4。

### 2.11 与 cmp→sel 级联链等价（max） — DS.MINMAX.INTF.005

当上游 `CBB_SIMD_INT_CMP` 配置 `cmp_mode=001(>)` 时，`cmp.z → sel.sel` 级联链的
输出 `z` 恒等于本模块有符号/无符号模式下的 `z_max`（逐通道）。本模块提供该功能的
**单级替代实现**。

---

## 3. 方案分析

### 3.1 方案分析

逐通道最值在实现上有几种主流方法：

1. **比较器 + 两路独立 2:1 MUX（本设计采用）**：每通道一个共享比较单元，
   其比较结果驱动两个 2:1 MUX——`lt`（`a<b`）为真时 `z_min=a`、`z_max=b`，
   否则 `z_min=b`、`z_max=a`。**比较逻辑只算一次**，min/max 双路共享，面积最优。
2. **两个独立减法/比较链**：min 与 max 各自独立比较，逻辑翻倍，不采用。
3. **查找表/译码实现**：逐通道 2 输入最值场景不必要，不采用。

**结论**：采用方案 1（共享比较 + 双 MUX），每通道逻辑约等于"1 个比较器 + 2 个 2:1 MUX"，
面积/功耗随通道数线性增长，时延恒定一层。

### 3.2 核心实现

对每个通道 `i`（`DW = DATA_WIDTH / CH_NUM`）：

```
wire logic [DW-1:0] a_i = a[i*DW +: DW];
wire logic [DW-1:0] b_i = b[i*DW +: DW];
wire logic [DW-1:0] bias = {1'b1, {(DW-1){1'b0}}};    // 2^(DW-1)
wire logic          lt   = signed_mode ? ((a_i ^ bias) < (b_i ^ bias)) : (a_i < b_i);

assign z_min[i*DW +: DW] = lt ? a_i : b_i;   // a<b 时取 a
assign z_max[i*DW +: DW] = lt ? b_i : a_i;   // a<b 时取 b
```

- `signed_mode=1` 时 `(a_i ^ bias) < (b_i ^ bias)` 即补码 `a_i < b_i`（MSB 翻转得到单调递增的无符号序）；
  `=0` 时直接无符号比较。校验：`-8(0xF8)^0x80=0x78 < 16(0x10)^0x80=0x90`（真，-8<16）✓。
- 相等时 `lt=0`，`z_min`/`z_max` 都为 `b_i`，而 `a_i == b_i`，两路输出自然一致（满足 DS.MINMAX.FUNC.001）。
- 输出值是切片的**原值**：min/max 只是把 `a_i` 或 `b_i` 原样送出（满足 DS.MINMAX.INTF.001）。

### 3.3 符号处理

`signed_mode` 只参与比较方向的判定，不改变输出数值。符号偏置仅发生在一组
`DW` 位异或门的输入侧，无寄存器、走组合路径。

---

## 4. 配置参数

| Parameter | Range | Default | Description |
|-----------|-------|---------|-------------|
| `DATA_WIDTH` | `[1, ∞)`，须被 `CH_NUM` 整除 | 32 | 数据总线总位宽（`a`/`b`/`z_min`/`z_max`） |
| `CH_NUM` | `[1, ∞)`，`DATA_WIDTH % CH_NUM == 0` | 4 | 通道数（固定参数，实例化时确定） |

推导量：`DW = DATA_WIDTH / CH_NUM`。

---

## 5. 接口

| Signal Name | Width | I/O | Clock Domain | Description |
|-------------|-------|-----|--------------|-------------|
| `a` | `DATA_WIDTH` | I | - | 操作数 A |
| `b` | `DATA_WIDTH` | I | - | 操作数 B |
| `signed_mode` | 1 | I | - | 0=无符号，1=有符号补码 |
| `z_min` | `DATA_WIDTH` | O | - | 各通道最小值（等宽数据） |
| `z_max` | `DATA_WIDTH` | O | - | 各通道最大值（等宽数据） |

- 纯组合、无时钟域：本模块不带时钟/复位端口，`z_min`/`z_max` 为组合输出。
- 通道 `i` 的切片：`a[i*DW +: DW]`、`b[i*DW +: DW]`、`z_min[i*DW +: DW]`、`z_max[i*DW +: DW]`。

---

## 6. 时序图

> 纯组合模块，无时钟。波形体现 `a`/`b`/`signed_mode` 变化 → `z_min`/`z_max` 同拍（组合）跟随。

### 6.1 逐通道 min/max 时序（DATA_WIDTH=32, CH_NUM=4, DW=8）

`a`/`b` 恒定、`signed_mode` 0→1→0→1 反复切换，验证有符号解释下最值方向改变。图中总线值为 32bit 十六进制
（lane3..lane0 从高位到低位）：`a=0x10_F8_7F_00`（lane3=0x10, lane2=0xF8, lane1=0x7F, lane0=0x00）、
`b=0x20_10_7F_00`。除 lane2 外各通道最值方向与 signed_mode 无关；lane2（0xF8 vs 0x10）随符号解释翻转：

| 通道 | 无符号 min/max | 有符号 min/max |
|---|---|---|
| lane0 `0x00` vs `0x00` | 0x00 / 0x00 | 0x00 / 0x00 |
| lane1 `0x7F` vs `0x7F` | 0x7F / 0x7F | 0x7F / 0x7F |
| lane2 `0xF8` vs `0x10` | 0x10 / 0xF8 | **0xF8 / 0x10** |
| lane3 `0x10` vs `0x20` | 0x10 / 0x20 | 0x10 / 0x20 |

![逐通道 min/max 时序](figures/cbb_simd_int_minmax_wave_1.png)

### 6.2 定点 ReLU（z_max(x,0)）与 cmp→sel 等价链

`a=x`、`b=0`、`signed_mode=1` 取 `z_max`，得到逐通道 `max(x,0)`；亦可由 `cmp(x,0)
cmp_mode=001(>)` → `sel(x,0)` 等价实现。图中 `x=0x10_F8_7F_00`（lane2=-8）：有符号模式下
ReLU 输出 `z_max` 将 lane2（负）裁剪为 0：

![定点 ReLU via z_max](figures/cbb_simd_int_minmax_wave_2.png)

---

## 7. PPA

| Config | DATA_WIDTH | CH_NUM | 说明 |
|--------|-----------|--------|------|
| A（最简） | 8  | 1 | 单通道最小配置 |
| B（默认） | 32 | 4 | 默认配置 |
| C（宽总线） | 128 | 8 | 多通道宽总线 |
| D（DW=1 边界） | 8  | 8 | 单 bit 通道边界 |

### 7.1 配置 A：单通道最小配置（DATA_WIDTH=8, CH_NUM=1）

**Parameter Settings:**

| Parameter | Value | Description |
|-----------|-------|-------------|
| DATA_WIDTH | 8    | 数据总线总位宽 |
| CH_NUM     | 1    | 单通道 |

**PPA Data:**

| Item       | Value  |
|------------|--------|
| 组合时延（Frequency N/A） | 0.35ns（DW=8，单通道） |
| Area       | 8.06 µm² |
| Power      | 10.49 µW（动态）+ 39.16 nW（漏电） |

### 7.2 配置 B：默认配置（DATA_WIDTH=32, CH_NUM=4）

**Parameter Settings:**

| Parameter | Value | Description  |
|-----------|-------|--------------|
| DATA_WIDTH | 32   | 数据总线总位宽 |
| CH_NUM     | 4    | 四通道默认配置 |

**PPA Data:**

| Item       | Value  |
|------------|--------|
| 组合时延（Frequency N/A） | 0.34ns（DW=8，四通道） |
| Area       | 32.62 µm² |
| Power      | 41.43 µW（动态）+ 158.58 nW（漏电） |

### 7.3 配置 C：宽总线多通道（DATA_WIDTH=128, CH_NUM=8）

**Parameter Settings:**

| Parameter  | Value | Description |
|------------|-------|-------------|
| DATA_WIDTH | 128   | 数据总线总位宽 |
| CH_NUM     | 8     | 八通道宽总线 |

**PPA Data:**

| Item       | Value  |
|------------|--------|
| 组合时延（Frequency N/A） | 0.64ns（DW=16，八通道） |
| Area       | 128.66 µm² |
| Power      | 172.87 µW（动态）+ 633.59 nW（漏电） |

### 7.4 配置 D：DW=1 边界配置（DATA_WIDTH=8, CH_NUM=8）

**Parameter Settings:**

| Parameter  | Value | Description |
|------------|-------|-------------|
| DATA_WIDTH | 8     | 数据总线总位宽 |
| CH_NUM     | 8     | 单 bit 通道 |

**PPA Data:**

| Item       | Value  |
|------------|--------|
| 组合时延（Frequency N/A） | 0.07ns（DW=1，八通道） |
| Area       | 5.25 µm² |
| Power      | 6.38 µW（动态）+ 24.60 nW（漏电） |

> 综合使用 tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c（SS, 0.9V, 125°C）库，DC Ultra (W-2024.09-SP3)。四者均为纯组合逻辑，sequential cells = 0。面积随通道/总线位宽近似线性增长（32/4 → 128/8 约 4×，DW 同时翻倍使比较器/MUX 位宽增长），功率同趋势；组合时延随 DW 略增（DW=8 约 0.34–0.35ns、DW=16 约 0.64ns、DW=1 最小 0.07ns）。

### 7.5 时序说明

纯组合路径：`a`/`b`/`signed_mode` → `z_min`/`z_max`，逻辑深度为"一层比较器 + 一层 2:1 MUX"
（实际综合中比较器与 MUX 可深度优化）。任意 DATA_WIDTH 下单位通道时延不变（比较/MUX 深度恒定，
每通道结构一致）；DW 为主要时延因子（DW=8≈0.35ns、DW=16≈0.64ns、DW=1≈0.07ns），
总线宽度（通道数）只影响面积/功耗，不影响组合路径深度。