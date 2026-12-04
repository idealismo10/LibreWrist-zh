# SpO2Adapter —— 在重新签名的手表版 SHM 上做睡眠（呼吸暂停）SpO2

> 中文翻译版 · 原文：[docs/spo2-adapter.md](spo2-adapter.md) · 随镜像同步更新，如有偏差以英文原文为准。

`shminterop.spo2.SpO2Adapter` 负责应答打过补丁的手表版 SHM 中对睡眠 SpO2 传感器（类型 0x31 = 49，
`SLEEP_WATCH_SPO2`）的每一次使用。重新签名的 SHM 无法通过
`SemSensorManager`（特权接口）使用那个传感器，因此补丁（`watch-spo2-sensor-adapter`，见
[patches.md](patches.zh-CN.md) 第 7e 行）在传感器包装类 `sa2` 中拦截这些调用，适配器则用
健康追踪服务投递的原始红光/红外 PPG 来应答（我们净室实现的客户端
`shminterop.hsdk`，[health-tracking-protocol.md](health-tracking-protocol.zh-CN.md) 4.4）。本文
记录 [spo2-calibration.md](spo2-calibration.zh-CN.md) 7.3 留下的各项决定。

## 1. 拦截了什么

| 包装类调用 | 适配器入口 | 行为 |
|---|---|---|
| `sa2.c` registerListener | `register(listener, 49)` | 记住该监听器，返回 true |
| `sa2.d` setAttribute | `setAttribute(listener, 49, attribute)` | 解析命令，总是返回 true |
| `sa2.e` / `WatchOverrides.unregisterListener` | `unregister(listener, 49)` | 忘记该监听器；如果它是记录监听器，停止 PPG 追踪器 |

`sa2.a`（isAvailable）仍由 `WatchOverrides.sensorAvailability` 强制为 true；`sa2.b`
（isFeatureSupported）的结果只会被记入日志。

命令从 `attribute.getAttribute(49)` 读取：一个 Bundle，含 `cmd`（厂商 `Cmd` 枚举的
`EnumSet`，按 `name()` 读取）、`startTimestamp` / `endTimestamp`（epoch 毫秒，GET_DATA）、
`versionType`（GET_VERSION）和 `mode`（SET_OPERATION_MODE，一个 `OperationMode` 枚举）。适配器
永不抛异常，对未知命令也返回 true。事件总是投递给那次 `setAttribute` 调用传入的
监听器，在守护线程上异步进行。厂商枚举通过反射按类名和常量名查找。

## 2. 决定（规范 7.3）

1. **注入契约**：即上面这些 sa2 钩子；事件是 `SemSleepWatchSpO2SensorEvent(49, Bundle)`。
2. **逐秒策略**：[spo2-calibration.md](spo2-calibration.zh-CN.md) 2.1 中带窗口的比值比（ratio-of-ratios），
   在每个墙上时钟秒上对末尾 8 s 重跑一次（见 3）。
3. **只用 V1。** `versionMap` 只含键 1（绝不含键 2），因此 SHM 会选择 V1 求值器，它只需要
   逐秒的值。`dcRatioList` / `accPowerList` 按分块长度发送全零的 `short[]`（V1 忽略它们，V2 对它们做
   null 检查）；它们的真实编码尚未定义（spo2-calibration 4.4），所以不臆造任何值。
4. **不做重采样。** 估算器按墙上时钟秒处理 HTS 投递过来的原样数据流；
   窗口长度和滤波器长度都按所用追踪器的标称速率折算成样本数
   （`PPG_CONTINUOUS` 为 25 Hz，`PPG_ON_DEMAND` 为 100 Hz；90 ms 的平滑平均是 2 个或 9 个
   样本）。R 是两个经过相同滤波的通道之比，所以真实速率的小偏差只会
   轻微拉伸窗口。相同滤波并不能让两个速率给出相同的 R，当红光和红外的频率成分不同时
   （在 25 Hz 下平滑平均会让更多成分通过）；两个追踪器在真实数据上给出相同 SpO2 这一点
   尚未验证。
