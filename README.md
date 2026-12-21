# CBB — 特瑞思可复用 IP 模块库（开源部分）

**成都市特瑞思科技有限公司（TeraSilicon）** CBB（Common Building Block）库的开源专区。这里的每个模块都来自**经过完整验证**的企业级 IP 库（UT 覆盖率、SpyGlass lint、DC 综合 PPA），覆盖跨时钟域（CDC）、编码、FIFO、计数器、仲裁、时钟复位、整数/浮点运算、存储与 SIMD 等主题。

配套讲解见微信公众号 **「成都市特瑞思科技有限公司」** 系列文章 **《CBB 每日一讲》**（每天拆解一个模块：解决什么问题、设计好在哪里、边界在哪里）。

## 目录结构

按主题分组，每组一个目录；每个模块一个子目录，内含 RTL 源码与用户指南（UG），图随文放在 `figures/`：

```
cbb/
├── README.md / LICENSE
├── cdc/                          # CDC 与编码基础
│   ├── cbb_cdc_define.v          # CDC 家族公共宏定义
│   ├── cbb_bin2gray/
│   │   ├── cbb_bin2gray.v        # RTL 源码
│   │   └── cbb_bin2gray_ug.md    # 用户指南
│   ├── cbb_gray2bin/
│   │   └── ...
│   ├── cbb_cdc_lvl/
│   ├── cbb_cdc_lvl_fb/
│   ├── cbb_cdc_edge_r/
│   │   ├── cbb_cdc_edge_r.v
│   │   ├── cbb_cdc_edge_r_ug.md
│   │   └── figures/cbb_cdc_edge_r_timing.svg
│   ├── cbb_cdc_edge_f/
│   ├── cbb_8b10b_enc/
│   │   ├── cbb_8b10b_enc.v
│   │   ├── cbb_8b10b_enc_ug.md
│   │   └── figures/cbb_8b10b_enc_wave_*.png
│   ├── cbb_8b10b_dec/
│   ├── cbb_8b10b_unbal/
│   ├── cbb_4b5b_enc/
│   │   ├── cbb_4b5b_enc.v
│   │   ├── cbb_4b5b_enc_ug.md
│   │   └── figures/cbb_4b5b_enc_wave_*.png
│   ├── cbb_4b5b_dec/
│   ├── cbb_4b5b_unbal/
│   ├── cbb_parity/
│   ├── cbb_crc_p/
│   └── cbb_crc_s/
├── ecc/                         # ECC 校验（SEC-DED 汉明码）
│   ├── cbb_ecc_enc/
│   │   ├── cbb_ecc_enc.v        # RTL 源码
│   │   ├── cbb_ecc_enc_ug.md    # 用户指南
│   │   └── figures/             # 图随文
│   └── cbb_ecc_dec/
│       ├── cbb_ecc_dec.v
│       ├── cbb_ecc_dec_ug.md
│       └── figures/
├── cnt/                         # 计数器家族
│   ├── cbb_cnt_bin/             # 同步二进制加减计数器（回绕/饱和可选）
│   ├── cbb_cnt_gray/            # 格雷码计数器（CDC 输出）
│   ├── cbb_cnt_mod/             # 动态模值循环计数器
│   ├── cbb_cnt_fast/            # 预定标高频计数器
│   ├── cbb_cnt_ripple/          # 行波进位计数器（功耗最省，逐位延迟翻转）
│   ├── cbb_cnt_ring/            # 环形/Johnson 计数器（一个 MUX 两种环）
│   ├── cbb_cnt_event/           # 异步事件计数器（事件先变时钟再计数）
│   └── cbb_cnt_cascade/         # 级联计数器（低宽计数器进位级联扩位宽）
├── arb/                         # 仲裁器家族
│   ├── cbb_arb_fp/              # 固定优先级仲裁器（Lock/Park/Mask）
│   ├── cbb_arb_rr/              # 轮询仲裁器（token 轮转，锁定冻结/释放推进）
│   ├── cbb_arb_wrr/             # 加权轮询仲裁器（按权重分配带宽）
│   ├── cbb_arb_fcfs/            # 先到先服务仲裁器（老化计数器，谁等得久谁先上）
│   ├── cbb_arb_2t/              # 两级仲裁（可编程优先级分级 + 同级轮询）
│   └── cbb_arb_dp/              # 动态优先级仲裁（prior 运行时可写，同级回退端口号）
├── fifo/                        # 同步 FIFO 家族
│   ├── cbb_sfifo/               # 同步 FIFO（show-ahead 组合读，非 2 幂深度，almost 阈值可配）
│   ├── cbb_sfifo_pt/            # 直通 FIFO（空写旁路，写拍当拍可见，同写读零痕迹直通）
│   ├── cbb_sfifo_or/            # 寄存读出口 FIFO（预取背靠背满频读，读路径与存储隔离）
│   └── cbb_sfifo_ram/           # SRAM 存储同步 FIFO（预取队首缓冲吸收读延迟，非 2 幂深度）
├── mem/                         # 存储家族
│   ├── cbb_ram_sp/              # 单口同步 SRAM（行为级 / TSMC 硬宏 / FPGA 三分支）
│   ├── cbb_ram_tp/              # 两端口同步 SRAM（Port A 写 Port B 读，读写时钟域独立）
│   ├── cbb_ram_dp/              # 真双口同步 SRAM（双端口并发读写，同址冲突硬件仲裁）
│   └── cbb_rom/                 # 单口同步 ROM（INIT_FILE 初始化，运行期物理只读）
├── stack/                       # 栈家族（控制器/存储分层）
│   ├── cbb_stack/               # 同步 LIFO 栈顶层（DW_stack 控制语义 + dout_valid 扩展）
│   ├── cbb_stack_ctrl/          # 栈控制器（count_q 唯一权威状态，push 优先）
│   └── cbb_stack_mem/           # 栈存储（独立读写双口，越界地址编码静默拦截）
├── crg/                         # 时钟与复位家族
│   ├── cbb_crg_rstdb/           # 复位输入同步 + 双边滤波消抖（同步/异步输入，阈值可配）
│   ├── cbb_crg_rsten/           # 复位使能汇聚（源复位 + 5 路本地请求，同步撤离全确认）
│   ├── cbb_crg_rstsc/           # 复位同步撤离（异步生效、同步撤销，单域单实例）
│   ├── cbb_crg_clkgt/           # 集成时钟门控（ICG 语义，锁存使能防毛刺，工艺适配层可选）
│   ├── cbb_crg_clksw/           # 无毛刺时钟切换（固定二选一，互锁同步放行）
│   ├── cbb_crg_dcd/             # 动态时钟分频（运行期改 N，请求/应答 CDC + 无毛刺切换）
│   ├── cbb_crg_scd/             # 静态时钟分频（编译期配置 N，f_out = f_in/divisor）
│   └── cbb_clk_mon/             # 多通道时钟健康监测（停振超时/窗口测频/占空比检测）
├── reg/                         # 寄存器组家族
│   ├── cbb_reg_rw/              # 普通读写寄存器（同步写，rdata 寄存输出滞后一拍）
│   ├── cbb_reg_ro/              # 只读状态寄存器（更新权收归硬件 hw_set，无软件写端口）
│   ├── cbb_reg_rc/              # 读清寄存器（读返回清零前的值，次拍清零，中断标志专用）
│   ├── cbb_reg_ws/              # 写 1 置位寄存器（W1S，按位 OR 累积，写 0 保持）
│   ├── cbb_reg_wc/              # 写 1 清零寄存器（W1C，按位清除掩码，中断状态标配）
│   └── cbb_reg_lock/            # 密钥锁定寄存器（写对密钥解锁，否则上锁，门控写保护）
├── simd/                        # SIMD 运算家族（整数算术 + 移位打包 + 归约/最值/乘加）
│   ├── cbb_simd_int_add/        # 逐 lane 整数加法（截断/饱和，每 lane 独立）
│   ├── cbb_simd_int_sub/        # 逐 lane 整数减法（纯组合，动态数制 + 静态饱和配置）
│   ├── cbb_simd_int_addc/       # 逐 lane 带进位加法（直接 per-lane carry 输入/输出）
│   ├── cbb_simd_int_addsub/     # 逐 lane 加减复用（纯组合，动态数制 + 静态饱和配置）
│   ├── cbb_simd_int_cmp/        # 逐 lane 整数比较（6 模式，纯组合）
│   ├── cbb_simd_int_abs/        # 逐 lane 饱和绝对值（有符号取绝对值/无符号直通）
│   ├── cbb_simd_int_sat/        # 逐 lane 定点饱和（每通道独立饱和）
│   ├── cbb_simd_int_shift/      # 固定值 SIMD 移位（运行时选 SLL/SRL/SRA/保留全零）
│   ├── cbb_simd_int_var_shift/  # 每 lane 独立移位量的桶形移位器
│   ├── cbb_simd_int_pack_lane/  # 整数窄化打包（右移+四舍入+饱和）
│   ├── cbb_simd_int_unpack_lane/# 整数解包（零扩展+左移）
│   ├── cbb_simd_fp_shift/       # 浮点指数缩放（z=a*2^sh）
│   ├── cbb_simd_fp_pack/        # 浮点精度下转换（含舍入+status）
│   ├── cbb_simd_fp_unpack/      # 浮点精度上转换（无舍入 bit-exact）
│   ├── cbb_simd_int_sum_red/    # 定点向量归约求和（平衡加法树，完整精度标量输出）
│   ├── cbb_simd_int_max_red/    # 定点向量归约求最大值（平衡比较树，纯组合）
│   ├── cbb_simd_int_minmax/     # 逐 lane 整数最小值/最大值（纯组合，运行期模式选择）
│   ├── cbb_simd_fp_sum_red/     # 浮点向量归约求和（加法树 + 舍入/特殊值处理）
│   ├── cbb_simd_fp_minmax/      # 浮点逐通道最值（min/max + NaN 模式）
│   ├── cbb_simd_int_mult/       # 逐 lane 定点乘法（全精度积或饱和截断）
│   └── cbb_simd_int_mac_acc/    # 逐 lane 定点乘加（外部累加向量，纯组合零状态）
└── （更多主题分组随系列推进陆续开放）
```

