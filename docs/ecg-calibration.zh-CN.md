# ECG 校准与数据格式 —— Galaxy Watch（净室规范）

> 中文翻译版 · 原文：[docs/ecg-calibration.md](ecg-calibration.md) · 随镜像同步更新，如有偏差以英文原文为准。

2026-10-15 根据机主自有设备的官方固件重建，用于 OpenSHM 的 `EcgAdapter` —— 它为手表 SHM 的 ECG 流程（[patches.md](patches.zh-CN.md) 手表第 7/7b 行）提供由健康追踪服务送达的 ECG（[health-tracking-protocol.md](health-tracking-protocol.zh-CN.md) §4）。只记录数据手册级的事实 —— 输入、格式、缩放与采样率结论，每条都带出处（二进制文件 + 构建 + 偏移，或 smali 文件 + 方法）。不含反编译代码；公开/导出的符号名与类名仅作出处标注。每条事实都是从机主设备所运行的二进制中、通过对官方固件做静态分析读出的。

目的：并列陈述**原版 ECG 契约**（SemSensorServices 类型 `0x1b`）与**HTS/适配器契约**，给出每条缩放/采样率/滤波结论的出处，并给出 `EcgAdapter` 的**等价性判定**。§5 列出了只有设备实测才能确定的事项；没有任何掩饰。

出处约定：引用 "note 70"（分析者工作记录）、"note 90"（独立确认记录）与 "note 95"（合并变更日志）指的是保存在本仓库之外的分析工作目录中的带日期工作记录；本文档不依赖它们也可独立阅读。证据标记：

- **[V]** —— 已验证：在所引用记录的会话中读取或执行过（字节读取、反汇编/反编译阅读、smali 阅读、哈希计算）。
- **[C]** —— 已独立确认：由第二个会话复现；该过程产生的更正是权威的（§0.2）。
- **[I]** —— 推断：与证据相符，但未被直接证明。
- **[D]** —— 由已验证事实在此推导得出。
- **[N]** —— **未记录**：记录中没有这一细节；绝不臆造。

基线设备/构建：**SM-R920（Galaxy Watch5 Pro），`R920XXS2DZG3/R920OXM2DZG3`（CSC ARO）** —— 机主的设备与正在运行的构建 —— One UI 8 Watch / Android 16，32 位用户空间（`/system/lib`），Exynos W920。已安装的 HTS 为 1.7.00.05（versionCode 170005001），与所分析的 APK 一致。固件从三星的 FUS 服务器拉取，并按 recipe note 30 解包；HAL 与框架的事实来自解出的文件（§6）。

---

## 0. 验证状态 —— 哪些已独立确认、哪些没有

### 0.1 已独立确认（两个会话；确认会话从二进制重新推导了每一个值）

| 结论 | 首次陈述 | 由谁确认 |
|---|---|---|
| HAL 注册与身份：handle `0x11`、SemSensorServices id `0x1b`（27）、事件类型 `0x11025`、读取长度 `0x88` | note 70 §2.1 | note 90 §Q1（新建 Ghidra 项目 + 字节读取） |
| 生产者帧格式：`HEADER = 2`、`VERSION_INDEX = 1`（`=1`）、`MODE_INDEX = 0`（`DATA=0`/`DIAGNOSIS=1`）、`DATA_SIZE = 0x80`、`GAIN_FACTOR = 2.661416696947674e-4` | note 70 §2.2 | note 90 §Q2 |
| 消费端缩放：中心值 `0x200000`、LSB、不可用哨兵值 | note 70 §2.2/A3 | note 90 §Q3 |
| `raw[]` 槽位布局（ADC `raw[4..13]`；导联 `raw[14]` 位 16-23；计数 `raw[15]` 位 8-15；seq `raw[15]` 位 0-7；阈值 `raw[25]`/`raw[26]`；`adc_offset` v1 `raw[29]` / HTS 解析所得 `raw[20]`） | note 70 §2.2 | note 90 §Q4 |
| 采样率常量：字面量 `0x1f4`（500）与每样本 `0.002 s` 的步长 | note 70 §2.5 | note 90 §Q5 |
| 适配器输出与常驻的 SHM 消费端（`pl`/`c90`/`f80`）一致，另有 §4 中的偏离 | note 70 §3/§5 | note 90 §Q6 |

### 0.2 确认过程产生的更正（权威 —— 请使用这些值）

- **生产者 v1 的第二个 PPG 绿光字是 `raw[21]`（字节 0x56），不是 `raw[27]`。** note 70 §2.2 把 v1 的绿光对写成 `[raw[18], mux? raw[27]:0]`；note 90 §Q4 在字节 `0x4a`/`0x56` 处读到这一对 ⇒ `raw[18]`/`raw[21]`（它的 HTS 旧版路径用的也是同一对 `raw[18]`/`raw[21]`）。note 70 自己的 HTS 章节已经与 `raw[21]` 一致。**使用 `raw[21]`**（§1.2）。
- **有效信号带由数据决定，而不是固件里的 `±5 mV` 常量。** SHM 的有效性窗口来自生产者的 `raw[25]`（上界）与 `raw[26]`（下界）[note 90 §Q3]。HAL、框架或 SHM 路径中都不存在 `±5 mV` 字面量（对 `5.0f`/`5.0` 做 float/double 扫描 → 0 命中；只出现 int `0x200000`）[note 90 §Q3/§4]。`±5 mV` 窗口是**适配器自己的替代**；note 70 的对比表（§3）已相应更正。
- **有效性窗口极性已修正：** **下界 = `raw[26]`，上界 = `raw[25]`**（以 mV 表示）[note 90 §Q3]；note 70 记录了两个缩放表达式，但没有指定上/下界。
- **计数字对旧版消费端有影响。** 适配器把 `count = 10` 写入 `raw[15]` 位 8-15；SHM 的 `pl` 接受任何非零值都当作 10，但 HTS 旧版解码器映射为 `count == 1 ⇒ 10，否则 5` [note 90 §Q6.1]。取值 `1` 可同时满足两个消费端。（note 70 没有指出这一点。）
- **两个编号空间彼此不同，不可混为一谈：** SemSensorServices 的小 id `0x1b`（27）与 `sensors_event_t.type` 的 `0x11025` [note 90 §Q1]。note 70 同时给出了这两个数字，但没有点明这一区别（§1.3）。
- **补充了标注器身份。** note 90 §Q5 给出了标注器二进制的 sha256（`d01518cf…`、`bcdb977e…`）、`500.0`/`0.002` 常量偏移，以及 `SamsungOfflineECG_Process500_1` 符号；note 70 §2.5 只提到 `…_LP_50_500` / `…_LP_50_250` 滤波符号。
- **HAL 中孤立的 `500` 整数无法归因。** note 90 §Q5/§4 在 ELF 虚地址 `0x856c`（文件 `0x756c`）处发现一个 int `500`，它位于嵌在 `.text` 中的配置表里，不属于任何已识别的 ECG 路径；**不计入** HAL 采样率证据。note 70 §2.1 未提及它。

