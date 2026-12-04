# 血压（BP）校准与数据格式 —— Galaxy Watch（净室规格说明）

> 中文翻译版 · 原文：[docs/bp-calibration.md](bp-calibration.md) · 随镜像同步更新，如有偏差以英文原文为准。

2026-10-15 从机主自有设备的官方固件重建，服务于 OpenSHM 的 `BpAdapter`：它把健康追踪服务
（[health-tracking-protocol.zh-CN.md](health-tracking-protocol.zh-CN.md) §4.4）投递的绿色 PPG ADC
数据流，喂给手表上的 SHM BP 流程（[patches.zh-CN.md](patches.zh-CN.md) 手表中 7c/7d 两行）。只写数据手册级别的事实——输入、
处理步骤、校准模型、速率声明，以及带单位和来源（二进制文件 + 构建 + 偏移）的常量。不含反编译代码；每一项事实都读自
机主设备上实际运行的二进制，方法是官方固件的静态分析，外加本次修订对原始文件的字节重读。

目的：给出 **`green_raw` 等价性结论**（§1）、**`libbp_v3_06_10.so` 的功能数据手册**（§2），以及**带来源的常量表**
（§3）；报告——而不是实现——`BpAdapter` 所需的修正（§4）；把无法钉死的全部内容汇总到 §5。本文是已提交的
`docs/spo2-calibration.zh-CN.md` 与 `docs/ecg-calibration.zh-CN.md` 的 BP 对应篇（同一格式模型；只读，未做改动）。

来源约定：形如「note 70」（分析员工作记录）和「note 90」（独立确认记录）的引用，指的是保存在本仓库之外的分析工作目录中
的带日期工作记录；即使不看这些记录，本文也是自足的。证据标签：

- **[V]** —— 已验证：在引用记录所属的会话中读取或执行过（字节读取、反汇编／反编译阅读、smali 阅读、sha256 / readelf
  运行）；**本次修订自己做的字节重读同样算 [V]**。
- **[C]** —— 独立确认：由未读过第一位分析员记录的第二个会话复现；该过程产生的更正为准（§0.2）。
- **[I]** —— 推断：与证据相符，但未被直接证明。
- **[D]** —— 本文推导：依据已验证的事实推导得出。
- **[N]** —— **未复现 / 未记录**：在被分析的产物中不存在；它会被列在 §5，绝不凭空编造。

基准设备／构建：**SM-R920（Galaxy Watch5 Pro），`R920XXS2DZG3/R920OXM2DZG3`（CSC ARO）**——即机主的设备及其正在运行的
构建，One UI 8 Watch / Android 16，32 位用户空间（`/system/lib`），Exynos W920。被分析的 SHM 手表版为 **1.5.1.022**
（`watch8-crash/shm`，含其 `lib/armeabi-v7a/libbp_v3_06_10.so` + `libshm-bp.so`）；传感器 HAL 是 SM-R920 的
`sensors.default.so`（§6）。所有固件均从三星的 FUS 服务器拉取，并按配方 note 30 解包。

---

## 0. 验证状态——哪些经过独立确认、哪些没有

### 0.1 独立确认的部分（两个会话；确认方未读过分析员的笔记）

第二个会话用自己的 Ghidra 工程，加上直接调用 capstone / pyelftools / `struct` 读原始字节，把所有数值重新推导了一遍。
它逐题给出的结论，全部与分析员的一致：

| 结论 | 首次提出 | 由谁确认 |
|---|---|---|
| `green_raw` 等价性：两个生产者处理器都读取**原始的带符号小端 int32**，不做任何缩放/偏移；两个 HAL 的 `parse` 包装只做**长度校验** | note 70 §a.1 | note 90 §Q1（全新读取的处理器 + HAL） |
| 速率族 + 消费者驱动：PPG100Hz = 100 Hz；消费者看门狗 **200**、排空 **每次调用 20 个采样** | note 70 §a.2 | note 90 §Q2 |
| 原生输入契约：恰好 **20 个采样**（`!= 0x14` 即报错）；`[S]`/`[D]` 都是**输入**；直流参考 = 锁在第 **16** 个数据块上的首个采样；重采样 **60 → 150**（轴 `i·100/250`）；**四阶 IIR**，块大小 **64** 个 double，输出 = **LP − HP**；结果三元组 `(result, progress, systole, diastole, hr)` | note 70 §b.1/b.2 | note 90 §Q3 |
| 校准模型：存在 `recal_BP(ref, calFeat, curFeat, out)`；常量池位于 0xc870 / 0xcdf8；原版消费者提供的是**全零**，也就是未校准 | note 70 §b.2/§c | note 90 §Q4 |
| 消费者状态机：看门狗 > 200 即取消，丢弃 100，复位，以 10 ms 周期、每 tick 1 个采样重启；每次调用排空 20 个；停顿 ≥ 22 即中止 `h(3)` | note 70 §b.3 | note 90 §Q5 |
| 消费者**不读**任何质量/精度标志——只调 `SemBpManualSensorEvent.getGreenRaw()` | note 70 §a.4 | note 90 §Q6 |
| `BpAdapter` **不需要**任何由软件决定的数值修正；物理 AFE 增益无法从二进制中钉死 | note 70 §c/§d1 | note 90 §Q7 |

下文所有关键数字（§2/§3）在按 §0.2 更正之后，两份记录都一致。**`libbp` 的 sha256 和 BuildID 已在本次修订中重新计算**，
与两份记录都相符（§3）。

### 0.2 本次整理产生的更正（以此为准——请使用这些值）

