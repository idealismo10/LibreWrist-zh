# IHRN 适配器（在重新签名的手表应用上实现不规则心律）

> 中文翻译版 · 原文：[docs/ihrn-adapter.md](ihrn-adapter.md) · 随镜像同步更新，如有偏差以英文原文为准。

`IhrnAdapter`（`watch-mod/src/shminterop/ihrn/`）负责应答修改过的三星健康监测（Samsung Health Monitor，简称 SHM）
手表应用 1.5.1.022 的不规则心律（IHRN）传感器。原版应用按 `SemSensorManager` 类型 0x25（37，`TYPE_WEAR_PPG_IHRN`）
来读取它，而这个类型是特权类型：重新签名的用户应用调用 `registerListener` 只会得到「NO SSENSOR permission 37」，
随后 SHM 的看门狗会取消每一次采样。适配器改为用公开的健康追踪服务（Health Tracking Service，HTS）来喂 SHM 那条
未做改动的 IHRN 处理链路。相关补丁：`watch-ihrn-sensor-adapter` 和 `watch-ihrn-quiet-services`，见
[patches.zh-CN.md](patches.zh-CN.md)。HTS 客户端见
[health-tracking-protocol.zh-CN.md](health-tracking-protocol.zh-CN.md) 和
[health-sdk.zh-CN.md](health-sdk.zh-CN.md)。

适配器从不编造数据。无法信任的采样会以「已受损」标记投递出去，于是 SHM 自己的分析会要求换一个新的窗口；SHM 的阈值和结果
都没有被改动（要触发提醒仍然需要 24 小时内出现 5 个不规则窗口，这是原版规则）。

## 约定中 SHM 这一侧（从反编译出的 1.5.1.022 smali 中读出）

| 步骤 | SHM 代码 | 适配器做什么 |
|---|---|---|
| 启动 | `rm0.b()`：`sa2.c(listener, 0x25)`，一次性 5 秒看门狗（`n8`，任何类型的第一个事件都会把它取消），然后用 `BatchMode.ONE` 调 `sa2.d` | `register` 启动一个会话和两个 HTS 追踪器；模式为单采样 |
| 单采样 | `qm0.onEventChanged`：不在批处理模式时要求 `count == 1`；`hn0` 取第一个稳定采样（`wrist && !motion`）并调用 `rm0.a()` | 每个配对好的采样发一个事件，`count` 为 1，`data_sequence` 为 -1（这条路径上不读它） |
| 切换到批处理 | `rm0.a()`：`sa2.d(listener, 0x25, attribute with BatchMode.MAX)` | 带 `batch_mode = MAX` 的 `setAttribute` 会切到批处理模式 |
| 批数据 | 只接受 `count == 250`；其他计数会被统计，累计到 4500 时 SHM 中止。`kn0` 要求连续事件的 `data_sequence` 逐个 +1（首个事件为 -1 表示「未提供」）；1500 个采样（6 个事件）构成一份原生分析的输入 | 每个事件正好 250 个采样，`data_sequence` 按会话依次为 0、1、2…… |
| 停止 | `rm0.c()`：`sa2.e` = `SemSensorManager.unregisterListener`，被 `watch-sensor-unregister-compat` 改写为 `WatchOverrides.unregisterListener` | 把类型 0x25 路由到 `IhrnAdapter.unregister`：停止会话和两个追踪器，丢弃待处理的采样 |

`SemPpgIhrnSensorEvent(int type, Bundle)` 以 Bundle 作为后端。键与类型（取自反编译出的类中的 getter）以及适配器写入的内容：

| 键 | 类型 | 值 |
|---|---|---|
| `event_type` | 可序列化枚举 `SemPpgIhrnSensorParam$EventType` | `NORMAL`（其他任何值在 `qm0` 中都算「invalid type」） |
| `count` | int | 1 或 250 |
| `timestamp` | long | 第一个采样的 epoch 毫秒 |
| `systick`, `systick_array` | long, long[] | 第一个采样的 epoch 毫秒、每个采样的 epoch 毫秒 |
| `led_green` | long[] | 转换后的绿色值（见下文） |
| `acc_x`, `acc_y`, `acc_z` | int[] | 原始加速度计计数；SHM 会乘以 0.0023950561（= 9.81 / 4096） |
| `agc` | boolean[] | 受损采样标记（见下文） |
| `ecg_mode` | boolean[] | false |
| `wrist`, `motion` | boolean[] | 见下文 |
| `mode` | int[] | 全零 |
| `data_sequence` | int | 单事件为 -1；批事件为按会话的计数器 |
| `accuracy` | 可序列化枚举 `SemPpgIhrnSensorParam$Accuracy` | `NORMAL` |