5. **Bundle 填充**（SHM 各消费方 `ua`、`yb`/`zb`、`ac` 所强制执行的规则）：
   - VERSION：`data_type` = `DataType.VERSION`，`version_type` = 请求的 `VersionType`，
     `version` = `int[3]`（计算 1.11.1，信号检查 1.0.0），`versionMap` = `{1: version}`。
   - NORMAL：`secFullSize` = 整个应答的规模，`secSize` = 分块长度，`secRemainCount` =
     本块之后还剩的条目数，`secSpO2List`（int[]）、`secTimeList`（long[]，epoch 毫秒）、
     `dcRatioList` / `accPowerList` 全零。当累计条目数恰好等于 `secFullSize` 时消费方完成。
   - EMPTY：只有 `data_type`，用于空窗口或无效窗口（`end <= start`）。
   - GET_DATA 是一个密集的 1 Hz 网格，从 floor(start) 到 floor(end) 每秒一个条目，两端
     都含，没有记录的秒用 0（无效秒），最多 86400 个条目
     （以 start 为锚点），按每块至多 600 个条目顺序投递，第一块立即发出
     （SHM 等第一个事件 5 s）。VERSION 事件绝不会发给监测监听器。
   - V1 求值至少需要 3600 个逐秒值（1 小时），否则整夜会被忽略，至少
     10800 个才算充足结果。取值为 0（无效）或 70..100。

## 3. 估算器

`shminterop.spo2.Spo2Estimator`（纯 Java，流式），对每个样本 (timestamp, red, IR, ok)：

- DC = 每个通道最近 round(1.5 fs) 个样本的末尾均值；AC = (x - DC) 再经
  9 个样本的末尾均值平滑。
- 在每个样本时间戳的整秒边界上，对末尾 8 s 窗口：
  R = (std(AC_red) / mean(red)) / (std(AC_ir) / mean(ir))。
- 门限（任一不通过则该秒为 0）：窗口内所有样本的两个通道状态都正常；
  Pearson(AC_red, AC_ir) >= 0.7；红外灌注 100 std(AC_ir) / mean(ir) 在 [0.02, 20] 内；
  R 在 [0.08, 1.84] 内。
- SpO2 = (int) clamp(109.6912003 - 20.3647995 R - 2.1715099812 R^2, 70, 100)。
- 预热：8 s 窗口填满之前不输出任何值。超过 2 s 的空隙会重置
  滤波器。fs 固定为标称值 100（每秒样本数），输出按时间戳所在的墙上时钟
  秒分桶（参考脚本改为每 round(fs) 个样本输出一次；两者
  只在哪个窗口在哪结束上不同）。

它复现了验证脚本中参考实现的 `per_second`。在手腕实测会话
`s173708` 上，两者给出的中位数都是 98 %（原版一次性测量结果：97 %）。

### 通道方向（`SWAP_RED_IR = true`）

在所有者这台 SM-R920 上（ADI 传感器路径，见 spo2-calibration 7.1），健康追踪
服务标为 IR 的通道实际表现为红光，反之亦然。按标签来算，在一份原版测量为
97 % 的数据上 R 约为 1.75，这个值没有任何生理学解释；对调之后 R 约为 0.52，映射为 98 %。
证据：20 s probe 的手腕实测数据集（`GREEN,RED,IR`，约 100 Hz，每次 probe 后紧接着
原版一次性测量结果）。因此适配器把标为 IR 的通道当作红光、把标为红光的通道当作
IR，由具名常量 `SpO2Adapter.SWAP_RED_IR` 控制。R 的中位数每分钟记录一次
（tag `SpO2Adapter`，`stats:` 行，同时也会打印当前的 `swap` 值），这样方向错了
在 logcat 里就能看出来。

`SWAP_RED_IR` 只是默认值。每次记录都会自行检查：适配器采集前 120 秒中估算器给出
有限 R 值（也包括未通过门限而被记为 0 的秒）的那些秒的 R 比值。如果中位数高于 1.2，说明方向错了
（错误方向会给出约 1 / R_true，在 SM-R920 上是 1.75 对 0.52；1.2 相当于静息状态下持续
约 82 % 的 SpO2，这不可能是生理值），于是适配器把它翻转，启动一个新的
估算器，并记录 `orientation: median R <x> over 120 s, swapping red/IR (swap=<new>)`。
这个选择会写入 `<filesDir>/shminterop-spo2/orientation`（`swap=true` 或 `swap=false`），
并作为之后几夜的起始方向（文件缺失或不可读时用 `SWAP_RED_IR`）。
每次记录最多做一次该判定；中位数小于等于 1.2 时它记录
`orientation: median R <x>, keeping swap=<cur>`，不写任何东西。已经存下的秒不会被
重写。