### 0.3 独立性说明，以及未经独立确认的单会话结论

**独立性说明（如实记录，不夸大）。** 确认记录自己的 §5 声明其会话「从未打开过第一位分析者的 ECG 笔记」。但合并变更日志记载，在那次会话中**一次 grep 预览曾把分析者笔记（note 70）的几行片段显示出来**，之后笔记才被关闭 [note 95]。§0.1 的每个值仍然是用全新的 Ghidra 项目、字节读取与 `capstone`/`pyelftools` 解码从二进制**重新推导**出来的 [note 90 §0]，但选题过程并非完全不知道 note 70。因此独立性是**部分的**：把 §0.1 当作独立的二进制重读，而不是完全盲态的复现。已确认的各行仍标记为 [C]。

**单会话、未经独立确认**（仅 note 70）：

- HAL sensor-info 记录值：`minDelay = maxDelay = 10000 µs`、maxRange 1000.0、resolution 1.0、power 0.01、flags 0x2、芯片标识字符串（`AFE4500S/AFE4510S ECG`）[V]。
- HAL `parse` 中 24 位 µs 时间戳计数器的推导 [V]。
- 框架 **v2** 字段映射中超出 note 90 重读槽位的细节 [V]。
- `f80`/`u70` 的定时器调度（100 ms / 20 ms / 5000 ms）以及内部 250 与 500 的不一致 [V]。
- `tx0`/`sa2` 的注册取值与 `EcgLibrary.init` 的参数列表 [V]。
- `libshm-ecg.so` / `libshm-ecg-2.0.so` 的**哈希未记录**在两份笔记中 [N]（§6）。
- 下文中所有标记为 [I] 的内容。

---

## 1. 原版 ECG 路径全链路

### 1.1 HAL 生产者 —— `ECGSensor`（`sensors.default.so`）

- 注册（`_GLOBAL__sub_I_ECGSensor.cpp` @ Ghidra `0xa9370`）：`HubConnection::addSemPhysicalSensor(hub, 0x11, 0x1b, this)` —— **handle `0x11`、SemSensorServices id `0x1b`（27）** [V+C note 70 §2.1 / note 90 §Q1]。
- 构造函数（@ Ghidra `0xa8c28`）调用 `SemPhysicalSensor::SemPhysicalSensor(this, 0x11, 0x11025, name)` —— **事件类型 `0x11025`**；并把读取长度字段设为 `this+0x1c = 0x88`（136）[V+C]。
- `getSensorInfo`（@ Ghidra `0xa8ccc`）返回位于 Ghidra `0xd1040`（ELF 虚地址 `0xc1040`，文件 `0xbe040`）的静态 sensor-info 记录：vendor `"Samsung Inc."`、stringType `"com.samsung.sensor.ecg"`、permission `"com.samsung.permission.SSENSOR"`、handle `0x11`、type `0x11025`、version `1`、maxRange `1000.0`、resolution `1.0`、power `0.01`、**minDelay = maxDelay = 10000 µs**、flags `0x2` [V note 70 §2.1；该记录未被 note 90 重读]。
- 名称/版本在运行时从 sysfs 填充（`/sys/class/sensors/ecg_sensor`，`atoi`）；版本只以 **1 或 2** 暴露（其他值记录日志并回退为 1）[V note 70 §2.1]。
- `readSensorData`（@ Ghidra `0xa8ec8`）从 sysfs fd 最多读取 `this+0x1c = 0x88` 字节，拒绝 `iVar1 < 0x80`，然后通过 vtable 槽调用 `parse` [V+C]。
- `parse`（@ Ghidra `0xa8f50`）构造 Java 可见的消息 **`[mode, version, 0x80-byte blob]`**，并用 `SemSensorServicesCallbackManager::sendDataCallback(0x1b, data, ts)` 发送 [V+C]：
  - `blob[0] = 0`（mode DATA）；`blob[1] = 1`（version；取 ELF `0xC1048` 处该字的低字节）；随后逐字节复制 `0x80` 字节载荷（`memcpy(blob+2, src, 0x80)`）—— 总计 `130 = 2 + 0x80` [V+C note 90 §Q2]。
  - **时间戳**：基准墙上时钟 ms + `accumulated_µs / 1000`，其中 `accumulated` 由 **blob 字节 `[0..2]` 中的 24 位计数器**累加得到，回绕值 `0x1000000`；其单位是 **µs** [V note 70 §2.1；note 90 未覆盖]。
  - `0x88` 读取中的字节 `[0x80..0x87]` 只填入 `sensors_event_t`（不发给 Java）[V note 70 §2.1]。
- 同一二进制中的芯片标识字符串：`"AFE4500S ECG"`、`"AFE4510S ECG"`、`"ECG_HEAVY_SIGNAL_NOISE"`；sysfs `/sys/class/sensors/ecg_sensor/{mode,leadoff}`；导联脱落/自诊断位于 `EcgDiagnosis` 类（`init`/`setMode`/`getLeadoff`/`checkElectrode`）[V note 70 §2.1]。
- **HAL 中不含采样率常量。** 唯一形似采样率的值是 sensor-info 的 `minDelay = maxDelay = 10000 µs`；每个事件的样本数由 hub（blob 的 `mux` 字节）决定，而 HAL 并不设置它 [V note 70 §2.1；孤立的 `500` 整数无法归因，见 §0.2]。
- 事件结构体建模的注意点 [note 90 §3]：`parse` 把 `0x11025` 写在 `event + param_2*0x68 + 8`，并以 `0x68` 步长复制载荷；数组步长语义尚未完全确定，但每个写入的值（`type = 0x11025`、`sensor = 0x11`、0x80 字节载荷）都是明确的。