1. **系数池地址——裁决（本次修订从字节重读）。** 两份记录为同样四个数组引用了不同的地址，而且各自内部自洽；差异来自一个
   **重复的对象**：
   - `.data` 段的 **ELF VA 是 `0x25d90`、文件偏移是 `0x23d90`**（Δ = **0x2000**；`.text` 和 `.rodata` 的 VA 等于文件
     偏移）。完整符号表（`readelf --dyn-syms`）里共有**八个** 40 字节（5 个 double）的 `GLOBAL OBJECT`——四个系数数组各有
     **两份字节完全相同的副本**：
     - `glpf_coefB_byte` @VA `0x25d90` / 文件 `0x23d90`，`glpf_coefA_byte` @VA `0x25db8` / 文件
       `0x23db8`，`ghpf_coefB_byte` @VA `0x25e30` / 文件 `0x23e30`，`ghpf_coefA_byte` @VA `0x25e58` /
       文件 `0x23e58`；
     - `glpf_coefB` @VA `0x25de0` / 文件 `0x23de0`，`glpf_coefA` @VA `0x25e08` / 文件 `0x23e08`，
       `ghpf_coefB` @VA `0x25e80` / 文件 `0x23e80`，`ghpf_coefA` @VA `0x25ea8` / 文件 `0x23ea8`。
   - **代码只引用四个 `_byte` 孪生对象**：GOT 里有 `glpf_coefB_byte`（GOT 0x24b50）、`glpf_coefA_byte`（0x24b4c）、
     `ghpf_coefB_byte`（0x24b48）和 `ghpf_coefA_byte`（0x24b44）的 `R_ARM_GLOB_DAT` 重定位——不带 `_byte` 的同名孪生对象
     **一个都没有**。两份副本字节完全相同（本次修订已验证，四对全为 `True`）。
   - **裁决：** note 70 的附录引用的是**不带 `_byte` 的孪生对象的 ELF VA**（代码并不读它们）；note 90 引用的是 **`_byte`
     孪生对象的文件偏移**（代码确实读这些）。由于孪生对象字节相同，两份记录里的**数值**也就相同，因此不需要任何数值更正；
     代码实际加载的**规范对象**是 `_byte` 孪生对象。§3 把裁决后的常量池阶梯在**两个地址空间**里各正确地记录一次。
     [V——本次修订的 `readelf -SW`、`-sW`、`-rW` 加原始 `struct` 读取]

2. **系数值（字节相同，本次修订已确认）。** 四个数组的解码结果与 note 90 §Q3 及 note 70 附录所列完全一致（§3）。note 70 里
   的十进制写法（`7.957e-5`、`3.183e-4`、……）就是同样的数取整后的样子；全精度 double 见 §3。

3. **`estimateBP` 尾部常量池。** note 70 把 `11.399999999999999, 3.6, 0.7, 0.3` 放在 ELF `0xd740`（并把 `300.0` 单独记在
   `0xd218`）；note 90 §Q4 把同一组值描述为「`+0x10/+0x18`」。本次修订重读：文件 `0xd208` = `{100.0, 250.0, 300.0}`
   （轴标度），文件 `0xd740` = `{11.4, 3.6, 0.7, 0.3}`（fs/质量阈值），融合权重对 `{0.7, 0.3}` 位于文件
   `0xd750`/`0xd758`。**note 70 的 `0xd740` 归属是正确的**；`300.0` 是 `0xd208` 三元组的第三个元素，并不属于 `0xd740`
   那组值。[本次修订 V]

4. **符号名别名（按命名问题解决，并非逐字复现）。** 分析员的问题里写的是「recur_BP」和「gpfl」；实际导出的符号是
   **`recal_BP`**（FUNC，`0xc6a9`）和 **`glpf`**（OBJECT，`glpf_coefA/B`）[V note 90 §Q4；本次修订 V——`readelf --dyn-syms`]。

5. **手动血压传感器（类型 0x1c）由 HAL 公布的 `maxDelay` 未被复现。** 两个会话都没有从 `sensors.default.so` 中把它提取出来；
   因此 BPManual 的**≈100 Hz** 标称速率是 **[C]/[I]**（由消费者节奏推断：20 个采样 / 200 ms tick，以及把 200 采样看门狗当作
   「≈2 s」），而不是读出来的常量。PPG100Hz 族的速率（类型 0x3d = 61）是 **[V]**（传感器名 + `PPG100HzSensor`）。
   [C note 90 §Q2/§4]

6. **重复的原因——[N]。** 编译器*为什么*为每个数组生成两份副本（且只有 `_byte` 孪生对象被 GOT 引用），无法从二进制判定；这是
   编译器/性能模式的产物（见 §5）。重复这一**事实**与引用集合是 [V]（§0.2 第 1 项）。

### 0.3 关于独立性的说明，以及未经共同确认的单会话结论

**独立性说明（如实记录，不夸大）。** 确认记录自己的前言写明：该会话「从未读过第一位分析员的 BP 笔记」（`70-*`、交接记录、
任何 BP 方向的笔记），并且每个数值都是用全新的 Ghidra 工程加 capstone / pyelftools / `struct` 原始读取重新推导的
[V note 90 §0]。该会话中没有记录到 note 70 的任何片段出现（不同于 ECG 那条线，那边出现过一次 grep 预览）。因此独立性
是**按记录层面照单接受的**，依据是纯粹的二进制重新推导；§0.1 各行上的标签仍为 [C]。

**单会话、未经独立确认的部分**（仅 note 70）：

- 消费者侧 smali 链的完整细节（`pl`/`rl`/`zl`/`sl` 的字段级读取）——两份记录都读过，但确认方的覆盖只到 Q5/Q6 的程度
  （状态机 + 不读标志），并不是逐行重读每个槽位。凡属行级的，按 **[V]（单会话）** 对待。
- `setParam` 可调参数结构体的布局（常量池里的 double 只部分识别；布局为 [N]）——**仅 note 70**；它只影响模型*怎样*被调参，
  不影响输入契约。
- `libshm-bp.so` 这个 JNI shim 的汇编级地址映射（用到哪些 `JNIEnv` 虚表槽）——仅 note 70；它所确立的**契约**（数组是输入；
  没有 `Release…` 写回）在两份记录里都是 [V]/[C]。

### 0.4 无法复现清单（并入自确认方的 §4）

1. **HRM_BP（类型 0x1c）的 HAL `maxDelay` / 标称速率**——未提取；BPManual ≈ 100 Hz 是推断值（§0.2 第 5 项）。
2. **`green_raw` 的 AFE 模拟增益 / 光到码的转换**——任何被分析的二进制中都没有增益表；物理上无法钉死（§1.5、§5）。
3. **真正的运行时校准值**（参考血压 `[S]` 与 16 个 double 的特征 `[D]`）——原版消费者硬编码为零；负责填充它们的校准流程
   不在这些产物中（§2.4、§5）。