## 4. 记录

SET_OPERATION_MODE 会启动一个 PPG 追踪器（只选 `RED` 和 `IR` 通道），绑定到发起调用的监听器
并喂给估算器；逐秒的值进入一个内存存储。

追踪器类型。适配器请求 `PPG_CONTINUOUS`，服务没有列出它时回退到 `PPG_ON_DEMAND`。
`PPG_CONTINUOUS` 由 sensor hub 以 25 Hz 采样，大约每 8 s 在一次回调里投递 200 个数据点，
每个点有自己的时间戳（相隔 40 ms），取值布局与 `PPG_ON_DEMAND` 相同（health-tracking-protocol 4.4），
因此 CPU 可以在回调之间挂起（见下文「电量」）。估算器按武装它的那个追踪器的
速率构建；日志行 `tracker armed PPG_CONTINUOUS 25 Hz` 会写明是哪个。
停止前最后几秒（最多一批，8 s）仍在 hub 里，不属于答案的一部分。如果一次 `PPG_CONTINUOUS`
记录的前 600 个样本（三批，24 s）既无红光也无红外计数（即该手表的连续追踪器缺少这些
通道），适配器会记下这一点，并在本次记录的余下部分改用 `PPG_ON_DEMAND` 重新武装；
下一次记录会再次尝试 `PPG_CONTINUOUS`。在追踪器报告自己已武装之前到达的批次，
也会按已武装的速率被喂入。

一个看门狗（5 s 一跳）在记录期间若 15 s 没有批次到达就重新武装追踪器
（`PPG_CONTINUOUS` 上为 30 s）。它的定时器在 CPU 挂起时不会运行，所以在 `PPG_CONTINUOUS` 上，
这一跳要等手表下次醒来才发生，静默的追踪器被发现得比 `PPG_ON_DEMAND` 上更晚。
当服务应答 `SDK_POLICY_ERROR` 时（手表上 Health Platform 开发者模式关闭；在修好之前
重新武装不可能成功），重新武装改为退避：连续出现第一个策略错误后 30 s，
之后每多一次翻倍（60 s、120 s、……），最多 15 min。一个 PPG 批次，或一次记录
开始或停止，会终止这一轮连续错误。`PERMISSION_ERROR` 不退避。存储会追加写入
`<filesDir>/shminterop-spo2/night.bin`（固定 9 字节记录：大端 long 写入以 epoch
毫秒表示的秒 + 一个值字节，无文件头），至少每 60 s 以及停止时刷盘，因此一次夜间中途的进程
重启不会丢掉这一夜。解除记录监听器的注册会停止追踪器，
但会保留数据供随后的 GET_DATA 使用。

新的 SET_OPERATION_MODE 会清空存储和文件，只有一点例外：如果最新存入的
秒距现在不足 6 小时（`RESUME_MS`），则改为接续这一夜。GET_DATA 只返回
所请求窗口内的秒，所以保留更早的秒永远不会污染答案；清空只是为了限定文件大小，
而新的一夜总会在上一夜最后记录的秒之后 6 小时以上才开始。因此一次短暂的
醒来（AWAKE、GET_DATA、unregister，然后重新 SLEEPING）会保留这一夜的前半部分。
期间 BP 测量会接管传感器（见下文*与血压共享 PPG 追踪器*）。

电量：记录期间红光和红外 LED 整夜都亮着。两种追踪器类型真正的差别在 CPU。
`PPG_ON_DEMAND` 每个样本一次 binder 调用（每秒 100 次），而 sensor hub 驱动在流式传输期间
一直持有它的内核唤醒锁（`ssp_wake_lock`），所以手表
从不挂起。`PPG_CONTINUOUS` 每 8 s 才唤醒它一次做一次调用。在一台佩戴着、息屏的
Galaxy Watch8（SM-L320，One UI 8 Watch）上测量，每次运行 120 s，各跑两次，使用一个测试
客户端（issue #27）：