### 1.2 框架生产者 —— `ECGHandler`（框架传感器服务）

`parse(byte[], long)`：`mode = byte[0]`（0 = DATA，1 = DIAGNOSIS）；对 DATA，`version = byte[1]` 选择 v1（`== 1`）或 v2（`== 2`）。静态常量 [V+C note 70 §2.2 / note 90 §Q2]：`HEADER = 2`；`VERSION_INDEX = 1`；`MODE_INDEX = 0`；`ECG_DATA_SIZE = 0x80`；`GAIN_FACTOR = 2.661416696947674e-4`（字面量位模式 `0x3f31711dc47711dc`）。`setFeatureSupportMap` 无条件设置 **`parsed_data = true`** 与 **`diagnosis = true`** [V note 70 §2.2]。

共享的 `0x80` 字节载荷即 `raw[0..31]` —— 32 个小端 int32，位于字节 `2 + 4i`。

**v1 字段映射**（`raw[i]` = 位于字节 `2 + 4i` 的 int32 LE），已应用 §0.2 的更正：

- `ecg[10] = raw[4..13]`；每个 `ecg = (raw[i] − adc_offset) × GAIN_FACTOR` [V]。
- `adc_offset = raw[29]`（int @ 字节 `0x76`）[V+C]。
- `mux = byte[0x3f]` → `0 ⇒ ecg_count 5, ppg_green_count 1`；`1 ⇒ 10, 2`；其他值 `⇒ 0, 0` [V]。
- `lead_off = byte[0x3c] & 0xff`（= `raw[14]` 位 16-23）[V+C]。
- `pattern = byte[0x3e] & 0xff`（= `raw[15]` 位 0-7）[V+C]。
- `positive_threshold = round((raw[25] − adc_offset) × GAIN_FACTOR)`；`negative_threshold = round((raw[26] − adc_offset) × GAIN_FACTOR)` [V]；字节 `0x66`/`0x6a` ⇒ `raw[25]`/`raw[26]` [V+C]。
- `accuracy = byte[0x6e] & 0xff`（= `raw[27]` 位 0-7）[V+C]。
- PPG 绿光 `[raw[18], (mux == 1) ? raw[21] : 0]` [V；**C 更正见 §0.2**]。
- PPG 红外 `[raw[16], (mux == 1) ? raw[19] : 0]` [V+C]。

**v2 字段映射：**

- `timestamp = long @ 字节 0x0a` [V+C]。
- `ecg_count = byte @ 0x19` [V+C]。
- `adc_offset = raw[20]`（int @ 字节 `0x52`）[V+C]。
- `ecg[10] = float @ (0x1a + 4i)` [V+C]。
- `lead_off = byte[0x17] & 0xff`；`pattern = byte[0x16] & 0xff` [V+C]。
- `positive/negative_threshold = short @ 字节 0x6 / 0x8` [V+C]。
- `accuracy = byte[0x18] & 0xff` [V]。
- PPG 绿光 `[raw[16], raw[17]]`；PPG 红外 `[raw[18], ecg_count == 10 ? raw[19] : 0]` [V+C]。

### 1.3 两个编号空间（不要混淆）

- **SemSensorServices id 空间：** `0x1b` = 27 —— 框架 `ECGHandler.setAttribute`、HTS 能力查询（`sb.k()` 返回 `0x1b`）、SHM 的 `sa2` 包装注册以及 `SensorType.TYPE_ECG` 日志（`TYPE_ECG:27`）都使用它 [V+C note 90 §Q1]。
- **`sensors_event_t.type` 空间：** `0x11025` —— 由 HAL 的 `parse` 写入；`SensorType.TYPE_WEAR_ECG = 0x11025` [V+C note 90 §Q1]。

它们是「ECG」的两种不同编码：`0x1b` 是注册/能力 id，`0x11025` 是事件结构体的 `type` 字段。适配器的 `TYPE_ECG = 27` 属于第一个空间；HAL 的事件身份属于第二个空间。

### 1.4 HTS 重编码（`sb`/`tb`/`t3` + `EcgTracker`）

HTS 重编码器解码同一个 `0x80` blob，并重新输出逐样本的数据点值。线路值位置、每批次内字段的放置（导联/序列/阈值只出现在数据点下标 0）以及墙上时钟时间戳语义，均规定在 [health-tracking-protocol.md](health-tracking-protocol.zh-CN.md) §4.1–4.3；此处**不予重复**。

- `sb.n()` 设置标志 `g = isFeatureSupported(0x1b, "parsed_data")`（方法缺失 → false）；`sb.m` 据此分派 [V note 70 §2.3]。
- **解析分支**（本构建实际运行的分支，§4）：`offset = raw[20]`；`ADC[i] = raw[4+i] − raw[20]`；`mV[i] = getEcg()[i]`；每点 PPG 绿光 `= getPpgGreen()[i] − getAdcOffset()`；`lead = getLeadOff() == 0 ? 0 : 5`；`sequence = getPattern()`；阈值 ADC `= raw[25]/raw[26] − offset`；阈值 mV `= getPositiveThreshold()/getNegativeThreshold()`；`ts = System.currentTimeMillis()` [V+C]。
- **旧版分支：** `count = ((raw[15] >> 8) & 0xff) == 1 ? 10 : 5`；`ADC[i] = raw[4+i] − 0x200000`；每个 `mV = −9999.0f`（位模式 `0xC61C3C00`，smali 字面量 `const, -0x39e3c400` —— **不是** `0xc6390000`）；PPG 绿光 `[raw[18] − 0x200000]`（count 5）或 `[raw[18] − 0x200000, raw[21] − 0x200000]`（count 10）；`lead = (raw[14] & 0xff0000) >> 16`；`sequence = raw[15] & 0xff`；阈值 ADC `= raw[25]/raw[26] − 0x200000`；阈值 mV `= 0f` [V+C note 70 §2.3 / note 90 §Q3/Q4]。
- `Ltb` 字段（来自其 `toString`）：`a` 时间戳、`b` ecgAdc、`c` ecgMv、`d` ppgGreen、`e` leadOff、`f` sequence、`g` thresholdMax(adc)、`h` thresholdMin(adc)、`i` thresholdMaxMv、`j` thresholdMinMv [V note 70 §2.3]。
- `EcgTracker.fetchOtherValueFromData` 构造数据点值列表；在下标 0 处：`[0] = (adc, mv)`、`[1] = ppgGreen[0]`、`[2] = leadOff`、`[3] = sequence`、`[4] = (g, i)`、`[5] = (h, j)` [V note 70 §2.3]。
- 适配器摄取（`hsdk/ServiceProtocol.parseBatch`）：读取值位置 0 → mV float；仅当 `i == 0` 时读取 `[2]` 导联、`[3]` 序列、`[4]` maxTh、`[5]` minTh；把 `MV_UNAVAILABLE = −9999.0f` 映射为 NaN；线路码 `CB_DATA = 1`、`CB_ERROR = 2`、`CB_FLUSH = 3` [V 对适配器的阅读；§4]。