这两个枚举通过反射（`Class.forName`）解析，与 `SpO2Adapter` 中一样。事件构造函数由现有的
`hidden_api_blacklist_exemptions` 授权覆盖；出现 `LinkageError` 时只记录一次。

这里相关的原生分析关卡：采样周期为 40 ms（25 Hz）；一个窗口内只要有任一样本的 `agc` 为 true，它就会返回「resample」；
`led_green` 落在 [25000, 4106923] 之外时会被当作饱和屏蔽掉；当 `wrist && !motion` 时窗口才算稳定，而第一个采样不稳定
就意味着重采样／重试。

## HTS 这一侧

追踪器 `PPG_GREEN` 和 `ACCELEROMETER` 在同一条连接上一起注册（`GreenAccelTracker`，每个 appId 和追踪器类型各自有条目，
与 BP 和 SpO2 适配器的 `PPG_ON_DEMAND` 不同；停掉其中一个绝不会把另一个也取消）。两者读取同一条传感器中枢数据流（Sem
类型 26，周期 40 ms），因此同一个中枢事件里的绿色采样和加速度计采样带有完全相同的 epoch 毫秒时间戳。`PPG_GREEN` 的值：
绿色 int、状态 int（0 = 正常，-999 = 错误，500 = 不支持该精度）。`ACCELEROMETER` 的值：x、y、z 原始 int。中枢一次最多
攒 300 个采样，所以会话运行期间适配器每秒发一次 `flush`（binder 码 4，两种类型都允许）；这比 SHM 的 5 秒看门狗更快。

预热：在 SM-R920 上，一个会话的第一个 `PPG_GREEN` 采样（注册后约 1 秒）带有非正常状态和中间量程值 2^21（2097152）。
2026-10-15 在手腕上实测到：`single: green=2097152 wrist=false`，随后 SHM 记录「not stable」并跳过该窗口，每次运行都是
如此。SHM 只根据第一个单事件判断稳定性，而厂商中枢并不把那个预热采样当作一次测量上报。因此在单采样模式下，适配器在收到
第一个「在腕上」的采样之前不会投递「不在腕上」的采样，最多持续到注册后的 `WARMUP_MAX_MS`（3 秒）；超过这个时间后，采样
就按原样发出，所以真的没戴在手腕上的手表仍然会报 `wrist = false`。批处理模式不受影响。

## 换算

| 字段 | 规则 |
|---|---|
| `led_green` | `GREEN_SIGN * green + GREEN_OFFSET`，其中符号为 +1、偏移为 0（即恒等变换）。在 SM-R920 上（戴在手腕）做的设备探测：2,065,899 到 2,408,311，为正值，落在原生范围内 |
| `acc_*` | 原样透传的计数（实测每 g 为 4096 个计数：幅值中位数 4095） |
| `wrist` | 绿色状态 == 0 |
| `motion` | 最近 25 个采样的加速度计幅值标准差超过 `MOTION_STD_COUNTS`（300 个计数）。手腕静止时实测 50 到 200 个计数，正常手臂活动为 250 到 1500。至少需要 5 个采样。标记为运动只会让该窗口的分析被跳过 |
| `agc` | 受损采样标记，见下文 |

## 「受损窗口」这一手段

`agc = true` 是作用于窗口的唯一手段：SHM 的原生分析遇到它会返回「resample」。它在以下情况下会设置到某个采样上：

1. 与上一个采样的时间戳间隔超过 3 个周期（120 ms；在 SM-R920 上中枢的时间戳抖动在 16 到 74 ms 之间）：说明有采样丢失。
   迟到不算间隔过大：在停顿之后（熄屏或 Doze）中枢会一次性送来一个最多 300 个采样的突发，这些采样按顺序、带原始时间戳转发
   出去；
2. 2 秒内没有收到同一时间戳的加速度计采样（配对失败；此时绿色采样会带上最后见到的加速度计值发出）；
3. 绿色值相对上一个有效采样变化超过 25 %（`LEVEL_STEP_RATIO`），这看起来更像是增益变了，而不是信号本身；
4. 绿色状态不为 0，这同时也会把 `wrist` 置为 `false`。