| 追踪器 | CPU 唤醒 | 持有 `ssp_wake_lock` | 回调数 | 数据点 |
|---|---|---|---|---|
| `PPG_ON_DEMAND` | 120 s / 120 s | 120 s | 约 11980 | 约 11980 |
| `PPG_CONTINUOUS` | 7 s 和 10 s / 120 s | 5 s 和 7 s | 15 | 3000 |

在那台手表上用 `PPG_ON_DEMAND` 过一整夜耗电约 73 mA，在 3 小时 23 分的记录中持有
`ssp_wake_lock` 3 小时 21 分，把电池耗空了。两种追踪器在手腕上给出的红光和
红外电平相同。

一夜的结束（issue #13）。记录器的 `unregister` 并不总是可靠地到来：SHM 会为它处理的每一个睡眠
状态重建 `ApneaMonitoringService`（连带它的 `cc` 传感器控制器和 `bc` 监听器），所以
在 AWAKE 时新实例注销的是它自己的监听器，而那个监听器从未注册过，
真正拥有这次记录的监听器仍保持注册（用测试驱动观察到：SLEEPING
注册了 `bc@f7859b7`，AWAKE 注销了 `bc@ac5f061`）。于是 LED 又亮了几个小时。
因此任何 GET_DATA 都会停止记录，无论它是哪个监听器发的：SHM 只在
评估一个已结束的睡眠片段时才发它，而之后的 SLEEPING 会重新注册并接续同一夜
（见上文）。数据会保留下来供这次应答以及之后的应答使用。

安全边界。看门狗那一跳在以下情况也会停止记录（通过正常的 `stopRecording`）：

- 这一夜超过 12 小时（`MAX_NIGHT_MS`），从最旧的已存秒算起，这样一次
  进程重启不会重置时钟（存储在为空时则从记录开始算起）；或
- 已连续 10 分钟没有监听器拥有这次记录（`ORPHAN_MS`）：它被自动接续却无人
  接手，或者接手者在 GET_VERSION 时放弃了该角色。

### 唤醒锁

记录期间适配器持有一个 `PARTIAL_WAKE_LOCK`（tag `shminterop:spo2`，不计入引用
计数），在 `startRecording` 中创建，停止时释放。它只在追踪器连接时持有 10 s
（启动和看门狗重新武装时）。PPG 投递不需要持有：在 `PPG_CONTINUOUS` 上
sensor hub 会在每批时唤醒 CPU，估算器就在那次回调里运行；在
`PPG_ON_DEMAND` 上，sensor hub 驱动在 PPG 流式传输期间自己持有内核唤醒锁（`ssp_wake_lock`），
CPU 从不挂起。
0.10.4 到 0.10.8 整夜持有该锁，而 0.10.9 和 0.10.10 又改成从每个 PPG 样本起持 1 s
（每秒约 100 次 `acquire` 调用）；两者都耗电（issue #13）。在一台
Galaxy Watch5 Pro 上测量，息屏、记录期间：逐样本持有时约 124 mAh/h，不持有时 38 mAh/h，
覆盖率相同（1508 s 中的 1500 s）；不记录时约 12 mAh/h。0.10.4 之前
失败的那些夜晚是因为记录根本没有启动（没有 SET_OPERATION_MODE），而不是因为
缺少唤醒锁。SHM 的孪生进程本来就持有
`WAKE_LOCK`。获取锁失败只会记录，绝不抛出。

### 进程重启后的自动接续

启动时适配器写入标记文件 `<filesDir>/shminterop-spo2/recording`；记录停止时
它会被删除。在新进程中，首次进入时（`register` 或 `setAttribute`），如果
标记文件存在且最新存入的秒距现在不足 30 分钟（`AUTO_RESUME_MS`），适配器就会
在没有监听器的情况下重新记录，并记录 `start: auto-resuming after a process restart`。
过期的标记会被删除；对于已存夜晚中最旧的秒超过 12 小时（`MAX_NIGHT_MS`）的情况，
其标记也会被删除；没有标记就什么也不接续。下一个调用 `register` 的监听器
会接任记录者角色（它的 `unregister` 随后会停止记录）。发送 GET_VERSION 的监听器
会再次放弃接任的角色，这样 SHM 在打开应用时跑的版本探测（register、GET_VERSION、unregister）
就不会停掉一个正在接续的夜晚。SET_OPERATION_MODE 照常把记录绑定到它的发送者，
GET_DATA 会被正常应答并停止记录（见上文「一夜的结束」），在没有监听器拥有它时
也是如此。