4. **系数对象为什么重复**——§0.2 第 6 项。
5. 问题中的**符号名别名**（「recur_BP」/「gpfl」）按命名问题解决（§0.2 第 4 项）。

绝对地址 0x25de0/0x25e08/0x25e80/0x25ea8（note 70）与文件偏移 0x23d90/0x23db8/0x23e30/0x23e58（note 90）
**并不矛盾**，一旦认出重复的孪生对象集合（§0.2 第 1 项）就能明白：它们指的就是同样四个数组的两份副本。

---

## 1. `green_raw` 等价性结论

**结论：在软件层面，两条数据流在标度、格式和（标称）速率上是等价的；两个生产者都不做滤波；所有调理都发生在原生库内部。
原版路径上存在质量标志，但 BP 消费者并不使用它们，因此 `BpAdapter` 省略它们不改变行为。二进制无法裁决的唯一一条轴，是
中枢的模拟前端对手动血压绿色通道（传感器 28）与对 PPG 绿色通道（传感器 61）是否施加相同的增益——这个增益比只能在设备上
测量（§1.5、§5）。**

### 1.1 标度 / 格式——匹配 [V][C]

两条路径每个采样都只携带一个**未经变换的小端带符号 int32 ADC 计数**；任何生产者或包装都不施加缩放、偏移或换算：

| 阶段 | 传感器 28（手动血压 → 原版消费者） | 适配器替换上去的「绿色」（传感器 61 / `PPG_ON_DEMAND`） | 标签 |
|---|---|---|---|
| HAL 帧 → 服务 | `HRMBPSensor::parse`（`sensors.default.so` 的 Thumb VA `0x975cc`，文件 `0x965cc`）：拒绝 `≤ 0x17`（23 B）的帧，否则以传感器类型 `0x1c`（28）、长度 `0x18` 转发原始缓冲区；对采样字节不做任何运算 | `PPG100HzSensor::parse`（VA `0xaebb8`，文件 `0xadbb8`）：拒绝 `≤ 0x22`（34 B）的帧，否则以传感器类型 `0x3d`（61）、长度 `0x23` 转发；不做重新缩放 | [V] |
| 服务处理器 → Bundle | `BPManualHandler.parse`：`ByteBuffer` 用 LITTLE_ENDIAN，`green_raw = getInt(0x3)` → `putInt`——原始 int，无强制转换/缩放 | `PPG100HzHandler.parse`：`green = getInt(0x17)`、`red = getInt(0x1b)`、`ir = getInt(0x1f)` → `putInt`——原始 int | [V] |
| 传输 | `SemBpManualSensorEvent` 的键 `"green_raw"` | HTS 的 `PpgOnDemandTracker.fetchValueFromData` 按 `(green, green_status, red, red_status, ir, ir_status)` 的顺序发出 6 个值；以键 `PPG_ON_DEMAND` 投递 | [V] |
| 我们的客户端 | — | `shminterop.hsdk.PpgSample.greenAdc` = 那个第一个 int（「原始传感器单位，服务不加任何偏移或缩放」） | [V adapter] |
| 消费者入口 | `pl.smali` 的 BP 分支：`SemBpManualSensorEvent.getGreenRaw()` → `int→float` → 写入环形 `fn.h:[F` 的 `[d]` 处，`d = (d+1) & 0xfff`，`f++` | 相同（`BpAdapter.deliver(int)` 把同一个 int 放在 `"green_raw"` 下） | [V] |

所以最终到达消费者的那个 int，在两种情况下都正是服务产出的原始绿色 ADC 计数。**[V]：两个生产者处理器；两个 HAL 的
`parse` 包装；`pl.smali`；`PpgSample.java`。**（处理器/HAL 的偏移在两个会话中都做过字节核对——note 70 §a.1、note 90 §Q1。）

### 1.2 速率——匹配（标称 100 Hz 族）[V]/[C]

- 传感器 28（BPManual）和传感器 61（PPG100Hz）都属于 **100 Hz 族**；服务每个采样投递一个事件。PPG100Hz **= 100 Hz [V]**
  （传感器名 + 类）；BPManual **≈ 100 Hz [C]**（推断——类型 0x1c 由 HAL 公布的 `maxDelay` 未复现，§0.2 第 5 项 / §0.4）。
- 消费者是**由自己的定时器驱动速率，而不是靠事件时间戳**。`sl.g()` 先以周期 `0xc8` = 200 ms 起一个**看门狗**；一旦环形缓冲
  持有 `> 0xc8`（200）个采样，看门狗就取消，把读游标回拨到 `d − 0x64`（100），调用 `resetLibrary()`（→ 原生 `reset_bp`），
  再以周期 `0xa` = 10 ms 起**排空**定时器（`rl.smali` 模式 0 → `zl.e()`），它每个 tick **恰好排空一个环形采样**，并且每
  **`0x14` = 20** 个采样调用一次 `estBpProcess(int[20], 20, short[3], double[16])`。环形缓冲（`fn.h:[F`）深 **4096**，
  因此短突发能被吸收。[V]
- 原生库证实了 20 个采样的节奏：`estimateBP` 拒绝任何 count ≠ `0x14`（20）的批次——`cmp r5,#0x14` 位于 Ghidra VA `0x1cf8a`
  / 文件 `0xcf8a` [V]。[V]：`sl.g()` 的 `scheduleAtFixedRate(…, 0, 0xc8)`；`rl.smali` 的 `0xa`；`zl.smali` 的
  `const/16 v0,0x14`。

注意：只有当源以 ≈100 采样/秒投递时，消费者的有效输入速率才保持 100 Hz；排空是与到达解耦的固定 10 ms/1 采样定时器，所以
替换用的源若更慢或更快，就会让环形缓冲里的数据变旧或堆积——§4 第 2 项、§5。

速率这一环现在已**在设备上实测**，而不只是标称值：2026-10-14 那次打过补丁的 SHM `BpAdapter` 运行，向第三方 HTS 客户端投递的
是**每个 `onBatch` 一个采样、约 100 批次/秒 ≈ 100 采样/秒** [V——`$CACHE/bp-logcat.txt`]，所以替换源的速率在实践中也与原版
100 Hz 族一致，而不只是数据手册上的说法。→ §5 第 5 项。