## 已开放模块

| 模块 | 说明 | 对应系列文章 |
| --- | --- | --- |
| `cbb_bin2gray` | 二进制→格雷码编码器（纯组合） | 第 1 期 |
| `cbb_gray2bin` | 格雷码→二进制译码器 | 第 2 期 |
| `cbb_cdc_lvl` | 单比特电平同步器（参数化同步链） | 第 3 期 |
| `cbb_cdc_lvl_fb` | 电平同步器·反馈版（带送达确认） | 第 4 期 |
| `cbb_cdc_edge_r` | 上升沿同步器（事件→单拍脉冲） | 第 5 期 |
| `cbb_cdc_edge_f` | 下降沿同步器（完成/撤销通知） | 第 6 期 |
| `cbb_cdc_p2p` | 脉冲同步器（Toggle 编码，快/慢速可配） | 第 7 期 |
| `cbb_cdc_gray` | 格雷码同步器（多比特总线跨域，相邻值仅 1 bit 变化） | 第 8 期 |
| `cbb_cdc_demux_lvl` | 电平选通型 DMUX 同步器（数据钉死直穿 + valid 同步链选通） | 第 9 期 |
| `cbb_cdc_demux_lvl_fb` | 带反馈的电平选通型 DMUX 同步器（目的域 ack 回传，源端收到 ack 才撤 valid） | 第 10 期 |
| `cbb_cdc_demux_pul_l` | 脉冲触发型 DMUX 同步器（源端电平打拍测沿成脉冲，同步链搬 toggle，目的域恢复单周期脉冲） | 第 11 期 |
| `cbb_cdc_demux_pul_p` | 脉冲直通型 DMUX 同步器（源端脉冲直接翻转 toggle，链路最短） | 第 12 期 |
| `cbb_cdc_demux_pul_fb` | 带反馈握手的脉冲 DMUX 同步器（目的域 ack 单拍回执，源端 req 闭环清零） | 第 13 期 |
| `cbb_afifo` | 异步 FIFO（Gray 码指针跨域 + 双口共享存储，Show-ahead 读） | 第 14 期 |
| `cbb_8b10b_enc` | 8b/10b 编码器（IEEE 802.3 Clause 36，RD 状态机，5b/6b + 3b/4b 结构化子编码） | 第 17 期 |
| `cbb_8b10b_dec` | 8b/10b 解码器（码表解码 + K 码识别 + 非法码字/RD 校验，528-bit 精简 ROM） | 第 18 期 |
| `cbb_8b10b_unbal` | 8b/10b 平衡预测器（BM0 范围预判 / BM1 与编码器逐符号精确一致的 RD 级联模型） | 第 19 期 |
| `cbb_4b5b_enc` | 4b/5b 编码器（IEEE 802.3 Clause 24 / FDDI，32×5 查找表，无 RD 状态机） | 第 20 期 |
| `cbb_4b5b_dec` | 4b/5b 解码器（码表逆映射 + 非法码字检测，6 控制码 / 10 非法码） | 第 21 期 |
| `cbb_4b5b_unbal` | 4b/5b 平衡预测器（跳变密度与 ones 计数预判，无状态查表） | 第 22 期 |
| `cbb_parity` | 参数化奇/偶校验生成器（1~256 bit，纯组合 XOR/XNOR 归约树） | 第 23 期 |
| `cbb_crc_p` | 并行组合 CRC 生成/校验器（多项式 2~64 bit、数据 1~2560 bit、双支路中间余数比对） | 第 24 期 |
| `cbb_crc_s` | 串行 CRC 生成/校验器（drain 排空发送、上下文切换、逐拍比较校验、stall 保持） | 第 25 期 |
| `cbb_ecc_enc` | SEC-DED ECC 编码器（汉明码 + 全局奇偶校验位，纯组合穿通架构，数据位序不变直通） | 第 26 期 |
| `cbb_ecc_dec` | SEC-DED ECC 译码器（syndrome 计算 + 错误分类，自动纠正单比特错误，标志位上报） | 第 27 期 |
| `cbb_cnt_bin` | 同步二进制加减计数器（串行进位结构，回绕/饱和可选，复位/清零/置数/方向全同步） | 第 28 期 |
| `cbb_cnt_gray` | 格雷码计数器（二进制计数核心 + 输出级格雷码寄存，跨时钟域安全输出） | 第 29 期 |
| `cbb_cnt_mod` | 动态模值循环计数器（支持任意非 2^N 模数与运行中模值切换） | 第 30 期 |
| `cbb_cnt_fast` | 预定标高频计数器（低位快计 + 高位慢计拼接，拆短关键路径，1 GHz@TSMC 12nm） | 第 31 期 |
| `cbb_cnt_ripple` | 行波进位计数器（逐位翻转，功耗最低，位宽放宽无时序代价） | 第 32 期 |
| `cbb_cnt_ring` | 环形/Johnson 计数器（移位寄存器结构，单 MUX 切换两种环，译码免逻辑） | 第 33 期 |
| `cbb_cnt_event` | 异步事件计数器（事件先变时钟再计数，脉冲/电平事件不丢数） | 第 34 期 |
| `cbb_cnt_cascade` | 级联计数器（低位计数器 cout 级联扩位宽，SYNC 进位使能整拍对齐） | 第 35 期 |
| `cbb_arb_fp` | 固定优先级仲裁器（req[0] 最优先，Lock/Park/Mask 三模式） | 第 36 期 |
| `cbb_arb_rr` | 轮询仲裁器（token 指针轮转，锁定期间冻结、释放推进下一位） | 第 37 期 |
| `cbb_arb_wrr` | 加权轮询仲裁器（按权重递减计数分配带宽，轮内配额精确成形） | 第 38 期 |
| `cbb_arb_fcfs` | 先到先服务仲裁器（老化计数器记录连续等待，谁等得久谁先上） | 第 39 期 |
| `cbb_arb_2t` | 两级仲裁器（一级可编程优先级分级 + 二级同级轮询，N=32 @0.7ns 仅 361 µm²） | 第 40 期 |
| `cbb_arb_dp` | 动态优先级仲裁器（prior 总线运行时可写，同级回退端口号，零仲裁状态） | 第 41 期 |
| `cbb_sfifo` | 同步 FIFO（show-ahead 组合读，精确非 2 幂深度，almost 阈值任意配） | 第 42 期 |
| `cbb_sfifo_pt` | 直通同步 FIFO（空写旁路：写拍当拍可见，空写+读同拍零痕迹直通） | 第 43 期 |
| `cbb_sfifo_or` | 寄存读出口 FIFO（预取背靠背满频读，+4.7% 面积买断读路径存储延迟） | 第 44 期 |
| `cbb_sfifo_ram` | 基于 SRAM 的同步 FIFO（预取队首缓冲吸收读延迟，非 2 幂深度，1 GHz@TSMC 12nm） | 第 45 期 |
| `cbb_ram_sp` | 单口同步 SRAM（行为级 / 硬宏 / FPGA 三分支，深度 = 2^ADDR_WIDTH） | 第 46 期 |
| `cbb_ram_tp` | 两端口同步 SRAM（Port A 写 Port B 读，读写时钟域独立，天然支持跨时钟域） | 第 47 期 |
| `cbb_ram_dp` | 真双口同步 SRAM（双端口并发读写不同地址，同址并发写硬件仲裁） | 第 48 期 |
| `cbb_rom` | 单口同步 ROM（$readmemh 初始化，运行期物理只读，综合防常量优化） | 第 49 期 |
| `cbb_stack` | 同步 LIFO 栈（DW_stack 控制语义，count_q 唯一权威状态，dout_valid 单拍握手扩展） | 第 50 期 |
| `cbb_stack_mem` | 栈存储 wrapper（独立读写双口 RAM，位宽切片 × 深度分 bank，越界地址静默拦截） | 第 51 期 |
| `cbb_stack_ctrl` | 栈控制器（push 优先，地址由占用量组合预计算，状态输出与计数更新拆关键路径） | 第 52 期 |
| `cbb_crg_rstdb` | 复位输入同步 + 双边滤波消抖（同步/异步输入可选，同步级数与消抖阈值任意配） | 第 53 期 |
| `cbb_crg_rsten` | 复位使能汇聚单元（源复位 + req0~req4 汇聚，同步撤离全确认后输出撤离，异步/同步生效模式可选） | 第 54 期 |
| `cbb_crg_rstsc` | 复位同步撤离单元（异步生效不等待时钟，撤离经 CBB_CDC_LVL 同步，单域单实例） | 第 55 期 |
| `cbb_crg_clkgt` | 集成时钟门控单元（ICG 语义锁存使能防毛刺，TSMC/FPGA/generic 四分支工艺适配层） | 第 56 期 |
| `cbb_crg_clksw` | 无毛刺时钟切换单元（固定二选一，两级互锁同步放行，支持 clk_out 域复位撤离） | 第 57 期 |
| `cbb_crg_dcd` | 动态时钟分频器（运行期改 N，请求/应答握手 CDC + 无毛刺切换 + 输出门控） | 第 58 期 |
| `cbb_crg_scd` | 静态时钟分频器（编译期配置 divisor，f_out = f_in/divisor） | 第 59 期 |
| `cbb_clk_mon` | 多通道时钟健康监测（停振超时告警 + 窗口测频 + 占空比检测，cfg 更新走请求/应答 CDC） | 第 60 期 |
| `cbb_reg_rw` | 普通读写寄存器（同步写、异步复位到默认值，rdata 寄存输出滞后一拍） | 第 62 期 |
| `cbb_reg_ro` | 只读状态寄存器（唯一更新通道 hw_set，无软件写端口，rdata 组合当拍可见） | 第 63 期 |
| `cbb_reg_rc` | 读清寄存器（rd_en 读返回清除前的值、次拍清零，hw_set 置位优先） | 第 64 期 |
| `cbb_reg_ws` | 写 1 置位寄存器（W1S，reg_q <= reg_q \| wdata 按位累积，写 0 保持） | 第 65 期 |
| `cbb_reg_wc` | 写 1 清零寄存器（W1C，reg_q <= reg_q & ~wdata 按位清除，与 W1S 成镜像） | 第 66 期 |
| `cbb_reg_lock` | 密钥锁定寄存器（wdata==UNLOCK_VALUE 解锁否则上锁，lock 门控整个寄存器堆写使能） | 第 67 期 |
| `cbb_simd_int_add` | 逐 lane 整数加法（固定 lane、每 lane 独立截断/饱和，可配组合/寄存输出） | 第 68 期 |
| `cbb_simd_int_sub` | 逐 lane 整数减法（纯组合、lane 独立，运行期数制 + 编译期饱和配置） | 第 69 期 |
| `cbb_simd_int_addc` | 逐 lane 带进位加法（per-lane carry 直接输入输出，lane 间不内部级联） | 第 70 期 |
| `cbb_simd_int_addsub` | 逐 lane 加减复用（纯组合、lane 独立，运行期数制 + 编译期饱和配置） | 第 71 期 |
| `cbb_simd_int_cmp` | 逐 lane 整数比较（6 种比较模式 + 运行期数制选择，纯组合单周期） | 第 72 期 |
| `cbb_simd_int_abs` | 逐 lane 饱和绝对值（有符号取绝对值并对最小负数饱和，无符号直通，组合/寄存双模式） | 第 73 期 |
| `cbb_simd_int_sat` | 逐 lane 定点饱和（纯组合，每通道独立饱和到目标位宽） | 第 74 期 |
| `cbb_simd_int_shift` | 固定值 SIMD 移位（运行时 shift_mode 选 SLL/SRL/SRA/保留编码全零，SHIFT_VAL 编译期配置） | 第 75 期 |
| `cbb_simd_int_var_shift` | 每 lane 独立移位量的桶形移位器（运行时选模式，per-lane amt 对数 MUX） | 第 76 期 |
| `cbb_simd_int_pack_lane` | 整数窄化打包（右移+四种舍入 vxrm+有符号饱和，单 lane 原语） | 第 77 期 |
| `cbb_simd_int_unpack_lane` | 整数解包（零扩展+固定左移，低位补零，单 lane 原语） | 第 78 期 |
| `cbb_simd_fp_shift` | 浮点指数缩放（z=a×2^sh，动指数不动尾数，多格式+舍入+上溢下溢） | 第 79 期 |
| `cbb_simd_fp_pack` | 浮点精度下转换（1 拍时序，6 舍入模式+status 标志，特殊值/NaN/Inf 传播） | 第 80 期 |
| `cbb_simd_fp_unpack` | 浮点精度上转换（1 拍时序，无舍入 bit-exact，特殊值/denormal 精确升级） | 第 81 期 |
| `cbb_simd_int_sum_red` | 定点向量归约求和（平衡二叉加法树，完整精度标量输出，wrapper 固定 2 拍） | 第 82 期 |
| `cbb_simd_int_max_red` | 定点向量归约求最大值（平衡比较树，纯组合，非 2 次幂补最小数） | 第 83 期 |
| `cbb_simd_int_minmax` | 逐 lane 整数最小值/最大值（纯组合，运行期模式与数制选择） | 第 84 期 |
| `cbb_simd_fp_sum_red` | 浮点向量归约求和（平衡加法树，多格式 + 舍入 + NaN/Inf/零符号处理） | 第 85 期 |
| `cbb_simd_fp_minmax` | 浮点逐通道最值（min/max + NaN 传播/忽略模式，多格式） | 第 86 期 |
| `cbb_simd_int_mult` | 逐 lane 定点乘法（全精度积与饱和截断双输出，运行期符号模式） | 第 87 期 |
| `cbb_simd_int_mac_acc` | 逐 lane 定点乘加（外部累加向量，纯组合零状态，全精度积后扩展相加） | 第 88 期 |