### 1.5 SHM 消费端（`pl` / `c90` / `f80`）

- `pl`（解码送达的原始 `int[]`）：`lead = (raw[14] & 0xff0000) >> 16`；`sequence = raw[15] & 0xff`；`count = ((raw[15] & 0xff00) >> 8) == 0 ? 5 : 10`；循环 `c90.k[c90.g++] = (raw[i] − 0x200000) × 2.6614e-4 × c90.d`，其中 `c90.g` 上限为 `0x3a98`（15000）；第一遍设置 `c90.e = (raw[25] − 0x200000) × scale` 与 `c90.f = (raw[26] − 0x200000) × scale` [V+C note 70 §2.4 / note 90 §Q3/Q4]。
- 有效性窗口极性：**下界 = `raw[26]`，上界 = `raw[25]`**（以 mV 计）；当某个样本落在 `[raw[26], raw[25]]` 之外时，`f80` 会标记 `"Invalid Signal Value Range"` [C note 90 §Q3]。
- `c90`：`k = double[15000]`；`d = +1`；`g,h = 0`；`i,j` 为 bool [V note 70 §2.4]。
- `f80`（TimerTask，两个变体）：process 变体的守卫条件为 `c90.h + 10 <= c90.g`；每次运行输出 **5 个输出样本**，每个是 `c90.k` 中相邻 2 个条目的平均（2:1 抽取）；每个样本 `g80.l++`；每样本时间戳步长 **0.002 s**（位模式 `0x3f60624dd2f1a9fc`）；当 `g80.l >= 0x1d4c`（7500）时构造报告，并把其采样率标为 **`500.0`**（位模式 `0x407f400000000000`）；倒计时变体递减 `g80.n` [V note 70 §2.4；`0.002` 步长由 note 90 §Q5 确认]。
- `u70.start`：`EcgAlgorithmLoader.load().init()`；`c90.i = true`；`g80.j = currentTimeMillis()/1000.0`；`l = k = 0`；`n = 0x12c`（300）；Timer `g80.m` = f80 变体 0，周期 **100 ms**（倒计时 → 30 s）；Timer `g80.g` = f80 变体 1，周期 **20 ms**（处理 → 5 个样本 / 20 ms = 250 Hz 输出）；活动计时器 `0x1388`（5000 ms）[V note 70 §2.4；单会话]。
- `tx0.g` 初值 `0x32`（50）；`EcgReadyActivity` 设置 `tx0.g = sa2.b(0x1b, "parsed_data") ? 0x32 : 0x64`（50 与 100），并通过 `sa2.c(listener, 0x1b)` 注册（2 参数 `registerListener`，无采样率属性）[V note 70 §2.4]。
- `sa2` = SensorManagerEx 包装：`a` isAvailable、`b` isFeatureSupported、`c` registerListener→int（0=ok）、`d` setAttribute、`e` unregisterListener [V note 70 §2.4]。

### 1.6 SHM 原生 ECG 栈

- `libshm-ecg.so` 的 NEEDED：`libcalctruefs.so`、`liboffline_filter.so`、`libfinalrhythmclassification.so`、`libsamsung_ecgannotator.so`；v2.0 集合形状相同 [V note 70 §2.5]。
- `EcgLibrary.offlineSignalFilter([D)` 调用 `nativeOfflineSignalFiltering(500, samples)`：**字面量 `0x1f4`（= 500）** 在 smali 中读到（v1 @ 第 512 行，v2 @ 第 540 行），并经 JNI 传入 `OfflineSignalFiltering(fs, …)` [V+C note 70 §2.5 / note 90 §Q5]。
- `EcgLibrary.offlineFilter([D)` 分配 `120000` 字节缓冲区 = **15000 个 double**（500 Hz 下 30 s）[V note 70 §2.5]。
- `nativeOnlineSignalFilter_Init()` **不接受 fs 参数**（采样率在标注器内部通过跳转表选择）。标注器导出以采样率命名的滤波变体：`Samsung_IIRFilter_Float_Init_LP_50_500`（500 Hz 下的 50 Hz 低通）与 `Samsung_IIRFilter_Float_Init_LP_50_250`（按 250 Hz 设计），另有 `SamsungOfflineECG_Process500_1` [V+C note 70 §2.5 / note 90 §Q5]。
- `EcgLibrary.init()` 先调用 `initAnnotator(0x32, 0x64, 0xbb8, …)`（50、100、3000），再调用 `initCalcTrueFs()`，然后调用 `initOnlineSignalFilter()`；`Annotator_Init` @ 标注器 `0x31d58` 把前三个参数转发给一个版本字符串和 `SamsungFilter_Init`，并调用 `THRCalculator(…, 0xfa /* 250 */, …)` [V note 70 §2.5]。
- `calcTrueFs(width=5, n)` 是一个原生「真实 fs」**估算器** —— 它测量采样率，而不是设置采样率 [V note 70 §2.5]。

---

## 2. 带出处的常量表

下表中的偏移，除另有说明外，均为所引二进制中的文件偏移；每个值都至少在一个会话中做过字节级验证，其中承重的值在两个会话中都验证过（§0.1）。