### 1.3 滤波——匹配：两条生产者路径都不做滤波 [V]

两个生产者都不滤波。整条链上唯一的调理在 `libbp` 内部（每次调用的直流参考扣除 + `glpf − ghpf` 带通；§2.2）。因此用一条
原始流替换另一条，并不会改变原生库在滤波前看到的内容。

### 1.4 质量标志——两边都有；消费者忽略它们 → 省略是安全的 [V]

| 标志 | 传感器 28 的帧 | 传感器 61 的帧 | BP 消费者会读吗？ |
|---|---|---|---|
| 每通道质量 | `accuracy` 字节 @0x15 → `NORMAL`（0）/ `ERROR` | `green_accuracy` @0x8、`red_accuracy` @0x9、`ir_accuracy` @0xa（字节） | **不会**——`pl.smali` 只调 `getGreenRaw()` |
| AGC | `agc_current_set_value` @0x7、`agc_tia_set_value` @0x9、`agc_ioffset_set_value` @0xb、`agc_valid_flag` @0xd（short） | — | 不会 |
| 加速度计 | `acc_x/y/z` @0xf/0x11/0x13（short） | `acc_x/y/z` @0x11/0x13/0x15（short） | 不会 |

BP 消费者**只**读 `getGreenRaw()`；其他任何一个 Bundle 键都从未被触碰（`BpAdapter` 记录了这一事实，并依赖 Bundle 的 getter
默认返回 0）。`green_status` 映射到我们的 `PpgSample.isGreenNormal()` / `PpgBatch.STATUS_NORMAL = 0`，`BpAdapter` 目前
只把它用于 `adc abnormal=n/N` 日志行，仍然照常喂数据——这与原版路径一致，后者无论 `accuracy` 标志如何都会投递帧。
[V 两个会话]

### 1.5 剩下的问题：中枢的物理 AFE 增益——与一个硬性阻塞点相关

软件在两条通道上都只暴露原始计数；**模拟前端（AFE）增益 / 光到码的转换**（green_raw 的 LSB → nA / 光功率）并不由 `libbp`、
`libshm-bp` 或 `sensors.default.so` 中的任何常量表示。它取决于采集时刻传感器中枢的 AFE/LED/PD 配置，而那部分配置住在中枢
镜像里。

中枢镜像是**单二进制的 CHUB（Cortex-M55）传感器中枢**固件 **`os.checked.bin`**，由 `nanohub.ko` → `imgloader` →
`request_firmware()` 从 `/vendor/firmware` 加载。在 R920XXS2DZG3 这一构建中，该文件**并不是以明文形式随固件发布**的
（AP / ramdisk / BL 各成员 / CSC / FOTA 中都没有它）；唯一存在的固件容器是**已签名并加密的 `ldfw.img`**
（`CryptoManagerV50`，载荷熵 7.997 比特/字节）。`/vendor/firmware` 里的 `lpd.core.bin` 是 Exynos 的 **LPD（显示）协处理器**
镜像，**不是**传感器中枢。这是一个**加密阻塞点**，而且没有尝试任何破解加密的做法（项目停止规则）。**后果：传感器 28 与
传感器 61 的绿色增益比只能在设备上测量**（见 §5）。[V `fw/notes/spo2/72-hub-estimator-location.md`；同一阻塞点也记录在
`docs/spo2-calibration.zh-CN.md` §1.2/§7.1 中。]

**§1 的结论：** 格式/标度匹配；标称速率匹配；没有需要调和的、生产者侧的滤波；质量标志只是信息性的，本消费者并不使用。剩下的
不确定性纯粹是物理层面的（中枢 AFE 增益），而不是软件里的数值问题。

---

## 2. `libbp_v3_06_10.so`——功能数据手册

版本字符串由 `get_ver(mode)` 用 `"%u.%02u.%02u"`（rodata 文件 `0xa14c`）配合 **(3, 6, 10)** 格式化 →
**"3.06.10"**（与文件名相符）；`get_alg_version`/`get_full_version` 是它的、由 pthread 保护的缓存 [V]。包装库
`libshm-bp.so` 有 `NEEDED libbp_v3_06_10.so`（JNI shim → 算法库）[V 本次修订]。

### 2.1 JNI 契约 [V]

`libshm-bp.so` 导出的符号（Java 侧是 `BpLibrary`，全为 `native`）；shim 再转发到算法库导出的符号：

| Java 方法 | JNI 导出（shim） | → 算法库（libbp） |
|---|---|---|
| `estBpProc([IS[S[D)EstimateResult` | `Java_..._BpLibrary_estBpProc` | `est_bp_proc` |
| `calBpProc([IS)EstimateResult` | `Java_..._BpLibrary_calBpProc` | `cal_bp_proc` |
| `averageMcal([[S[[D)MultiCalResult` | `Java_..._BpLibrary_averageMcal` | `average_mcal` |
| `reset()V` | `Java_..._BpLibrary_reset` | `reset_bp` |
| `getFullVersion()String` | `Java_..._BpLibrary_getFullVersion` | `get_alg_version` |

类名是 `com.samsung.android.shealthmonitor.bp.library.BpLibrary`。shim 导入的（未定义）符号是 `est_bp_proc`、
`cal_bp_proc`、`average_mcal`、`reset_bp`、`get_alg_version` [V 本次修订——`readelf -sW libshm-bp.so`]。

参数映射（从 shim 的汇编和 `estimateBP` 的读取中解析出来）：

```
short est_bp_proc(int*    out_progress,  // OUT  0..100          <- 内部缓冲区，不是 Java 参数
                  int     count,         // IN，必须为 20（0x14）
                  int*    data,          // IN   arg1 [I : 20 个 green_raw ADC 整数
                  ushort* ref,           // IN   arg3 [S : short[3] 校准参考值
                  double* feat,          // IN   arg4 [D : double[16] 特征/配置缓冲区
                  short*  res_out);      // OUT  内部：[0]=sys，[1]=dia，[2]=hr
```