### 回退启动

SHM 的睡眠启动（`cc.start()`）先注册一个监听器，然后发送 SET_OPERATION_MODE，但当它存下的
呼吸暂停版本不是 V1/V2 时会跳过后者（“Skipping operation mode: final apnea
version not ready”）。所以每次 `register` 之后 5 s（`FALLBACK_START_MS`）会跑一次一次性检查：如果
该监听器仍处于注册状态、没有任何记录在进行、且该监听器自注册以来既没发过
SET_OPERATION_MODE，也没发过 GET_VERSION 或 GET_DATA，适配器就以它为对象开始记录，
并记录 `start: no SET_OPERATION_MODE <n> s after register; recording anyway`。
版本探测（约 2 s 内发 GET_VERSION，随后 unregister）绝不会触发它。

### 与血压共享 PPG 追踪器

`BpAdapter` 从同一个 appId 使用 `PPG_ON_DEMAND`，只选 `GREEN`。当
记录使用相同的追踪器类型时（0.11.3 之前，以及现在仍然在 `PPG_ON_DEMAND` 回退路径上），
两者无法并行运行，因为健康追踪服务对每个 appId
和追踪器类型只保留一个追踪器（[协议](health-tracking-protocol.zh-CN.md)，码 1 和 3）：

- BP 的 `createTracker` 会在传感器已经用 RED/IR 流式传输时替换记录的追踪器，
  于是 BP 拿到的批次里绿光通道全为零（`BpAdapter: stats: ... min=0 max=0
  ... adc abnormal=100/100`）；
- 记录的看门狗随后看不到批次，重新武装，它的 `unsetEventListener` 会摘掉
  BP 的监听器。此后 BP 什么也拿不到，SHM 的 drain 每 10 ms 记一条 `isReadBufferInvalid`，
  校准界面卡死（在一台 Galaxy Watch7、One UI 8 Watch 上于约 40 % 处见到，
  issue #44）。

用 `PPG_CONTINUOUS` 时追踪器类型不同，但两者仍驱动同一个光学传感器。所以
`BpAdapter.start` 在武装自己的追踪器之前调用 `SpO2Adapter.yieldPpg("blood pressure")`，
`BpAdapter.stop` 调用 `reclaimPpg`。让出期间，记录会停掉它的追踪器，看门狗
不再重新武装，此间开始的记录只在让出被释放时才武装它。这一夜
保留已存的秒；BP 那段时间没有样本，与任何其他空隙一样。如果 BP 始终
不释放，看门狗在 `YIELD_MAX_MS`（5 min）后收回，并同时停止 BP
追踪器（为此 BP 给 `SpO2Adapter.yieldPpg` 传了一个释放钩子）。否则 BP 追踪器会
一直占着那个共享的服务键，而被收回的追踪器会一直等它（见下）。日志会记录
`PPG tracker yielded to …` 和 `PPG tracker reclaimed from … (released by … | not released after
5 min (safety bound))`。

服务对每个 appId 和追踪器类型只保留一个监听器，所以旧的追踪器和同类型的下一个
共享一个键。每个 `PpgTracker` 从它的码 1 之前到它自己的码 3 之后，都在一个进程级的闸门
（`TrackerKeyGate`）里持有该键，下一个追踪器会在自己的码 1 之前等它
（日志写 `… is still held by a stopped tracker; waiting for its
cleanup`）。`PpgTracker.stop` 最多等 2 s，让已在途的武装完成。在那之后仍阻塞在
服务调用里的武装会在调用返回时自己做清理：对服务已接受的注册补发码 3，
然后交还键并解绑。这样旧追踪器迟到的码 2 永远不会替换下一个追踪器的监听器，
它迟到的码 3 也永远不会把后者摘掉。

### GET_DATA 覆盖率日志