| 常量 | 值 | 出处 |
|---|---|---|
| LSB（生产者 `GAIN_FACTOR`） | `2.661416696947674e-4`，位模式 `0x3f31711dc47711dc` | 框架 `ECGHandler` 静态字段 [V+C] |
| LSB（SHM 消费端缩放） | `2.6614e-4`，位模式 `0x3f317116989dc624` | `pl` L200 [V+C] |
| LSB（适配器） | `2.6614e-4` | `EcgAdapter.LSB_MV` L45 [V] |
| LSB 差值 | 生产者与消费端常量之间 **≈ 6.3 ppm** | note 90 §Q3：同一个物理 LSB，两侧字面量的十进制舍入不同 [C] |
| ADC 中心值 | `0x200000` | `pl` L202；HTS 旧版；`EcgAdapter.ADC_CENTER` [V+C] |
| 不可用哨兵值 | `−9999.0f`（位模式 `0xC61C3C00`；smali `const, -0x39e3c400`） | HTS `sb` L416；`hsdk/ServiceProtocol.java` L49（`MV_UNAVAILABLE`）[V+C] |
| SHM 每样本步长 | `0.002 s` → 500 Hz | `f80` L515 [V+C] |
| SHM 目标采样率字面量 | `0x1f4` = 500 | `EcgLibrary` v1 L512 / v2 L540 [V+C] |
| SHM 离线缓冲 | 15000 个 double（120000 B）= 500 Hz 下 30 s；`c90.k` 上限 `0x3a98` = 15000 | `EcgLibrary.offlineFilter`；`pl` [V] |
| 标注器采样率常量 | `f64 500.0` @ 文件 `0x28f58`；`f64 0.002` @ `0x24980`；`f32 0.002` @ `0x252c8` | `libsamsung_ecgannotator.so` [C] |
| 标注器滤波符号 | `Samsung_IIRFilter_Float_Init_LP_50_500`、`Samsung_IIRFilter_Float_Init_LP_50_250`、`SamsungOfflineECG_Process500_1` | 标注器导出（按导出拼写；note 90 §Q5 写的 LP 名称没有 `Float`）[V] |
| HAL 事件周期 | `minDelay = maxDelay = 10000 µs` | sensor-info 记录 @ 文件 `0xbe040` [V，单会话] |
| HAL 传感器 id | handle `0x11`；SemSensorServices id `0x1b`（27）；事件类型 `0x11025`；读取长度 `0x88` | HAL 全局初始化 `0xa9370` / 构造函数 `0xa8c28` [V+C] |
| HAL 时间戳计数器 | 24 位、µs、blob 字节 `[0..2]`、回绕 `0x1000000` | HAL `parse` `0xa8f50` [V，单会话] |
| v1 计数选择器 | 字节 `0x3f`：`0 ⇒ count 5`、`1 ⇒ 10`，其他 → `0` | `ECGHandler` v1 [V] |
| 导联归一化 | `0` = 有接触，`5` = 无接触 | HTS `sb` 解析路径 [V+C] |
| 适配器有效带 | `bandHi/bandLo = 0x200000 ± round(5.0 / LSB)` | `EcgAdapter` L54-55；**固件中无 `±5 mV` 字面量** [V 适配器 / C 否定证据] |
| 适配器基线高通 | 二阶巴特沃斯，500 Hz 下 0.5 Hz，佩戴时重新初始化 | `BaselineFilter` [V] |
| 适配器保活 | 合成事件，`lead = 5`，10 Hz | `EcgAdapter` L239-260 [V] |

---

## 3. 采样率问题 —— 500 Hz 是栈的常量，不是 HAL 的

**500 Hz 是 SHM 栈的常量**，出现在 AP 侧三个彼此独立的位置（各自都是独立事实，不是重复）：

1. `EcgLibrary.offlineSignalFilter` 把字面量 **`0x1f4`（500）** 传给 `nativeOfflineSignalFiltering`（smali v1 L512 / v2 L540）[V+C]。
2. `f80` 让每个样本前进 **`0.002 s`** ⇒ 1 / 0.002 = 500 Hz [V+C]。
3. 标注器带有一个 **`f64 500.0`** 常量，以及一个**为 500 Hz 设计**的 50 Hz 低通（`…_LP_50_500`），另有 `SamsungOfflineECG_Process500_1` 符号 [V+C]。

佐证：`offlineFilter` 恰好分配 **15000 个 double** = 500 Hz 下 30 s，而 `c90.k` 的上限正是 **15000** [V]。

**HAL 不设置采样率。** `sensors.default.so` 中不存在采样率常量；唯一形似采样率的值是 `minDelay = maxDelay = 10000 µs`（100 事件/秒），而每帧 ECG 样本数由 hub（`mux`）决定，HAL 并不设置它 [V]。ELF 虚地址 `0x856c` 处孤立的 `500` 整数无法归因，不计入 [C]。

**hub 的 `mux` 决定每个事件是 5 个还是 10 个样本。** 每秒 100 个事件时，送达采样率为 `100 × (样本数/事件)`：`mux == 0 ⇒ ecg_count 5 ⇒ 500 Hz`；`mux == 1 ⇒ ecg_count 10 ⇒ 1000 Hz` [由 [V] 事实推出 [I]]。适配器假设 500 Hz [V]。

**内部一致性注意点。** SHM 自己的消费端自相矛盾：`f80` 每 20 ms 运行一次输出 5 个样本（250 Hz 输出），却把每样本时间戳定为 `0.002 s`，并把记录标为 `500.0` [V note 70 §2.4/A10]。

**设备实测结果（2026-10-15，§5a）。** 机主手表上的每秒事件数、每个事件的 ECG 槽位数（[health-tracking-protocol.md](health-tracking-protocol.zh-CN.md) §9.2）以及实际运行的 HTS 分支（§9.3）现已实测 [V]：每个批次都携带 **10 个样本**，送达采样率约 **487–502 Hz** —— 与栈的 500 Hz 常量相差在 −2.7 % 以内，因此这次运行确认了约 500 Hz 的设计，而不是推翻它。若采样率不是 500 Hz，仍会重新缩放所有滤波器时间常数以及 15000 样本 / 30 s 的记录；实测的 ≤ 2.7 % 偏差把这一缩放限制在此范围（§5a）。

---

## 4. `EcgAdapter` 的等价性判定