- **Java 数组 `[I`、`[S`、`[D` 全部是输入**；shim 从不调用带写回的 `Release<Type>…`，`estimateBP` 只读取 `param_3`、把
  `param_4` 当输入缓冲区用。**唯一的输出是通过返回的 `EstimateResult` 带出来的**——shim 用 `(result, progress, sys, dia,
  hr)` 构造它，取值来自 `est_bp_proc` 的返回码、它的 `out_progress` 以及它的 `res_out` 三元组。[V]
- `EstimateResult`（smali）字段：`result:S`（状态码）、`progress:I`、`bp:[D` = `[sys, dia]`、`hr:S`，另有 `feat`、`sqi`、
  `cor` 数组。原生 `NewObject` 的顺序是 `(result, progress, sys, dia, hr)`；Java 构造函数映射为 `BpResult(result, sys,
  dia)`，因此 `bp[0]=systolic`、`bp[1]=diastolic`。[V]
- **输入闸门：** 只要 `data`/`count`/…… 中有任何一个为 null，或 `count != 0x14`，`estimateBP` 就退回到 `-8` 默认值。
  **必须正好是 20 个采样的一批。** [V]
- **返回码：** `estimateBP` 返回 `(short)r10`；成功为 `1`，无效输入为 `-8`，其他小数值表示中间/中止状态。消费者把
  `result == 1` 当作成功，`result < 0` 当作失败。[V]

### 2.2 信号链（按调用顺序的导出符号）[V]

1. **`est_bp_proc`** —— 每批的入口；构建内部上下文，并对每个 20 采样批次调用一次 **`estimateBP`**。
2. **直流扣除** —— `estimateBP` 把直流参考保存在一个模块级全局槽里（`.bss`，`+0x1d028`）。初始化时（`param_10 == 1`）它是
   `0`，块计数器（`+0x1d008`）被置为 1；之后每次调用都把计数器加一，**只有当它到达 `0x10`（16）时**，直流参考才会被该批次的
   首个采样（`samples[0]`）覆盖。每个采样都以 `sample − DCref` 进入环形缓冲。第 16 次调用之后，该参考**不会**再自适应。
   **所以 ADC 的绝对中心从不需要匹配某个固定值——只有增益会影响滤波器输出。** [V 两个会话]
3. **环形缓冲 + 重采样** —— 一个 **60 采样**（`0x3c`）的环形缓冲区每次接收扣除后的 20 个采样；填满时，**`spline1_c`** 以
   线性时间标度 `i · 100/250`（常量池 `100.0` 与 `250.0` 位于文件 `0xd208`/`0xd210`）把 **60 → 150** 个点重采样；环形缓冲
   保留最新的 40 个。`spline1_c` 用 `DBL_MAX` 作为「空点」哨兵。[V]
4. **`PPG_main` / `PPG_preprocess`** —— 预热：内部计数器（`> 0xb`，即**前 12 次调用**）会注入合成波形；真正的处理从
   **第 12 次调用**开始。`PPG_preprocess` 对 **64 个 double（`0x200` 字节）**的数据块施加一个以 **`glpf − ghpf`** 实现的
   **四阶 IIR 带通**：第一级 = `glpf`（低通），第二级 = `ghpf`（高通），输出 = **LP − HP**。`PPG_main` 把阶数设为 **4**
   （数组长度 = 阶数+1 = 5，与 §3 的 5 个 double 常量池对应）。[V]
5. **`PPG_represent`** —— 峰值检测 + 模板/相关性质量评估；填充 `EstimateResult` 的 `sqi` / `cor` 质量数组。[V]
6. **`CCD_main` + `ccd_feat_extract` + `setParam`** —— 从带通后的信号构建特征向量。`setParam` 加载可调参数（常量池含
   `1/30`、`5.0`、`0.04`、`0.2`、`1.8`；结构体布局为 [N]，见 §0.3）。[V]/[I]
7. **模型 / 校准** —— **`recal_BP`**、**`multi_cal`**、**`average_mcal`** 把特征合成为 sys/dia。
   `recal_BP(ushort* ref, double* calFeat, double* curFeat, double* out)` 写出 `out[0]=systolic`、`out[1]=diastolic`；
   常量池见 §3。**原版消费者以未校准状态运行**：`[S]` = 全零的 `new short[3]`，`[D]` = 全零的 `new double[16]`
   （应用从不写这两个数组），因此 `estimateBP` 走「不做重校准」的分支，返回原始值而不是重校准变换后的值。当 `[D]` 非零时，
   它要求一个有效参考（`ref_sys ∈ [10,300]`、`ref_dia` 有效、`ref_sys ≥ ref_dia`），否则直接退出。[V]
8. **进度——`calc_progress_rate`** 用一个分段映射（`99, 150, 70, 100, 90, 200`）把内部计数器映射到 `1..99 %`；计数器很高时
   （`>>2 > 0x4a`）钳到 99。`estimateBP` 在某个分支里以 `0.7/0.3` 的权重融合两个子分数，否则直接取 `calc_progress_rate`
   的原值。成功路径上写入的进度是 **100**。[V]
9. **结果** —— 成功时 `estimateBP` 把 sys/dia 的 double 存进共享输出；`est_bp_proc` 把它们四舍五入写入 `res_out`：
   `[0]=round(sys)`、`[1]=round(dia)`、`[2]=hr(pulse)`，把 `out_progress` 设为 `100`，并返回 `1`。[V]

### 2.3 消费者侧状态机（SHM——非原生库）[V]

- **看门狗（`rl.smali`，模式 1，每 200 ms 轮询）：** 当环形写入索引 `fn.d > 0xc8`（200）时，定时器被取消，读游标回拨到
  `d − 0x64`（100），调用 **`resetLibrary()`**（→ 原生 `reset_bp`），然后启动 **10 ms** 的排空定时器（`rl.smali` 模式 0 →
  `zl.e()`）。
- **排空（`zl.smali e()`）：** 每个 tick 弹出一个环形采样；若数据不足（`h.f < h.g`）则记录 `"isReadBufferInvalid"` 并返回；
  在第 **20** 个采样时调用 `estBpProcess(k:[I, 20, f:[S, g:[D])`。
  - `progress` 与上一个底线 `l` 比较：若 `progress <= l`，**停顿计数器 `i`** 加一；当 `i >= 0x16`（连续 22 个停滞批次
    ≈ 440 个采样 ≈ 4.4 秒）时以代码 **3**（`h(3)`）中止并重置 `i`；进度只要有前进就把 `i` 归零。
  - `result == 1` → 写入 Room 数据库并成功结束；`result < 0` → `h(result)` 失败结束；否则通过回调上报进度。