时间戳重复或更旧的绿色采样会被丢弃，不会复用。

## 会话与线程

每次 `register` 都会创建一个会话，并带有自己单独的投递线程；HTS 回调（binder 线程）只把数据排进这个线程。不再是当前会话的
会话（被新的 `register` 取代，或已停止）不会投递任何东西，因此旧会话的迟到回调绝不会落到下一个会话里。从批处理模式切回
单采样模式会丢弃尚未填满的半批数据。每 250 个采样一个窗口会打印一行调试信息，记录绿色值的最小/中位/最大值、加速度计幅值
中位数、有效速率、各间隔以及受损采样数量（tag 为 `ShmInterop`）。

## 尚未解决的设备问题

第一次设备探测（SM-R920，60 秒，戴在手腕）已经回答了：绿色值的范围和符号、加速度计标度、速率（25 Hz，中位数 40 ms）、
注册后约 1.1 秒的首个投递、绿色与加速度计时间戳一致、戴在手腕时状态始终为 0、熄屏时出现一次 12 秒的停顿。仍然未解决：

- 类型 26 的绿色数据流与原生分析的 IHRN 输入（脉搏的幅度和直流电平）是否具有相同的光学前端调校，从而使窗口不会因信号质量
  被拒。第一次「戴在手腕」的运行应当把逐窗口日志与 SHM 的「stable」判定做对比。
- 整个窗口都熄屏时（迟到的突发）以及跨 Doze 时的行为。
- 两次测量重叠时，PPG_GREEN/ACCELEROMETER 注册与 `PPG_ON_DEMAND`（BP 和 SpO2 适配器）在同一光学前端上能否共存。
- 在其他机型上，服务是否会拒绝对这些类型执行 `flush`。
- 设备上真正触发一次提醒。没有不规则心律就无法强行触发；其启动路径由下文「提醒界面」中所述的授权覆盖。

## 提醒界面

SHM 的 IHRN 提醒（`ym0`）走批处理路径时，从后台服务用普通的 `Context.startActivity`（不走通知、不用全屏 intent）启动
`IhrnAlertActivity`。厂商构建通过 `START_ACTIVITIES_FROM_BACKGROUND` 获得后台启动活动的豁免，而该权限是特权权限，
不会授予重新签名的应用。模式 `watch-ihrn-alert-overlay` 声明了 `SYSTEM_ALERT_WINDOW`，`shm-watch` 产物以 app-op 的
方式授予它（`appops set <pkg> SYSTEM_ALERT_WINDOW allow`）。这与桥接在手表上为其闹钟界面和来电界面所用的后台启动活动
豁免是同一个。

## 离体检测器

SHM 的 `BodyOffDetectServiceActivity` 只在其离体传感器报告「已佩戴」（`values[0] == 1`）时才创建 IHRN 计划，并在
「已取下」时取消。原版应用请求的是三星的 `0x1101b`（「Samsung LowPower Offbody Detector」），框架只允许持有
`com.samsung.permission.SSENSOR` 的应用启用它；重新签名的应用从未收到事件，因此 IHRN 从未测量过（`latest_working_time`
一直是 0，[#26](https://github.com/LibreStatic/LibreWrist/issues/26)）。模式 `watch-offbody-sensor` 把这次查找改走
`WatchOverrides.offBodySensor`，当手表上有公开的低延迟离体检测器（类型 34，取值相同，无需权限）时它返回该检测器。日志行
`off-body: ...`（tag 为 `ShmInterop`）会说明用的是哪个传感器。

## 静默服务

SHM 从三处（`tm0`、`p00`、`IhrnAlarmReceiver`）用 `startForegroundService` 启动 `IhrnServiceActivity` 和
`BodyOffDetectServiceActivity`（两者都是 `Service`），它们各自在 `onCreate` 里向渠道
`shealthmonitor.ihrn.notification.channel` 发送通知。模式 `watch-ihrn-quiet-services` 改用
`WatchOverrides.startService` 启动它们（即普通的 `startService`；遇到 `IllegalStateException` 时回退到
`startForegroundService`，并按类记住这一点），同时让 `onCreate` 只在回退情况下调用 `startForeground`。在 `shm-watch`
新增的 `deviceIdleWhitelist` 授权下，普通启动是被允许的，因此不会显示通知；而在回退情况下，渠道重要性是低（2）而不是
高（4）。已存在的渠道会保留它已保存的重要性，除非新值更低。