适配器是一个 **HTS 客户端**，而不是 HAL 的发送方：它消费 HTS 的逐样本值，并**重建 SHM 消费端 `pl` 所读取的 v1 `int[]` 原始形式**（`getRawValueList()`），从不走 `getEcg()` 的 float 路径 [V note 70 §3；C note 90 §Q6]。

**一致项** [V+C note 90 §Q6]：

- `int[]` 原始契约：中心值 `0x200000`、LSB、槽位 `raw[4..13]`、`raw[14]`、`raw[15]`、`raw[25]`/`raw[26]`。
- 事件/键形状：`SemEcgSensorEvent`，`mSensorId = TYPE_ECG = 27`，Bundle 键 `"value"`，`getRawValueList()`。
- 计数编码 `raw[15] = (count << 8) | seq`，序列号带回绕。
- 导联 `0/5` 归一化（`5` 保持 `5`，其他一律 → `0`）。
- `raw[4+i] = 0x200000 + round(mV / 2.6614e-4)` ⇔ `pl`。
- 在 `pl` 边界上，适配器的输出与原生 v1 事件无法区分。

**仅报告、不修改的偏离项**（适配器自身的选择；只列出，**未修复** —— 由机主决定）：

- **(a) 计数字。** 适配器把 `count = 10` 写入 `raw[15]` 位 8-15。SHM 的 `pl` 接受任何非零值都当作 10（因此在那里没问题），但 **HTS 旧版**解码器（`sb.m`）映射为 `count == 1 ⇒ 10，否则 5`，于是它会解码成 **5**，进而误读 PPG 对 `raw[18]`/`raw[21]`。取值 `1` 可同时满足两个消费端。**需要做：** 把计数字设为 `1` 才能同时满足两者；尚未实现改动（由机主决定）。
- **(b) `±5 mV` 带是适配器的替代，不是固件常量。** 原生的 `raw[25]`/`raw[26]` 是生产者数据（传感器自身的阈值）；固件中不存在 `±5 mV` 字面量 [C 否定证据]。适配器用固定窗口 `0x200000 ± round(5.0 / LSB)` 替代它。
- **(c) raw 长度 `27` 与框架的 `32`。** 框架的 `parseRawData` 需要 32 个 int，但该路径被**绕过**（适配器直接喂 `pl`），而 `pl` 最多只访问下标 26 —— 没有问题 [C note 90 §Q6.3]。
- **(d) `adc_offset`（`raw[20]`）保持为 0。** `pl` 的旧版路径忽略它（固定用 `0x200000`），所以只有在改用**解析数据消费端**时才有影响 [C note 90 §Q6.4]。

**不属于契约偏离的适配器自身选择**（为完整起见记录）[V note 70 §3]：适配器只合成 `"value"` 这一个键（原生实现从不发送它 —— HTS 会重新推导解析字段）；它应用自己的基线高通（`BaselineFilter`），因为 HTS 消费的信号是直流耦合的（观测到 −142…+200 mV），而原生前端对信号做交流耦合；它还以 10 Hz 发出 `lead = 5` 保活事件，在真实数据到来前喂给流程看门狗。这些都不改变 `pl` 可见的原始契约。

**基线高通（适配器选择，2026-11-09）。** 在此之前，适配器使用单极点 EMA 高通（`alpha = 0.001`，时间常数约 2 s）。在 2026-11-09 的 A/B 中（SM-R920，适配器与原版 SHM 相隔数秒测量，共 5 + 6 段记录），两者都给出窦性心律，心率差异在逐拍波动范围内，但适配器的曲线出现了原版曲线所没有的基线台阶与漂移。适配器自己的 `stats:` 行解释了原因：HTS 基线处于 160–200 mV，并以 0.3–1 mV/s 持续上升，而单极点高通在斜坡上会残留 `漂移速率 × 时间常数` 的误差，因此输出携带 +0.5…+2.3 mV 的偏移，并随漂移速率或手指压力的变化而移动；佩戴后大约需要 8 s 才稳定，最初几秒远远超出 ±5 mV 带。现在滤波器改为 0.5 Hz 的二阶巴特沃斯高通（对斜坡没有稳态误差，阶跃约 2 s 内消失），并且其状态在佩戴后的第一个样本处重新取定，因为未佩戴时输入处于饱和端。对合成心搏，它大约损失 R 波高度的 2 %，并使 ST 段电平偏移约 10 µV。原生前端的截止频率仍然未知；0.5 Hz 是监测模式下的常用值，而非实测值。

**导联脱落去抖（适配器选择，2026-10-20）。** SHM 的导联状态机需要连续 50 个 `lead = 0` 事件才进入 `LEAD_ON_CHECKED`，但从那里起，**单个** `lead != 0` 事件就会取消测量（`LEAD_OFF`）[V smali `f8.c` / `k51.c`]。现场日志（issue #13，SM-L7050）显示，佩戴后 37–900 ms 处孤立的导联脱落事件会中止本来正常的测量，§5a 也在稳定后立刻看到过一个孤立的 `5`。`LeadDebouncer` 只有在连续 4 个 `lead = 5` 批次（约 80 ms）之后才转发 `0 → 5` 跳变；`5 → 0` 立即通过，因此佩戴检测保持不变。每次跳变和每个被忽略的毛刺都会记录（`lead: …`）。`BeatMonitor` 是一个只做日志的心搏检测器，作用于滤波后的信号：每个 stats 窗口记录逐拍心率与心搏极性（`beats: …`），以便与 SHM 显示的心率对比。两者都不改变原始样本值。

**判定：** 在 `pl` 边界上，适配器的输出是对原生 v1 事件的**忠实重建**，另有上述四处仅报告的偏离 [D]。唯一不属于代码问题的事项 —— 实际送达的采样率/时间线 —— 其中采样率现已实测（§5a）；适配器自己的时间线仍需一次由适配器驱动的运行（§5，问题 3）。

---

## 5. 待解问题（设备实测）

分析者清单中的每一项，都对应到 [health-tracking-protocol.md](health-tracking-protocol.zh-CN.md) §9。设备会话需机主授权；手表的无线 adb 一次只服务一个客户端。2026-10-15 的佩戴 / 离体运行测量了第 1、4、5 项（见 §5a，标记 [V]）；第 2、3、6 项仍未解决。