- **给 `BpAdapter` 的提示：** 状态机完全由环形缓冲驱动，所以适配器只需保持*每个事件一个原始采样*和*≈100 Hz*——它已经做到了。

---

## 3. 带来源的常量表（以此为准，SM-R920 R920XXS2DZG3；SHM 1.5.1.022）

### 3.1 库的标识

| 文件 | 位置 | 大小 | sha256 | BuildID |
|---|---|---|---|---|
| `libbp_v3_06_10.so` | SHM 手表版 1.5.1.022，`lib/armeabi-v7a/` | 148 708 B | `9b30c1de424e77b110a8be14bc4152e3b212349af3ca9c564da82e190538d4a9` | `2a2e6587072ff392e959814db9ade834f6cce073` |
| `libshm-bp.so`（JNI shim） | SHM 手表版 1.5.1.022，`lib/armeabi-v7a/` | 6 228 B | `d6f69fe504d21ceefcc184797e57f64ba2133b889ad875483aa05c0387b07b20` | `fa3b74b604bf2b55cf43dc1f1cad76623d93db08` |
| `sensors.default.so`（传感器 HAL） | `fw/SM-R920/R920XXS2DZG3/out/vendorlib/hw/` | 801 612 B | `924fd4fecbad5f46fbdf37522929107f776ded97fcf71a3d02b2408f856ffb49` | （未记录） |

全部为 ELF32 ARM EABI5；`libbp` 由 Android clang 14.0.7 构建，shim 由 clang 18.0.1 构建 [V]。版本
= **3.06.10**（`"%u.%02u.%02u"` @ 文件 `0xa14c`，rodata）[V]。

**地址模型（读表格之前先看这里）。** 在 `libbp_v3_06_10.so` 中：`.text` VA `0xc288` = 文件 `0xc288`，`.rodata` VA
`0x9fe8` = 文件 `0x9fe8`（**VA = 文件偏移**）；`.data` 的 **VA `0x25d90` = 文件 `0x23d90`**，`.data.rel.ro` 的
VA `0x232c0` = 文件 `0x222c0`（**Δ = 0x2000**）。Ghidra 把 PIE 加载在基址 `+0x10000`，所以 Ghidra VA = ELF VA +
`0x10000`。在 `sensors.default.so` 中：文件偏移 = VA − `0x1000`。[V 本次修订——`readelf -SW`；两份记录一致。]

**系数池——裁决后的地址阶梯（全部八个对象，连续，文件 `0x23d90`–`0x23ed0`）。** 代码只通过 GOT 引用**四个 `_byte`
孪生对象**（`.got` 中的 `R_ARM_GLOB_DAT`）；不带 `_byte` 的同名孪生对象与它们字节相同，且未被引用（§0.2 第 1 项）。
全部都是 5 个 double（40 字节）[V 本次修订]：

| 对象 | ELF VA | 文件偏移 | 引用 | 值（5 个 double） |
|---|---|---|---|---|
| `glpf_coefB_byte` | `0x25d90` | `0x23d90` | GOT 0x24b50 | `7.957016345209317e-05, 3.182806538083727e-04, 4.77420980712559e-04, 3.182806538083727e-04, 7.957016345209317e-05` |
| `glpf_coefA_byte` | `0x25db8` | `0x23db8` | GOT 0x24b4c | `1.0, -3.475022404941131, 4.558511914371504, -2.672919854274467, 0.590703467459327` |
| `ghpf_coefB_byte` | `0x25e30` | `0x23e30` | GOT 0x24b48 | `6.300711549722671e-10, 2.520284619889068e-09, 3.780426929833602e-09, 2.520284619889068e-09, 6.300711549722671e-10` |
| `ghpf_coefA_byte` | `0x25e58` | `0x23e58` | GOT 0x24b44 | `1.0, -3.973730046565231, 5.921534645073681, -3.921876509896709, 0.9740719214693984` |
| `glpf_coefB` | `0x25de0` | `0x23de0` | —（未引用） | 与 `glpf_coefB_byte` 字节相同 |
| `glpf_coefA` | `0x25e08` | `0x23e08` | — | 与 `glpf_coefA_byte` 字节相同 |
| `ghpf_coefB` | `0x25e80` | `0x23e80` | — | 与 `ghpf_coefB_byte` 字节相同 |
| `ghpf_coefA` | `0x25ea8` | `0x23ea8` | — | 与 `ghpf_coefA_byte` 字节相同 |

`glpf` 对是 `glpf − ghpf` 带通（§2.2 第 4 步）的低通级，`ghpf` 对是高通级。分析员附录中的 VA
（`0x25de0/0x25e08/0x25e80/0x25ea8`）与确认方的文件偏移（`0x23d90/0x23db8/0x23e30/0x23e58`）指的就是这两份副本；两边的
数值相同（已做字节核对）[V 本次修订]。

### 3.2 管线与模型常量（全部为 `[V]`，本次修订做过字节重读）

