# CBB_SIMD_FP_MINMAX_UG

---

## 目录

- [1. 功能及应用场景](#1-功能及应用场景)
- [2. 规格](#2-规格)
- [3. 方案分析](#3-方案分析)
- [4. 配置参数](#4-配置参数)
- [5. 接口](#5-接口)
- [6. 时序图](#6-时序图)
- [7. PPA](#7-ppa)
- [8. 实现与验证结果](#8-实现与验证结果)

---

## 1. 功能及应用场景

`cbb_simd_fp_minmax` 是一款 SIMD 浮点逐通道最值选择器。模块接收两组 SIMD 浮点向量输入，对每个通道内的两个浮点操作数进行独立比较，并根据运行时控制信号选择输出逐通道最小值或最大值。

模块支持 FP32、FP64、FP16、FP8、BF16、FP4 六类浮点格式，其中 FP8 支持 E4M3/E5M2 子格式，FP4 固定采用 E2M1。模块能够按照所选格式正确处理普通数、零、Subnormal，以及该格式实际定义的 NaN/无穷大等特殊值。对于具有 NaN 编码的格式，模块支持两种可配置处理策略：

- **NaN 传播模式**：任一输入操作数为 NaN 时，该通道输出对应输入 NaN，并传播其 payload；当两个输入均为 NaN 时，固定优先传播 A 输入的 NaN payload。若格式区分 sNaN/qNaN，则 sNaN 输出时 quiet 化，并保留除 quiet bit 外可表示的 payload。
- **NaN 忽略模式**：当仅一个输入为 NaN 时，输出另一个非 NaN 操作数；当两个输入均为 NaN 时，固定优先传播 A 输入的 NaN payload。

模块面向并行浮点数据通路设计，可作为浮点归约树、池化单元和归一化预处理单元的基础 CBB。

典型应用场景包括：

1. **浮点 CNN 池化层**
   - 支持 Max Pooling 中的逐通道最大值选择；
   - 可通过级联多个本模块构建多输入最大值归约树。

2. **浮点注意力机制最值归一化**
   - 用于 Attention/Softmax 前的最大值归约；
   - 支持计算 `x - max(x)` 前所需的最大值，以提升指数运算的数值稳定性。

3. **通用 SIMD 浮点最值运算**
   - 支持向量化 MIN/MAX；
   - 可作为神经网络、DSP 和并行数值计算数据通路中的基础比较选择单元。

---

## 2. 规格

每条规格以 DS 点编号标识，命名规则为 `DS.SIMD_FP_MINMAX.[TYPE].[SPEC_ID]`。TYPE 按规格类型取值：`INTF`（接口）、`CFG`（配置）、`FUNC`（功能）、`PERF`（性能）。各 TYPE 的 `SPEC_ID` 独立从 `001` 开始递增。

### 2.1 规格汇总

| DS编号 | 类型 | 简述 |
|---|---|---|
| DS.SIMD_FP_MINMAX.INTF.001 | INTF | SIMD 浮点向量数据输入/输出接口 |
| DS.SIMD_FP_MINMAX.INTF.002 | INTF | MIN/MAX 运行时控制接口 |
| DS.SIMD_FP_MINMAX.INTF.003 | INTF | NaN 处理模式运行时控制接口 |
| DS.SIMD_FP_MINMAX.CFG.001 | CFG | SIMD 通道数量参数化配置 |
| DS.SIMD_FP_MINMAX.CFG.002 | CFG | 浮点格式选择及内部字段参数映射 |
| DS.SIMD_FP_MINMAX.FUNC.001 | FUNC | SIMD 逐通道浮点最小值/最大值选择 |
| DS.SIMD_FP_MINMAX.FUNC.002 | FUNC | 支持六类浮点格式，FP8=E4M3/E5M2，FP4=E2M1 |
| DS.SIMD_FP_MINMAX.FUNC.003 | FUNC | 正常浮点数值大小比较 |
| DS.SIMD_FP_MINMAX.FUNC.004 | FUNC | NaN 传播及输入 payload 保留 |
| DS.SIMD_FP_MINMAX.FUNC.005 | FUNC | NaN 忽略模式处理 |
| DS.SIMD_FP_MINMAX.FUNC.006 | FUNC | `+0/-0` 特殊值处理 |
| DS.SIMD_FP_MINMAX.FUNC.007 | FUNC | `+Inf/-Inf` 特殊值处理 |
| DS.SIMD_FP_MINMAX.FUNC.008 | FUNC | 相等操作数处理 |
| DS.SIMD_FP_MINMAX.PERF.001 | PERF | 组合式逐通道并行比较与选择数据通路 |

---

### 2.2 SIMD 浮点向量数据接口 — DS.SIMD_FP_MINMAX.INTF.001

模块提供两组 SIMD 浮点输入向量 `a`、`b` 和一组 SIMD 浮点输出向量 `y`。

设：

- `LANE_NUM` 为 SIMD 通道数量；
- `FP_WIDTH` 为单通道浮点数据位宽；

则：

`DATA_WIDTH = LANE_NUM × FP_WIDTH`

输入、输出总位宽均为 `DATA_WIDTH`。第 `i` 个 SIMD 通道对应：

```text
a[(i+1)*FP_WIDTH-1 : i*FP_WIDTH]
b[(i+1)*FP_WIDTH-1 : i*FP_WIDTH]
y[(i+1)*FP_WIDTH-1 : i*FP_WIDTH]
```

---

### 2.3 MIN/MAX 运行时选择 — DS.SIMD_FP_MINMAX.INTF.002

模块提供 1 bit 运行时控制信号 `op`：

- `op = 1'b0`：MIN；
- `op = 1'b1`：MAX。

`op` 对同一次输入向量中的所有 SIMD 通道同时生效。

---

### 2.4 NaN 模式运行时选择 — DS.SIMD_FP_MINMAX.INTF.003

模块提供 1 bit NaN 处理模式控制信号 `nan_mode`：

- `nan_mode = 1'b0`：忽略单 NaN；
- `nan_mode = 1'b1`：传播 NaN。

`nan_mode` 对同一次输入向量中的所有 SIMD 通道同时生效。

---

### 2.5 SIMD 通道数量参数化 — DS.SIMD_FP_MINMAX.CFG.001

模块支持 SIMD 通道数量参数化配置。

`LANE_NUM` 应为大于等于 1 的整数。模块内部生成 `LANE_NUM` 份相互独立的浮点比较与选择逻辑，各通道并行执行。

所有 SIMD 通道采用相同的浮点格式、`op` 控制和 `nan_mode` 控制。

---

### 2.6 浮点格式选择及内部字段参数映射 — DS.SIMD_FP_MINMAX.CFG.002

模块通过静态参数 `FP_FORMAT` 选择浮点格式。为避免 `FP_FORMAT` 与位宽参数出现非法组合，`FP_WIDTH`、`EXP_WIDTH`、`FRAC_WIDTH` 不作为外部独立配置参数，而由 `FP_FORMAT` 在 RTL 内部自动推导。

`FP_FORMAT` 支持以下取值：

| FP_FORMAT | 类别 | 总位宽 | 指数位宽 | 尾数字段位宽 | NaN | Inf | 说明 |
|---|---|---:|---:|---:|---|---|---|
| FP64 | FP64 | 64 | 11 | 52 | 支持 | 支持 | IEEE binary64 |
| FP32 | FP32 | 32 | 8 | 23 | 支持 | 支持 | IEEE binary32 |
| FP16 | FP16 | 16 | 5 | 10 | 支持 | 支持 | IEEE binary16 |
| BF16 | BF16 | 16 | 8 | 7 | 支持 | 支持 | BFloat16 |
| FP8_E4M3 | FP8 | 8 | 4 | 3 | 支持 | 不支持 | FP8 E4M3 |
| FP8_E5M2 | FP8 | 8 | 5 | 2 | 支持 | 支持 | FP8 E5M2 |
| FP4_E2M1 | FP4 | 4 | 2 | 1 | 不支持 | 不支持 | FP4 E2M1，指数偏置为 1 |

说明：

1. 产品规格中的“六种浮点格式”按 FP64、FP32、FP16、FP8、BF16、FP4 六类统计，其中 FP8 支持 E4M3/E5M2 两种子格式；
2. FP4 固定采用 E2M1，不再提供独立 `FP4_FORMAT` 配置；
3. FP4-E2M1 按有限值格式处理，不保留 NaN/Inf 编码，因此 NaN/Inf 相关规格在 `FP_FORMAT=FP4_E2M1` 时不适用；
4. 各格式的 Subnormal 行为按对应格式定义直接实现，不提供 `SUPPORT_SUBNORMAL` 开关；
5. `FP_WIDTH`、`EXP_WIDTH`、`FRAC_WIDTH` 作为 RTL 内部 `localparam` 或等效常量由 `FP_FORMAT` 唯一映射得到。

---

### 2.7 SIMD 逐通道浮点最值选择 — DS.SIMD_FP_MINMAX.FUNC.001

模块应对输入向量 `a` 与 `b` 的对应 SIMD 通道独立执行浮点比较，并由 `op` 选择输出最小值或最大值。

对于第 `i` 个通道：

- `op = 1'b0`：`y[i] = min(a[i], b[i])`；
- `op = 1'b1`：`y[i] = max(a[i], b[i])`。

不同 SIMD 通道之间不存在数据依赖，各通道并行完成比较与选择。

---

### 2.8 支持六类浮点格式 — DS.SIMD_FP_MINMAX.FUNC.002

模块应支持以下六类浮点格式：

- FP64；
- FP32；
- FP16；
- BF16；
- FP8：支持 E4M3、E5M2 两种子格式；
- FP4：固定采用 E2M1。

同一模块实例使用统一的 `FP_FORMAT` 静态配置，不支持在同一实例的不同 lane 中混用不同浮点格式。

各格式的特殊值处理应服从实际编码能力：

- FP64/FP32/FP16/BF16：支持 NaN、Inf、零及 Subnormal；
- FP8-E4M3：支持 NaN，不支持 Inf；
- FP8-E5M2：支持 NaN 和 Inf；
- FP4-E2M1：支持零、Subnormal 和有限正规数，不定义 NaN/Inf 编码。

当 `FP_FORMAT=FP4_E2M1` 时，`nan_mode` 为无效控制输入，其取值不影响 `y`。

因此，NaN 传播/忽略控制仅对具有 NaN 编码的格式生效；FP4-E2M1 下全部合法 4 bit 编码均按 E2M1 数值规则解释，不进行 NaN 检测。

---

### 2.9 浮点普通数比较 — DS.SIMD_FP_MINMAX.FUNC.003

对于两个非 NaN 浮点操作数，模块应按照浮点数值大小关系进行比较，不得直接将完整浮点编码按无符号整数比较。

比较逻辑应正确处理：

- 正数与正数；
- 负数与负数；
- 正数与负数；
- 相同数值；
- Subnormal（按所选格式定义处理）；
- 零；
- 无穷大（仅对定义 Inf 编码的浮点格式适用）。

对于普通非 NaN 输入：

- MIN 模式输出数值较小的操作数；
- MAX 模式输出数值较大的操作数。

---

### 2.10 NaN 检测与传播模式 — DS.SIMD_FP_MINMAX.FUNC.004

对于具有 NaN 编码的浮点格式，模块应识别输入 NaN。当 `nan_mode = 1'b1` 时采用 NaN 传播模式，并传播输入 NaN 的 payload，而不是生成固定 canonical NaN。

| A | B | 输出 |
|---|---|---|
| 非 NaN | 非 NaN | 正常 MIN/MAX 结果 |
| NaN | 非 NaN | A 的 NaN |
| 非 NaN | NaN | B 的 NaN |
| NaN | NaN | A 的 NaN（A 优先） |

NaN 输出规则：

1. 单 NaN 时，输出该 NaN 输入，并保留其 sign 和可表示的 payload；
2. 双 NaN 时固定采用 A 优先，传播 A 的 NaN payload，以保证 RTL 与验证结果确定；
3. 若所选格式区分 sNaN/qNaN，则 sNaN 在输出时转换为 qNaN，除 quiet bit 外其余可表示 payload 位保持不变；
4. 对 FP8-E4M3 等 payload 空间受限的格式，仅传播该格式能够保留的 NaN 信息；
5. FP4-E2M1 不定义 NaN 编码，因此本规格在 `FP_FORMAT=FP4_E2M1` 时不适用。

---

### 2.11 NaN 忽略模式 — DS.SIMD_FP_MINMAX.FUNC.005

对于具有 NaN 编码的浮点格式，当 `nan_mode = 1'b0` 时采用 NaN 忽略模式：

| A | B | 输出 |
|---|---|---|
| 非 NaN | 非 NaN | 正常 MIN/MAX 结果 |
| NaN | 非 NaN | B |
| 非 NaN | NaN | A |
| NaN | NaN | A 的 NaN（A 优先） |

说明：

1. 单 NaN 时跳过 NaN，直接输出另一非 NaN 操作数；
2. 双 NaN 时无法得到有效数值，固定传播 A 的 NaN payload；
3. 双 NaN 时若 A 为 sNaN，则按 NaN 传播规则 quiet 化，同时保留可表示 payload；
4. FP4-E2M1 不定义 NaN 编码，因此本规格在 `FP_FORMAT=FP4_E2M1` 时不适用。

---

### 2.12 零值处理 — DS.SIMD_FP_MINMAX.FUNC.006

模块应正确识别 `+0` 与 `-0`。

当两个输入数值均为零但符号不同，应采用：

- MIN 模式：`min(+0, -0) = -0`
- MAX 模式：`max(+0, -0) = +0`


---

### 2.13 无穷大处理 — DS.SIMD_FP_MINMAX.FUNC.007

对于定义 Inf 编码的格式，模块应正确识别正无穷大 `+Inf` 和负无穷大 `-Inf`。FP8-E4M3 与 FP4-E2M1 不定义 Inf 编码，因此本规格对这两种格式不适用。

正常比较关系应满足：

`-Inf < finite number < +Inf`

因此：

- MIN 模式下，`-Inf` 应优先作为较小值输出；
- MAX 模式下，`+Inf` 应优先作为较大值输出。

---

### 2.14 相等操作数处理 — DS.SIMD_FP_MINMAX.FUNC.008

当两个非 NaN 输入数值相等时，输出数值必须保持正确。

对于两个编码完全相同的普通浮点数，可直接输出任一输入。

对于数值相同但编码存在允许差异的情况，例如 `+0` 与 `-0`，应按对应特殊值规则处理。

---

### 2.15 组合数据通路 — DS.SIMD_FP_MINMAX.PERF.001

基础实现采用纯组合的逐通道并行比较与选择数据通路。

当 `a`、`b`、`op`、`nan_mode` 稳定后，`y` 在组合传播延迟 `t_pd` 后稳定。

基础版本不引入内部流水寄存器，不要求多周期运算。

若后续为提高高位宽或高频配置的时序性能而增加流水寄存器，应作为独立流水化版本或新增配置规格定义其流水级数和接口延迟。

---

## 3. 方案分析

### 3.1 原理分析

SIMD 浮点逐通道 MIN/MAX 的核心功能由两部分组成：

1. 浮点比较；
2. 根据比较结果和 MIN/MAX 模式进行数据选择。

对于第 `i` 个 SIMD 通道，功能可表示为：

- MIN：`y[i] = min(a[i], b[i])`
- MAX：`y[i] = max(a[i], b[i])`

实现时还必须按照当前 `FP_FORMAT` 的编码能力，优先处理 NaN、零、Inf 等特殊值；仅当所选格式定义对应特殊值编码时，相关检测与处理逻辑才生效。

---

### 3.2 主流实现方案对比

#### 方案一：完整解码后转内部标准格式比较

将不同 FP 格式全部解码为统一的内部浮点表示，再执行统一比较。

**优点：**

- 比较逻辑统一；
- 易于扩展更多格式；
- 特殊值语义集中处理。

**缺点：**

- 解码和重编码逻辑较复杂；
- 面积和组合路径较大；
- 对单纯 MIN/MAX 功能而言存在不必要的数据转换。

---

#### 方案二：按格式直接解析符号位、指数域和尾数域比较

针对当前配置的浮点格式，直接解析：

- Sign；
- Exponent；
- Fraction。

先判断特殊值，再根据符号和幅值完成比较。

**优点：**

- 不需要完整浮点运算单元；
- 逻辑路径明确；
- 面积较小；
- 适合参数化 SIMD 并行复制；
- 易于支持 FP64/FP32/FP16/BF16/FP8/FP4。

**缺点：**

- 需要为不同 `FP_FORMAT` 建立准确的内部字段映射；
- 不同格式对 NaN/Inf 的编码能力不同，特殊值检测逻辑需要按格式生成。

---

#### 方案三：复用独立浮点比较器 CBB，再接 SIMD MUX

每个 SIMD lane 调用独立浮点比较器获得：

- `lt`
- `gt`
- `eq`
- `unordered`

再利用 MIN/MAX 和 NaN 模式控制多路选择器输出 A 或 B。

**优点：**

- 模块复用性高；
- Comparator 和 Selector 职责清晰；
- 易于验证；
- 便于与已有浮点比较器和 SIMD MUX CBB 共享实现。

**缺点：**

- 如果比较器输出的多个标志在本模块中未全部使用，可能产生轻微冗余；
- 跨 CBB 层次可能影响综合工具对逻辑的进一步压缩。

---

### 3.3 本设计选用方案

本设计推荐采用：

**“方案二为核心比较原理 + 方案三的模块化结构”**

即：

1. 每个 SIMD lane 内部使用按格式字段解析的浮点比较逻辑；
2. 比较逻辑生成该 lane 的大小关系和特殊值判定结果；
3. 通过 MIN/MAX 选择逻辑决定输出 A 或 B；
4. NaN 特殊值处理优先级高于普通数比较；
5. 多个 lane 完全并行复制。

该方案可兼顾：

- 面积；
- 时序；
- 参数化；
- 模块复用；
- 可验证性。

---

### 3.4 单通道核心数据通路

单个 SIMD lane 的逻辑流程如下：

```text
                +----------------------+
a_lane -------->|                      |
                | 浮点字段解析/特殊值检测 |
b_lane -------->|                      |
                +----------+-----------+
                           |
                           v
                +----------------------+
                |   NaN / Inf / Zero   |
                |     优先处理逻辑      |
                +----------+-----------+
                           |
                           v
                +----------------------+
                |    浮点大小比较器     |
                | lt / gt / eq / unord |
                +----------+-----------+
                           |
                           v
                +----------------------+
 op ----------->|                      |
 nan_mode ----->|     最值选择逻辑      |
                +----------+-----------+
                           |
                           v
                        y_lane
```

---

### 3.5 普通浮点比较方法

对于两个非 NaN 操作数：

#### 3.5.1 符号不同

若 A 与 B 符号不同：

- A 为负、B 为正：`A < B`；
- A 为正、B 为负：`A > B`。

零值需要进入专门的 `+0/-0` 处理逻辑。

#### 3.5.2 均为正数

比较指数和尾数拼接后的幅值：

- 指数较大者数值较大；
- 指数相等时，尾数较大者数值较大。

#### 3.5.3 均为负数

负数大小关系与绝对值大小相反：

- 幅值更大者实际数值更小；
- 幅值更小者实际数值更大。

---

### 3.6 MIN/MAX 选择逻辑

在不存在 NaN 特殊处理的情况下，可根据比较结果进行选择。

#### MIN 模式

| 比较结果 | 输出 |
|---|---|
| A < B | A |
| A > B | B |
| A = B | 按相等值规则处理 |

#### MAX 模式

| 比较结果 | 输出 |
|---|---|
| A < B | B |
| A > B | A |
| A = B | 按相等值规则处理 |

---

### 3.7 NaN 处理优先级

每个 SIMD lane 建议按照以下优先级执行：

```text
1. 根据 FP_FORMAT 判断当前格式是否定义 NaN 编码
2. 若支持 NaN，则检测 A/B 是否为 NaN
3. 若存在 NaN：
   3.1 nan_mode=1：传播 NaN 输入的 payload；双 NaN 时 A 优先
   3.2 nan_mode=0：单 NaN 输出另一非 NaN 数；双 NaN 时传播 A 的 payload
   3.3 若输入为 sNaN 且格式区分 qNaN/sNaN，则输出时 quiet 化并保留可表示 payload
4. 若无 NaN：
   4.1 按所选格式检测 ±0 / ±Inf 等特殊值
   4.2 执行普通浮点比较
5. 根据 op 选择 MIN 或 MAX 输出
```

---

### 3.8 SIMD 并行结构

假设 `LANE_NUM = N`，模块内部生成 N 份相互独立的 lane 比较选择逻辑：

```text
a[0] ----\
          >---- lane_minmax[0] ----> y[0]
b[0] ----/

a[1] ----\
          >---- lane_minmax[1] ----> y[1]
b[1] ----/

...

a[N-1] --\
          >---- lane_minmax[N-1] --> y[N-1]
b[N-1] --/
```

所有 lane 共用：

- `op`
- `nan_mode`
- 浮点格式配置

因此各通道可并行完成比较与选择，输出在组合传播延迟后稳定。

---

### 3.9 CNN Max Pooling 示例

输入：

```text
A = [1.2, 5.0, -1.0, 8.0]
B = [3.5, 2.0, -4.0, 9.0]
op = MAX
```

输出：

```text
Y = [3.5, 5.0, -1.0, 9.0]
```

多个 `cbb_simd_fp_minmax` 可继续级联，形成更大窗口的最大值归约树。

---

### 3.10 Attention/Softmax 最大值归约示例

对于向量：

```text
X = [1000.0, 1001.0, 1002.0, 999.0]
```

可使用多级 MAX 归约得到：

```text
X_MAX = 1002.0
```

随后其他计算单元执行：

```text
X' = X - X_MAX
```

得到：

```text
[-2.0, -1.0, 0.0, -3.0]
```

本 CBB 负责其中的浮点最大值比较与选择，不负责减法、指数和除法计算。

---

## 4. 配置参数

| 参数 | 配置范围 | 默认值 | 描述 |
|------|----------|--------|------|
| LANE_NUM | ≥ 1 | 4 | SIMD 通道数量 |
| FP_FORMAT | FP64/FP32/FP16/BF16/FP8_E4M3/FP8_E5M2/FP4_E2M1 | FP32 | 浮点格式选择 |

说明：

1. `FP_WIDTH`、`EXP_WIDTH`、`FRAC_WIDTH` 不作为用户配置参数，由 `FP_FORMAT` 在 RTL 内部唯一推导；
2. FP8 子格式直接编码在 `FP_FORMAT` 中，不再设置独立 `FP8_FORMAT` 参数；
3. FP4 固定使用 E2M1，不再设置独立 `FP4_FORMAT` 参数；
4. 不提供 `SUPPORT_SUBNORMAL` 参数，各格式按其本身的 Subnormal 定义实现；
5. 不提供 `DEFAULT_NAN` 参数；需要输出 NaN 时传播对应输入 NaN 的 payload，双 NaN 固定 A 优先；
6. `DATA_WIDTH` 为内部派生量：`DATA_WIDTH = LANE_NUM * FP_WIDTH`；
7. `op` 和 `nan_mode` 为运行时控制信号，不作为静态参数。

---

本 CBB 仅输出逐通道最值数据结果，不输出 IEEE 754 异常状态标志；sNaN quiet 化不产生独立异常输出。

---

## 5. 接口

基础版本为纯组合 CBB，不使用 `clk` 和 `rst_n`。

| 信号名 | 位宽 | I/O | 时钟域 | 描述 |
|--------|------|-----|--------|------|
| a | LANE_NUM×FP_WIDTH | I | - | SIMD 浮点输入向量 A |
| b | LANE_NUM×FP_WIDTH | I | - | SIMD 浮点输入向量 B |
| op | 1 | I | - | MIN/MAX 选择：0=MIN，1=MAX |
| nan_mode | 1 | I | - | NaN 策略：0=忽略单 NaN，1=传播 NaN |
| y | LANE_NUM×FP_WIDTH | O | - | SIMD 逐通道最值输出 |

### 5.1 SIMD 数据排列

采用低位对应低编号 lane 的方式：

```text
a[(i+1)*FP_WIDTH-1 : i*FP_WIDTH] = a_lane[i]
b[(i+1)*FP_WIDTH-1 : i*FP_WIDTH] = b_lane[i]
y[(i+1)*FP_WIDTH-1 : i*FP_WIDTH] = y_lane[i]
```

其中：

`i = 0 ... LANE_NUM-1`

---

## 6. 时序图

基础版本采用纯组合数据通路，不依赖时钟。

典型时序关系如下：

```text
a          === A0 ===== A1 ===== A2 =====
b          === B0 ===== B1 ===== B2 =====
op         === MAX ==== MIN ==== MAX ====
nan_mode   === IGN ==== PROP === IGN ====
y          ---- Y0 ----- Y1 ----- Y2 -----
             <t_pd>   <t_pd>   <t_pd>
```

说明：

1. 当 `a`、`b`、`op` 或 `nan_mode` 发生变化后，`y` 在组合传播延迟 `t_pd` 后更新；
2. 基础版本不引入内部流水寄存器；
3. 上层同步系统使用本 CBB 时，应由外部寄存器或接口时序保证组合路径建立时间要求。

### 6.1 普通 MAX 示例

```text
a_lane      1.5 --------
b_lane      2.5 --------
op          1(MAX) -----
nan_mode    0 ----------
y_lane      ---- 2.5 ---
```

说明：当两个输入均为非 NaN 时，结果与 `nan_mode` 的取值无关。

### 6.2 单 NaN 忽略示例

```text
a_lane      NaN --------
b_lane      3.5 --------
op          1(MAX) -----
nan_mode    0(IGNORE) --
y_lane      ---- 3.5 ---
```

### 6.3 单 NaN 传播示例

```text
a_lane      NaN --------
b_lane      3.5 --------
op          1(MAX) -----
nan_mode    1(PROP) ----
y_lane      ---- NaN_A(payload保持) ---
```

---

## 7. PPA

以下数据由 Synopsys Design Compiler W-2024.09-SP3 于 2026-09-09 实测。目标库为 `tcbn12ffcllbwp7d5t16p96cpdssgnp0p9v125c.db`，对全部输入到输出施加 0.95 ns 最大路径预算，输入转换时间为 0.05 ns，输出负载为 0.01 pF。由于基础版本为纯组合 CBB，其直接时序指标为最大传播延迟 `t_pd`；“等效可支持频率”按 `1/t_pd` 估算，不代表布局布线后的 signoff Fmax。

功耗为向量无关早期估算，输入静态概率为 0.5、toggle rate 为 0.1；总功耗为动态功耗与单元漏电功耗之和。

### 7.1 配置A：FP32 × 4 Lane 基础 SIMD 模式

**参数设置：**

| 参数 | 设置值 | 说明 |
|------|--------|------|
| LANE_NUM | 4 | 4 路 SIMD |
| FP_FORMAT | FP32 | IEEE 单精度浮点 |

**PPA 数据：**

| 项目 | 数值 |
|------|------|
| 最大传播延迟 `t_pd` | 0.71 ns |
| 等效可支持频率 | 1408.45 MHz |
| 路径 slack | 0.24 ns（MET） |
| 单元数 | 1194 |
| 面积 | 199.295999 µm² |
| 动态功耗 | 210.3711 µW |
| 漏电功耗 | 1.2641 µW |
| 总功耗估算 | 211.6352 µW |

---

### 7.2 配置B：FP16 × 16 Lane AI 池化模式

**参数设置：**

| 参数 | 设置值 | 说明 |
|------|--------|------|
| LANE_NUM | 16 | 16 路 SIMD |
| FP_FORMAT | FP16 | IEEE 半精度浮点 |

**PPA 数据：**

| 项目 | 数值 |
|------|------|
| 最大传播延迟 `t_pd` | 0.55 ns |
| 等效可支持频率 | 1818.18 MHz |
| 路径 slack | 0.40 ns（MET） |
| 单元数 | 2468 |
| 面积 | 421.770238 µm² |
| 动态功耗 | 426.5256 µW |
| 漏电功耗 | 2.6393 µW |
| 总功耗估算 | 429.1649 µW |

---

### 7.3 配置C：FP8 × 32 Lane 高并行 AI 模式

**参数设置：**

| 参数 | 设置值 | 说明 |
|------|--------|------|
| LANE_NUM | 32 | 32 路 SIMD |
| FP_FORMAT | FP8_E4M3 | FP8 E4M3 |

**PPA 数据：**

| 项目 | 数值 |
|------|------|
| 最大传播延迟 `t_pd` | 0.40 ns |
| 等效可支持频率 | 2500.00 MHz |
| 路径 slack | 0.55 ns（MET） |
| 单元数 | 2501 |
| 面积 | 465.546238 µm² |
| 动态功耗 | 428.1793 µW |
| 漏电功耗 | 2.8589 µW |
| 总功耗估算 | 431.0382 µW |

---

### 7.4 时序说明

综合实测的关键组合路径为：

```text
输入
  ↓
浮点特殊值检测
  ↓
符号/指数/尾数比较
  ↓
MIN/MAX 与 NaN 模式选择
  ↓
输出
```

关键路径主要由以下部分组成：

1. 指数域和尾数域比较；
2. 正负号导致的比较结果翻转逻辑；
3. NaN/Inf/Zero 特殊值优先选择逻辑；
4. 最终 A/B 数据多路选择器。

随着 `FP_WIDTH` 增大，单 lane 比较器的组合路径和面积通常增加；随着 `LANE_NUM` 增加，总面积和功耗近似随 lane 数增长，但单 lane 的组合逻辑深度原则上不因 lane 数增加而增加。

若 FP64 或超大 SIMD 并行配置无法满足目标频率，可在后续实现中增加可选流水级，将：

- 特殊值检测/字段比较；
- 最终选择

拆分到不同流水阶段。

本节数据为目标库前端综合结果；最终 PPA 仍应以后端布局布线及 signoff STA/功耗分析为准。

---

## 8. 实现与验证结果

### 8.1 交付文件

| 类型 | 文件 |
|------|------|
| RTL | `cbb_simd_fp_minmax.v` |
| Testbench | `cbb_simd_fp_minmax_tb.sv` |
| SpyGlass lint | `cbb_simd_fp_minmax_lint.sh`、`cbb_simd_fp_minmax_spyglass.tcl` |
| VCS 仿真 | `cbb_simd_fp_minmax_sim.sh` |
| DC 综合 | `cbb_simd_fp_minmax_syn.sh`、`cbb_simd_fp_minmax_syn.tcl` |
| 验证报告 | `cbb_simd_fp_minmax_vr.md` |

### 8.2 工具结果

| 检查项 | 工具/版本 | 实测结果 |
|--------|-----------|----------|
| 编码风格 | `check_rtl_style.py` | 0 error，0 warning |
| RTL lint | SpyGlass W-2024.09-SP2 | 0 error，0 warning，无 waiver |
| 仿真 | VCS W-2024.09-SP1 | 3053 组检查通过，0 error，0 warning |
| 覆盖率 | URG W-2024.09-SP1 | Score/Line/Cond/Toggle/Branch/Functional 均为 100.00% |
| 综合配置 A/B/C | DC W-2024.09-SP3 | 全部通过；`check_design` 0 error，0 warning；无约束违例 |

验证覆盖 FP64、FP32、FP16、BF16、FP8 E4M3、FP8 E5M2 和 FP4 E2M1，包含 MIN/MAX、NaN 传播/忽略、双 NaN A 优先、sNaN quiet 化、普通数、Subnormal、零、无穷、相等操作数及 lane 独立性。按照项目要求，验证环境未使用断言。

保留证据目录：

- lint：`lint_results/20260909_142546_968975/`
- 仿真与覆盖率：`sim_results/20260909_142603_969835/`
- 综合：`synth_results/20260909_142641_970826/`

---