1. **SM-R920 上的事件节奏与每事件样本数。→ 已实测（§5a）。** HAL 声明 10 ms 周期，但不设置每帧样本数（由 hub 的 `mux` 决定 `ecg_count` 是 5 还是 10）。设备实测：**每个批次都携带 10 个样本**（所有批次、两个会话），约 48.7–50.1 事件/秒 ⇒ **约 487–502 Hz** —— 属于 10 槽位的情形，即 `mux = 1` 的形状，而不是 `mux = 0` 的 5 槽位情形。→ 协议 §9.2。
2. **SM-R920 上的消息版本。→ 仍未被观测。** `getSensorInfo` 从 sysfs 填充版本（只有 1 或 2），它决定 v1 还是 v2 生产者布局。设备运行没有读取 sysfs 版本；需注意，送达的 `m = 6` 解析数据形状**无论上游运行的是哪种生产者布局（v1/v2）**，都与解析后的 HTS 路径一致（§5a）。→ 协议 §9.3（生产者布局）。
3. **适配器时间线 vs 15000 样本 / 30 s 记录。→ 仍未解决。** 确认适配器重建的流在设备上产生正确的 `pl`→`f80` 时序。探针记录的是 HTS 流，而不是适配器重建的事件流，因此仍需一次由适配器驱动的运行。→ 协议 §9.2。
4. **现场中的导联脱落映射。→ 已实测（§5a）。** 原生 `0` = 开，`5` = 关。实测：佩戴时 **`0` 占主导**（稳定后，仅在第一批次出现一个单独的 `5`），离体时 **`5` 占主导**（第二批次开头有一个瞬态的 `0`）。`5 → 5，否则 0` 的归一化在 SM-R920 的跟踪器上能穿过 HTS 保持成立。→ 协议 §9.5。
5. **实际运行的是哪个 HTS 分支。→ 已实测（§5a）。** `parsed_data` 被声明为 true，且 override 强制其为 true。设备实测：运行的是**解析**路径 —— 送达样本中 **100 %** 为真实 mV，且有**零**个 `−9999.0f` 哨兵值（佩戴 24950/24950，离体 12058/12058）。→ 协议 §9.3。
6. **标注器内部在线滤波器的采样率。→ 仍未解决。** `OnlineSignalFilter_Init()` 不接受 fs；fs 是标注器内部的（它同时附带 500 Hz 与 250 Hz 低通）。仅当在线滤波器假设的采样率与送达的流不一致时才有影响。注意实测送达采样率约 487–502 Hz（§5a），因此在 ≤ 2.7 % 的误差内，匹配的是 500 Hz 低通变体。→ 协议 §9.2。

**本可解决并发原版 vs HTS 问题的对比 CSV 并不存在**：**§9.10 的 A/B 在 2026-10-15 被跳过**，适配器时间线的运行也尚未发生。针对原版应用、对整段记录做顺序 A/B 的对比确实在 2026-11-09 进行过（§5b）。2026-10-15 的**佩戴 / 离体 HTS 数据集**确实进入了分析缓存；其数字见 §5a。（完整的逐会话表格：`ecg-val/RESULTS.md`，位于本仓库之外。）

### 5a. 设备实测 —— 2026-10-15（SM-R920，佩戴 + 离体）[V]

**出处。** 2026-10-15 经机主授权的会话，通过手表的无线 adb 录制；原始文件在分析缓存的 `ecg-val/` 下：`onwrist1/` 会话（CSV + logcat + meta）与 `offbody1/` 会话（CSV + logcat；其 meta 已损坏，note 3）。每一行都是探针从 HTS 读到的送达流（跟踪器 `ECG`、传感器 27、`ECG_MV`）；§0–§4 的代码阅读结果是本次运行所对照的 [V] 基线。

| 测量项 | 佩戴（`onwrist1/`） | 离体（`offbody1/`） |
|---|---|---|
| 数据点 / 批次 | 24950 / 2495 | 12058 / 1206 |
| 每批样本数 | **10**，所有批次 | 10（最后一批不完整） |
| 送达采样率 | **≈487–502 Hz**（CSV 墙钟跨度 501.4 Hz；探针汇总 498.9 Hz） | ≈502 Hz（CSV 墙钟跨度；全会话汇总 499.6 Hz） |
| `m` 字段宽度 | 6 | 6 |
| mV 真实值 / 哨兵值 | 24950 / **0** | 12058 / **0** |
| mV 均值 / [最小值, 最大值] | +127.60 / [+123.82, +147.81] | −131.96 / [−745.26, +745.26] |
| 导联脱落 | `0` × 2494，`5` × 1（仅第一批次） | `5` × 1205，`0` × 1（第二批次开头） |
| maxThMv / minThMv | **+745.0 / −745.0**，恒定 | **+745.0 / −745.0**，恒定 |
| HTS 分支 | 解析（真实 mV） | 解析（真实 mV） |

1. **相对 500 Hz 假设的采样率偏差。** 跨两个会话和全部三种度量（CSV 墙钟跨度、探针汇总、meta），送达采样率介于 **约 486.75–502.2 Hz**，即与栈的 500 Hz 常量相差 **−2.7 %** 以内。实际意义：把 486–502 Hz 的流送进按 500 Hz 设计的滤波器，会让**每个滤波器时间常数都偏差 ≤ 2.7 %** —— 这是亚样本级的时间误差，不是结构性失配，因此 `0x1f4` / `0.002 s` 的设计成立。
2. **原生阈值实测：±745.0 mV。** 两个会话在每个批次头都给出恒定的 `maxThMv = +745.0` 与 `minThMv = −745.0`。这**进一步明确了 §4 的偏离 (b)：** 适配器用固定的 `±5 mV` 窗口替代（`bandHi/bandLo = 0x200000 ± round(5.0 / LSB)`），而本构建上原生生产者自己的有效性窗口是 **±745 mV** —— 适配器的 ±5 mV 带远窄于原生生产者的 ±745 mV 窗口（约 149 倍）。
3. **异常如实记录，不做推测。** (a) `offbody1` 的 `*-meta.txt` 已损坏（声明 `type=SPO2` / `points=3294`）；CSV 与 logcat 才是权威的 ECG 记录。(b) 该离体 CSV 被截断为录制 30 s 中的约 24.0 s（探针自己的汇总报告的是完整 30 s）。另一个工作流同时使用探针是这两个问题的疑似原因 —— 仅记为异常，不下结论。(c) `onwrist1` 的 meta 墙钟窗口（51258 ms）与探针日志（50011 ms）及 CSV 跨度（49757 ms）不一致；CSV 与日志一致，因此 meta 值才是离群值。
4. **§9.10 的 A/B 经机主决定被跳过** —— 未运行并发的原版 SHM ECG 测量（两个 logcat 中都没有 `EcgServiceModule` 行），因此本次会话没有原版 vs HTS 的增益/采样率/导联脱落对比数据。§5b 有后来对整段记录的对比。