| 常量 | 值 | 来源 |
|---|---|---|
| 每批采样数 | **20**（`0x14`）；`!= 0x14` ⇒ 报错 | `estimateBP` 的 `cmp r5,#0x14` @ Ghidra `0x1cf8a` / 文件 `0xcf8a` |
| 直流参考锁定 | 首个采样，锁在第 **16** 次处理调用（`+0x1d028`）；计数器 `+0x1d008` 初值 1 | `estimateBP` |
| 环形深度 / 重采样 | 环形 **60**（`0x3c`）→ **150**（`0x96`），轴 `i·100/250`，保留最新 40 个 | `estimateBP`/`spline1_c` |
| 重采样标度 | **100.0** @文件 `0xd208`，**250.0** @文件 `0xd210` | `estimateBP` 常量池 |
| 预热 | **12** 次处理调用（计数器 `> 0xb` 期间注入合成波形） | `PPG_main` |
| 带通阶数 / 块大小 | 阶数 **4**（5 个系数），块 **64** 个 double（`0x200` 字节），输出 = LP − HP | `PPG_preprocess`/`PPG_main` |
| `estimateBP` 轴/质量常量池 | **100.0, 250.0, 300.0** @文件 `0xd208` | [V 本次修订] |
| `estimateBP` fs/质量阈值 | **11.4, 3.6, 0.7, 0.3** @文件 `0xd740` | [V 本次修订] |
| `estimateBP` 融合权重 | **0.7** @文件 `0xd750`，**0.3** @文件 `0xd758` | [V 本次修订] |
| `calc_progress_rate` 常量池 | **99.0, 150.0, 70.0, 100.0, 90.0, 200.0** @文件 `0xc438`；计数器高时 `>>2 > 0x4a` 钳到 99；成功时进度 100 | [V 本次修订] |
| `recal_BP` 常量池（A） | **1.22, 0.07, 0.9, 1.1, 1.18, 1.2, 0.8, 3.1622776601683795 (√10), 0.65, 1.3, 0.95, 1.4142135623730951 (√2)** @文件 `0xc870` | [V 本次修订] |
| `recal_BP` 常量池（B） | **1.3, 2.4, -0.6, -0.41, -0.47, 0.47, 1.8560434585785424, 1.4, 0.6, 0.4, -0.4, 0.3999999999999999, 0.7, 50.0, 1.8, 100.0, 83.33333333333333, 42.0, 1.02, 4.000001, 15.000001, 10.000001, -13.2, 30.4, -20.6** @文件 `0xcdf8`–`0xceb8` | [V 本次修订] |
| 参考有效性闸门 | `ref_sys ∈ [10,300]`、`ref_dia ≥ 10`、`ref_sys ≥ ref_dia`（仅当 `[D]` 非零时） | `estimateBP` |
| 版本字符串 | `"%u.%02u.%02u"` @文件 `0xa14c` → **3.06.10** | [V 本次修订] |

### 3.3 消费者侧（smali）常量 [V]

| 常量 | 值 | 来源 |
|---|---|---|
| 看门狗周期 | `0xc8` = **200 ms** | `sl.g()` `scheduleAtFixedRate(…, 0, 0xc8)` |
| 看门狗触发 | 环形写入索引 `> 0xc8`（200 个采样）；丢弃 100（`−0x64`）、`resetLibrary()`、以 10 ms 重启 | `rl.smali` 模式 1 |
| 排空周期 / 批量 | 每 tick `0xa` = **10 ms**；每次 `estBpProcess` 调用回收 **20** 个采样（`0x14`） | `rl.smali` 模式 0、`zl.smali` |
| 环形深度（消费者） | **4096** 个 float（`fn.h:[F`，掩码 `& 0xfff`） | `pl.smali` |
| 中止 / 停顿 | 进度停顿计数器 `>= 0x16`（**22**）⇒ `h(3)`（中止码 **3**） | `zl.smali` |
| 成功 / 失败码 | `result == 1` 成功（写入并停止）；`result < 0` 失败 | `zl.smali` |
| 拦截的传感器类型 | `0x1c`（**28**，`TYPE_BP`）；数据键 `"green_raw"` | `BpAdapter`；`patches.zh-CN.md` 7c/7d 两行 |

---

## 4. `BpAdapter` 的修正——仅作报告，未实现

**从结构上说：没有。** 格式（每个事件一个原始 int）、通道数和标称速率都已与原版路径一致，而且原生库自己会去掉直流，所以绝对
偏移的差异会被吸收。唯一的候选修正，按优先级排列（每条都只用一行写「需要做什么」；由机主决定）：

1. **有条件地施加每采样常数增益——仅当某次设备测试真的显示出传感器 28 与 61 之间存在 AFE 差异时。** 因为 `estimateBP` 会
   减去自己的直流参考（§2.2 第 2 步），两条通道之间纯粹的*偏移*无关紧要；只有**增益比**会重新缩放模型所用的特征比值。
   *需要做什么：* `green' = green * k`（可选再加 `+ b`），其中单个常数必须来自硬件/配置来源——**不能**从这些二进制中凭
   想象造出来（它们不含每通道的 AFE 增益）。[V note 70 §c1；C note 90 §Q7]
2. **速率耦合——仅当实际投递的 `PPG_ON_DEMAND` 速率可测地 ≠ 100 Hz 时。** 排空是与到达解耦的固定 10 ms/1 采样定时器，
   所以如果源更慢或更快，原生库基于计数的时序（预热 12 次调用、第 16 次调用建立基线、200 采样看门狗）就会漂移。
   *需要做什么：* 把 `deliver` 的节奏调到 100 Hz，或者预先重采样——只有在测量显示确有偏差时才做。[V note 70 §c4；§1.2]
3. **质量门控——可选，并非必需。** 消费者忽略 `green_status`；适配器已经记录 `adc abnormal=n/N` 并照常喂数据，与原版 HAL
   一致。*需要做什么：* 什么都不用——只把状态留在日志里才是忠实的行为。[V §1.4]
4. **保活用的平线数据（首个真实采样之前以 10 Hz 发 `green_raw = 0`）——有意为之，且是安全的。** 原生库的预热 + 去直流
   不会从平线数据里产生脉搏；保活在 `everReal` 之后停止。*需要做什么：* 什么都不用。[V `BpAdapter`；§2.2]

没有改动任何代码：本节只是一份报告（`AGENTS.md`，交接 §8——只报告需要的修正，由机主决定）。

---

## 5. 未决问题（只能在设备上测，或无法钉死）

每一项都对应一个设备测试；BP 的设备测试是一次**探测会话：在打过补丁的 SHM 跑真实血压测量时记录 `PPG_GREEN`**（机主正常
操作手表；把绿色数据流 + BP 结果 + logcat 拉下来）。设备会话需机主批准；手表的无线 adb 只服务一个客户端。

1. **BPManual（传感器 28）的标称速率。** PPG100Hz = 100 Hz 是 [V]；BPManual ≈ 100 Hz 是 [C]（由消费者节奏推断；类型 0x1c
   的 HAL `maxDelay` 未复现，§0.2 第 5 项）。*测试：* 在设备上读取类型 0x1c 的 HAL 传感器信息，并实测真实的投递速率。
   → §1.2、§4 第 2 项。