答案是窗口的密集 1 Hz 网格，每个没有有效值的秒为 0；空洞从不填充，
因为 SHM 自己就把 0 当作无效秒，它的 70 % 阈值才是保护结果免受不可靠夜晚影响的
那道关口。日志行报告非零秒的占比，例如 `GET_DATA a..b -> 3 event(s), coverage 64.2% (SHM needs 70%)`，
这样被拒的夜晚就能与根本没跑起来的记录区分开。

### 诊断（夜间日志）

Logcat 几分钟就轮转一次，所以等到早上导出日志时，整夜的那些行已经
没了。因此适配器保留一个小日志 `shminterop-spo2/events.log`，放在应用的外部
文件目录（`Android/data/<package>/files`，没有共享存储时则放在内部文件目录）（`NightLog`）：
每个事件一行，`<epoch ms> <text>`，只追加，保留最新的 300 行
（文件超过 400 行时重写一次）。在应用上下文存在之前记录的内容会被
缓冲，并在挂接时写入；每次 I/O 错误都被吞掉。

记录内容：进程内的首次进入，register / unregister（监听器身份、是否为记录者），
每条命令（SET_OPERATION_MODE 及其模式、GET_DATA 窗口、GET_VERSION、FLUSH），记录
开始（新的一夜、以 N s 接续、重启后自动接续、回退启动）与停止，追踪器
已武装 / 不支持 / 连接失败 / 已结束 / 出错，看门狗重新武装，因 GET_DATA 和
因安全边界而停止（夜长超过 12 h、10 min 没有监听器拥有记录；都以
`recording stop: ...` 形式），跳过的过旧夜晚自动接续，未获取到唤醒锁，
持久化与投递失败，方向判定，以及记录期间每 15 分钟一条汇总
（该时段的有效/总秒数、已存总量，以及能读到时的电量，例如
`period: valid 900/900 s, stored 1792 s, battery 54%`；电量通过 `BatteryManager`
读取，它不会唤醒任何东西，也不注册接收器）。每分钟的统计只留在 logcat 里。

有两条记录能解释一个提前结束的夜晚。在 `process start` 之后，日志会记下
应用的上一进程是如何结束的（`ActivityManager.getHistoricalProcessExitReasons`）：`previous
exit: <reason> (<description>) at <time>, importance <n>, pss <kB>, rss <kB>`（原因如
`LOW_MEMORY`、`CRASH`、`SIGNALED`、`FREEZER`；未知码会打印其数字），或 `previous exit:
none recorded`。关机的手表（例如电池耗尽）可能没有留下退出记录，
所以要把记录的时间与空隙前的最后一条日志对照。一轮连续错误中的第一次 `SDK_POLICY_ERROR`
只记一次，形式为 `tracker onError
SDK_POLICY_ERROR: the Health Tracking service refused this app (Health Platform developer mode
off?); retrying with backoff`，之后同一轮里不再记（logcat 仍会拿到每一次）；
看门狗的行随后会加上 `(policy errors: K, next check in M s)`。

在 GET_DATA 时，答案交给投递之后，适配器会记录（tag `SpO2Adapter`）一行
`night: window <start>..<end> (<n> s), coverage X%, recording=..., recorder=..., stored N s (V valid)
<first>..<last>, wake lock held=...`，然后为窗口起点之前两小时以来的每条日志条目
各记一行 `night-event: HH:mm:ss <text>`（手表本地时间）。因此早上 GET_DATA 之后
立刻导出日志，就足以判断是记录根本没启动、追踪器失败，
还是存储丢了。

外部文件目录对 adb shell 用户可读，所以补丁器的手表日志采集在连接时
以及之后每 10 分钟，也会读取日志文件本身（`files/*spo2/events.log`：构建会把文件夹名里的 `shminterop`
占位符改写成实际包前缀），并把每条新条目以
`spo2-journal <package> <yyyy-MM-dd HH:mm:ss.SSS> <text>` 的形式加入（手机本地时间）。因此任何日志导出
都包含最近几夜，无需唤醒或改动手表应用。当第一次读取在任何受监控应用里都没找到
日志时，采集会加一行 `spo2-journal: no night journal found;
<package>: <cat error> (exit N); ...`，这能把比 0.10.7 更旧的手表构建（没有该
文件）与 shell 无法读取的存储（权限不足）区分开。手机端采集不读任何日志。