### 5b. ECG 对照原版应用的验证 —— 2026-11-09（SM-R920 + Galaxy S24 Ultra）[V]

**装置。** 机主的 Galaxy Watch5 Pro（SM-R920，One UI 8 Watch）与三星 Galaxy S24 Ultra（SM-S928B，Android 16）配对，两套应用并排安装：原版三星健康监测（手表 1.5.2.009，手机 1.5.3.011）与由适配器供数的补丁副本（手表 1.5.1.022，手机 1.4.6.001）。同一人、同一手腕、坐姿，相隔几分钟交替进行 30 s 记录，各自导出为应用自己的 PDF 报告。这些记录是顺序进行的，不是并发的，因此不预期逐拍数值相等。

| 轮次 | 适配器（补丁副本） | 原版 |
|---|---|---|
| 1，单极点 EMA 高通 | 窦性心律 × 2：90、94 bpm | 窦性心律 × 3：91、92、94 bpm |
| 2，单极点 EMA 高通 | 窦性心律 × 3：87、89、89 bpm | 窦性心律 × 3：89、90、88 bpm |
| 3，`BaselineFilter` | 窦性心律 × 3：84、83、81 bpm | 窦性心律 × 3：84、83、82 bpm |

1. **分类与心率一致。** 全部 17 段记录都被分类为窦性心律，且每一轮内两个应用的平均心率相互重叠（相邻记录之间的最大差异：3 bpm）。
2. **波形。** 在两个应用里，R 波在 10 mm/mV 的报告上都直立，约 0.5–0.6 mV，这支持了增益常量（`LSB_MV`）与极性。
3. **基线。** 在第 1、2 轮中，适配器的曲线出现了原版曲线所没有的基线台阶与漂移；这引出了 §4 所述的 `BaselineFilter` 改动。第 3 轮中，适配器的基线已与原版一样平坦，剩下的 0.2–0.3 mV 纹波在两个应用中都出现（手指移动）。适配器记录的均值保持在 ±0.05 mV 以内，而此前为 +0.5…+2.3 mV。
4. **未覆盖项。** 第 1 轮的一段适配器记录出现逐渐增强的高频噪声，在此后八段记录中未再出现；原因未知。对比是视觉上的、基于 PDF 报告：没有样本级对比，没有心律失常案例（只取到窦性心律），只有一人一手表。这是与原版应用的对比，不是临床验证。

---

## 6. 范围与证据

**分析的二进制与代码树**（记录中带有哈希的，如实记录）：

| 文件 | 位置 | 哈希 / 标识 |
|---|---|---|
| `sensors.default.so`（传感器 HAL） | `fw/SM-R920/R920XXS2DZG3/out/vendorlib/hw/` | 801612 B；sha256 `924fd4fecbad5f46fbdf37522929107f776ded97fcf71a3d02b2408f856ffb49` [V] |
| HealthPlatform APK（HTS 1.7.00.05） | `fw/SM-R920/R920XXS2DZG3/out/HealthPlatform/` | 5871371 B；sha256 `93298b71f4335c34c4969f4b82fca337165797b656a7f6b29d43e2c4e40d2b5e` [V] |
| `libsamsung_ecgannotator.so` | SHM 手表 1.5.1.022，`lib/armeabi-v7a/` | sha256 `d01518cf…`（前缀按记录）[V] |
| `libsamsung_ecgannotator_v2_0.so` | SHM 手表 1.5.1.022，`lib/armeabi-v7a/` | sha256 `bcdb977e…`（前缀按记录）[V] |
| `libshm-ecg.so`、`libshm-ecg-2.0.so` | SHM 手表 1.5.1.022，`lib/armeabi-v7a/` | 已分析（JNI 契约、字面量 `0x1f4`、缓冲区大小、NEEDED 集合）；**哈希未记录** [V / N] |

已读取的解码树（仅作出处，未复制代码）：SHM 手表 1.5.1.022 smali（`pl`、`c90`、`f80`、`u70`、`tx0`、`sa2`、`EcgReadyActivity`、`SemEcgSensorEvent`、`EcgLibrary` v1/v2）；框架传感器服务 `ECGHandler`；HTS 的 `sb`/`tb`/`t3` + `EcgTracker` + `ValueKey$EcgSet`；SemSensorManager 框架库 [V note 70 §0；note 90 §5]。

**未分析**（如实声明，不掩饰）：

- **ECG 传感器 hub 配置** —— 每事件的 `mux`、真实送达采样率与每事件样本数都在 hub 固件里，而该固件未针对 ECG 做过分析。
- `system/lib` / `vendor/lib` 下除 HAL 与框架服务之外的任何 ECG/BP **生产者库**（SpO2 提取只保留了 SpO2 命名的库；验证交接见 §3）。
- **设备**：一次机主授权的会话在 2026-10-15 运行过（§5a）—— 送达采样率、解析 vs 旧版分支以及导联脱落语义现已**实测**；sysfs 消息版本（问题 2）与由适配器驱动的时间线运行（问题 3）仍未观测。针对系统 SHM 的并发 §9.10 A/B 被跳过；整段记录的对比在 2026-11-09 进行（§5b）。
- 对七个手表系列做 HAL / HealthPlatform 的**逐型号比较**（ECG HAL 只在 SM-R920 上分析过；SpO2 二进制在各系列间字节级相同，但这一点没有为 ECG HAL 重新确认）。
- **BP** 与 **SpO2** 两条线（各自另有文档）。
- 对任何输出的临床验证（§5b 只是与原版应用的对比）。