2. **green_raw 的 AFE 增益 / 光到码的转换**——任何被分析的二进制中都没有增益表；承载它的中枢镜像（`os.checked.bin`）
   **并非以明文随固件发布**（加密阻塞点，§1.5）。*测试：* 在真实血压测量期间记录 `PPG_GREEN`，把记录到的绿色统计量与原版
   投递契约对比，从而把传感器 28↔61 的增益比量化为一个精确常量；只有到那时 §4 第 1 项才适用。只能在设备上测量。
   → §1.5、§4 第 1 项。
3. **运行时校准值**（参考血压 `[S]` 与 16 个 double 的特征 `[D]`）。原版消费者硬编码为零、以未校准状态运行；负责填充它们的
   校准流程不在被分析的产物中。*测试：* 抓取校准流程在运行时喂入的值（logcat / 一次挂钩运行）——否则适配器未校准的默认行为
   就是发布时的行为。→ §2.2 第 7 步、§0.4 第 3 项。
4. **`_byte` 孪生对象重复的原因。** 四个系数数组以两份字节相同的副本发布，且只有 `_byte` 孪生对象被 GOT 引用；*为什么*如此
   是编译器/性能模式的产物，无法从二进制判定。无法靠设备了结；按 [N] 记录（没有更多静态材料）。→ §0.2 第 6 项。
5. **`PPG_ON_DEMAND` 向第三方 HTS 客户端的投递节奏——已实测（2026-10-14）。** 协议规定每个传感器事件一个数据点（100 Hz
   族），`PpgOnDemandTracker` 把传感器事件一对一映射；现在设备上的运行从端到端确认了第三方批次的节奏。打过补丁的 SHM
   `BpAdapter` 客户端自己的统计行（每 **100 批**打印一次）显示 `stats: n=100 … adc abnormal=0/100`，大约每秒一行，即
   **每个 `onBatch` 一个采样、约 100 批次/秒 ≈ 100 采样/秒**，且每个窗口里都有 **0 个异常**采样（103 行中共 10 300 个绿色
   采样，两个会话）；这些行里的 `min/max/mean` 就是原始绿色 ADC 计数（整个运行跨度 ≈ **+2.0e5 … −4.1e5**）。
   [V——`$CACHE/bp-logcat.txt`，2026-10-14] → [health-tracking-protocol.zh-CN.md](health-tracking-protocol.zh-CN.md)
   §4.3/§4.4；§1.2。
6. **扫描根目录之外的库。** 只搜索了 SHM/Watch8 树下的 `armeabi-v7a` 以及 SM-R920 的 `sensors.default.so`；`/odm/lib`、
   `/product/lib`、`/system_ext/lib` 没有扫（配方 note 30）。如果那里有某个生产者侧的库在 HTS 之前重新缩放了绿色值，本分析
   就看不到它。*测试：* 对这些根目录做一次固件扫描（重新拉取代价不高），再加上上面的设备抓取。→ §1.1。

用于了结第 1、2 项的对比 CSV 来自需机主批准的 BP 设备会话；它们会在该会话之后落入分析缓存，按设计并不在本文中。
（第 5 项已由上面 2026-10-14 的 logcat 了结，而不是靠 CSV。）

---

## 6. 范围与证据

**已分析的二进制与解码树：**

| 文件 | 位置 | 哈希 / 身份 |
|---|---|---|
| `libbp_v3_06_10.so` | `watch8-crash/shm/lib/armeabi-v7a/` | 148 708 B；sha256 `9b30c1de…`；BuildID `2a2e6587…` [V] |
| `libshm-bp.so`（JNI shim） | `watch8-crash/shm/lib/armeabi-v7a/` | 6 228 B；sha256 `d6f69fe5…`；BuildID `fa3b74b6…` [V] |
| `sensors.default.so`（传感器 HAL） | `fw/SM-R920/R920XXS2DZG3/out/vendorlib/hw/` | 801 612 B；sha256 `924fd4fe…` [V] |

阅读过的解码树（仅用于溯源，未复制任何代码）：SHM 手表版 1.5.1.022 的 smali 消费者链（`pl`、`rl`、`zl`、`sl`，以及
`SemBpManualSensorEvent` 类）、传感器服务 jar（`BPManualHandler`、`PPG100HzHandler`）、HTS 的 `PpgOnDemandTracker` /
`ServiceDataPoint`，以及 HAL 包装（`HRMBPSensor`、`PPG100HzSensor`）[V 两个会话]。没有复制任何厂商代码主体——只有
导出/局部符号名、类名、文件偏移和常量。

**未分析的部分**（明确声明，不做遮掩）：

- **传感器中枢的 AFE/LED/PD 配置**——它的镜像 `os.checked.bin` 并非以明文随固件发布（加密阻塞点，§1.5）；手动血压与 PPG
  之间的绿色增益比，无法从已拉取的固件中恢复。
- **`setParam` 可调参数结构体的布局**（部分；[N]，§0.3）——影响调参，不影响输入契约。
- **扫描根目录之外的库**（§5 第 6 项）。
- **设备**：2026-10-14 那次打过补丁的 SHM `BpAdapter` logcat 观察到了投递速率和第三方批次节奏（§1.2、§5 第 5 项）；
  AFE 增益比和运行时校准值在硬件上仍未验证（增益需要一次用袖带校准过的系统 SHM 测量；原版消费者以未校准状态运行——§2）。
- 对七个手表系列的 `libbp` / HAL 做**逐机型对比**（只分析了 SM-R920 的 SHM 1.5.1.022 + HAL；SpO2 的载体在各系列间字节
  相同，但这一点没有为 BP 重新确认）。
- 对任何输出的临床验证；以及任何实现改动（仅报告，§4）。

`docs/spo2-calibration.zh-CN.md` 与 `docs/ecg-calibration.zh-CN.md` 被用作格式模型，且**未被改动**；
`docs/health-tracking-protocol.zh-CN.md` §4.2–4.4 与 `docs/patches.zh-CN.md` 的 7c/7d 两行只做了交叉引用，没有复制内容。