## 使用说明

- **许可证**：Apache-2.0，可自由用于商业与非商业项目（详见 [LICENSE](LICENSE)）。
- **源码定位**：本仓库源码用于**分享与评审**，模块引用的 CDC 公共宏在同组目录的 `cbb_cdc_define.v`；仿真/综合环境（testbench、filelist、脚本）不随本仓库提供。
- **模块间引用**：`cbb_stack` 顶层例化同组目录的 `cbb_stack_ctrl` 与 `cbb_stack_mem`；`cbb_sfifo_ram` 例化 `mem/` 目录的 `cbb_ram_tp`；`cbb_crg_rstdb` / `cbb_crg_rsten` / `cbb_crg_rstsc` / `cbb_crg_clksw` / `cbb_crg_dcd` 例化 `cdc/` 目录的 `cbb_cdc_lvl`。
- **工艺原语**：`cbb_crg_clkgt` / `cbb_crg_clksw` 引用的时钟原语 `cbb_cell_icg`（集成时钟门控单元）与 `cbb_cell_ckor2`（时钟或门单元）不随本仓库开放——ASIC 实现请映射为目标工艺库对应标准单元，FPGA/仿真请按各工艺适配层分支处理。
- **工艺相关**：RTL 中 TSMC 12nm 等工艺宏分支（`TSMC_12` / `FPGA_XILINX` / `FPGA_ALTERA`）保留用于参考，默认 RTL 分支无任何工艺依赖。
- **质量口径**：每个模块的企业级验证报告（UT 覆盖率、SpyGlass lint、DC 综合 PPA）随系列文章讲解，摘要见各期文章。

## 联系我们

- 商务合作 / IP 定制：微信公众号「成都市特瑞思科技有限公司」后台留言
- 问题反馈：GitHub Issues

*© 2026 成都市特瑞思科技有限公司（TeraSilicon, Inc.）*