## 5. 模拟模式（不睡觉也能做端到端测试）

把系统属性 `debug.shminterop.spo2_sim` 设为 `<hours>[:<eventsPerHour>]`，例如
`adb shell setprop debug.shminterop.spo2_sim 5:20`。每次 GET_DATA 都会读取该属性
（通过 `getprop`）；它被设置时，答案忽略已记录的数据和请求的起点，
而是一段确定性的合成夜晚（`SyntheticNight`，固定种子），长度为 hours x 3600 秒，结束于
`endTimestamp`：基线 96-97 % 加小幅噪声，每小时 `eventsPerHour`（默认 10）次
血氧下降事件，每次在 15-25 s 内下降 4-8 个点、再在 10-15 s 内恢复，钳制在
70..100。每次使用都记为 `SIMULATION`。记录照常继续运行。清除它用
`adb shell setprop debug.shminterop.spo2_sim ""`。

## 6. 仅供测试的睡眠/唤醒驱动

三星的 Health Services 构建没有合成睡眠，而 SHM 的呼吸暂停服务受一个签名权限保护，
所以 adb 无法启动它；SHM 进程自己可以（同一 uid）。
`ApneaTestDriver` 在适配器第一次入口调用时启动，或在第一次传感器可用性
检查（`WatchOverrides.sensorAvailability`，SHM 在启动时会跑）时启动。如果那一刻系统属性
`debug.shminterop.apnea_drive` 为空，则什么都不发生（连线程都不建）。否则
一个守护线程每 3 s 轮询它一次，并在该值每次变化时（第一次读到的值也算）：

- `sleep` 发送睡眠状态 SLEEPING（0），`wake` 发送 AWAKE（1），其他值都忽略（会记日志）。
- 发送方式就是应用自己的转发器所做的（smali `c72`）：一个针对类
  `com.samsung.android.shealthmonitor.apnea.control.ApneaMonitoringService`（按名字通过
  应用类加载器加载）的 `Intent`，action 为 `com.samsung.android.shealthmonitor.apnea.whs.activity`，
  int extra `sleep_state`，long extra `sleep_time`，通过 `WatchOverrides.startService`
  启动，与应用自己的启动方式相同（模式 `watch-apnea-quiet-service`：普通启动，只有在系统拒绝时
  才用前台启动）。
- `sleep_time` 就是当前时间，但第 5 节的模拟开启时的 SLEEPING 例外：那时它是当前时间
  减去模拟夜晚的长度，这样睡眠窗口与合成数据对齐。呼吸暂停库
  会忽略短于 1 h 的睡眠。

在 SHM 进程启动之前设置该属性，例如
`adb shell setprop debug.shminterop.apnea_drive sleep`，之后 `... wake`。同一个值设两次
不起作用；中间要换一个值才能重复一次状态转换。仅供测试：不设该属性就完全惰性。

会妨碍一次运行的情况：

- 没有 Doze 允许列表的授权时，普通启动会被拒绝，Android 也会拒绝来自后台应用的
  前台启动（驱动日志里的 `ForegroundServiceStartNotAllowedException`），所以属性变化时
  要让手表上的 SHM 保持打开。
- SHM 的监听器重连时，Health Services 会重新投递它最后一个真实睡眠状态；一个陈旧的
  AWAKE 可能紧跟在驱动的 SLEEPING 之后到达。
- 一夜被评估之后库会关闭当天：它请求一个 7.5 h 的定时器
  （`millisecTimeToRequest = 27000000, ignoreNextSleepDetection = true`），并在它到期前
  对每次入睡都记录 `Apnea1Manager not yet`。同一天再跑一次需要
  等完这段时间。

## 7. 测试

`watch-mod/test/run-tests.sh` 覆盖估算器（已知 R、每个门限、
分桶、空隙）、合成夜晚、应答分块与存储、用替身测的适配器流程
（包括 6 h 接续、自动接续、回退启动、方向检查、唤醒锁、覆盖率以及向 BP 让出 PPG）、驱动
逻辑和红光/红外解析。宿主工具 `shminterop.spo2.Spo2CsvCheck <probe.csv>` 用适配器的方向设置
对一个 probe CSV 跑估算器，以便与
`analyze.py --swap` 对比。
