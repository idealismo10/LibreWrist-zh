# 健康追踪服务（Health Tracking Service）Binder 协议（ECG 子集）

> 中文翻译版 · 原文：[docs/health-tracking-protocol.md](health-tracking-protocol.md) · 随镜像同步更新，如有偏差以英文原文为准。

为手表上的健康追踪服务（包名 `com.samsung.android.service.health`，即「Health Platform」）的手表侧最小化客户端编写的净室接口规范。它只涵盖
`watch-mod/src/shminterop/ecg/EcgAdapter.java` 目前所需的内容：绑定、能力查询、创建 ECG
追踪器、注册监听器、接收 ECG 批次、接收错误、注销、解绑。

本文只描述接口层面的事实（组件名、权限名、描述符字符串、事务码、线路布局与可观察行为）。其中不含任何厂商代码。

来源：对所有者手表上安装的服务 APK（versionCode 170005001、versionName 1.7.00.05、
targetSdk 36）做静态分析，并与一个内嵌厂商客户端库（库版本文本 1.4.01.00）的参考客户端交叉核对，
也与所有者手表的 `dumpsys` 抓取结果交叉核对。本文没有任何内容在真机上验证过；见「待解问题」。

---

## 1. 当前适配器用到了什么

| `EcgAdapter` 使用的功能 | 线路层等价物（本文） |
|---|---|
| 连接 / `onConnectionSuccess` / `onConnectionFailed` / `onConnectionEnded` | `bindService` + `ServiceConnection` 回调（第 2、5 节） |
| 能力检查「支持 ECG_ON_DEMAND」 | 服务接口上的事务 5，查找字符串 `ECG`（第 3.3 节） |
| 创建 ECG_ON_DEMAND 追踪器 | 事务 1，追踪器类型字符串为 `ECG`（第 3.3 节） |
| `setEventListener` | 事务 2，传入我们自己的监听器 binder（第 3.3 节） |
| `onDataReceived(List<DataPoint>)`，含 `ECG_MV`、`LEAD_OFF` | 监听器事务 1（第 4 节） |
| `onError(TrackerError)` | 监听器事务 2（第 6 节） |
| `onFlushCompleted` | 监听器事务 3（ECG 从不发送；第 3.4 节） |
| `unsetEventListener` | 事务 3（第 3.3 节） |
| `disconnectService` | `unbindService`（第 7 节） |

厂商枚举值 `ECG_ON_DEMAND` 在线路上并不存在。客户端侧的 `ECG` 和
`ECG_ON_DEMAND` 这两个枚举值都映射到同一个线路字符串 `ECG`。

---

## 2. 绑定

### 2.1 目标

| 项 | 值 |
|---|---|
| 包名 | `com.samsung.android.service.health` |
| 服务组件 | `com.samsung.android.service.health/.tracking.requesthandler.WearTrackerService` |
| Intent action | `com.samsung.android.service.health.wear.sts.ACTION_SERVICE` |
| 是否导出 | 是；服务上没有 `android:permission` 属性（任何应用都能绑定） |
| 前台类型 | `health`（服务在 `onCreate` 中把自己提升为前台） |
| 参考客户端使用的绑定调用 | 带上述 action 的隐式 Intent，`setPackage("com.samsung.android.service.health")`，flags = `BIND_AUTO_CREATE`（值 1） |

显式的组件 Intent 同样有效；上述 action 是文档化的入口。

客户端应用必须能够看到该服务包（API 30+ 的包可见性）。客户端清单需要为包
`com.samsung.android.service.health` 添加一个 `<queries>` 条目（或等价的 intent 查询），
否则 `bindService` 会返回 false。

### 2.2 版本门槛（仅客户端侧）

服务不会在线路上交换任何版本。厂商客户端库在绑定前读取服务包的 `versionCode`，如果太旧就拒绝绑定：
服务 APK 里内嵌的那份副本要求至少 150407000，较新的参考客户端要求至少 160503000。
已安装的服务是 170005001。净室客户端可以执行同样的可选检查；就静态可观察的部分而言，
本文描述的线路协议在所有这些版本上都是一致的。

### 2.3 `onBind` 的行为

- 服务只有在内部「SDK policy」存储完成初始化之后才会返回它的 binder。`onCreate` 为此最多等待
  约 2 秒。如果初始化尚未完成（或已失败），`onBind` 返回 null，客户端收到的是 `onNullBinding`，
  而不是 `onServiceConnected`。
- Android 会在服务进程的生命周期内按 Intent 缓存 `onBind` 的结果。一旦出现过 null 绑定，
  重新绑定会一直得到 null，直到服务被销毁；客户端必须彻底解绑，稍后再试。
- 当最后一个客户端解绑时，服务退出其前台状态并调用 `stopSelf`。

### 2.4 客户端需要的权限

绑定本身不需要任何权限。权限在注册监听器时（事务 2）执行一次，并在每次投递数据之前再次执行，
使用的是 `Context.enforcePermission`，针对注册时捕获的 binder 调用方 pid/uid。

对追踪器类型 `ECG` 适用哪个权限，取决于 `appId` 字符串（第 3.2 节）所指定包的目标 SDK
以及手表操作系统版本：

| 条件 | `ECG` 所需的权限 |
|---|---|
| appId 包的 `targetSdkVersion >= 36` 且设备 `SDK_INT >= 36` | `com.samsung.android.hardware.sensormanager.permission.READ_ADDITIONAL_HEALTH_DATA`（保护级别：dangerous，运行时授予） |
| 其他情况 | `android.permission.BODY_SENSORS`（dangerous，运行时授予） |

如果服务找不到 appId 所指的包，其目标 SDK 会被视为未知，此时适用较粗粒度的规则（`BODY_SENSORS`）。

客户端必须在其清单中声明相关权限，并持有运行时授予。`dumpsys` 抓取结果显示，
SHM 手表应用（targetSdk 36）已获得这两个权限。

### 2.5 服务执行的调用方检查（「SDK policy」）

在每次注册监听器时（事务 2），权限检查通过之后，服务会判定调用方是否被允许使用该追踪器：

1. **开发者模式开启**（Health Platform 的设置，见第 8 节）：跳过策略检查，
   注册继续进行。
2. **开发者模式关闭**：
   - 如果该 appId 在本地缓存的、由服务器下发的黑名单上，注册会被拒绝。
   - 否则服务会为该 appId 查找缓存的策略（未缓存时向三星服务器拉取，端点路径
     `sdp/policies`，查询参数 `serviceId=<appId>`）。只有在以下条件全部成立时才允许注册：
     appId 包的签名证书与该策略中某个凭据匹配；策略未过期；策略中含有这样一个条目——
     其名称等于小写的追踪器类型（`ecg`）、其 SDK 字段等于 `T`、其访问类型等于 1。
   - 在拒绝时，或在查找过程中出现任何错误时（包括无网络），服务会向监听器发送
     `onThrowException(1)`（SDK_POLICY_ERROR），并把该 appId 加入一个等待配置的队列，
     稍后在后台重试。

对本项目的后果：重新签名的客户端（例如打过补丁的 SHM）不会匹配任何服务器凭据，
因此它需要在手表上开启开发者模式，否则会收到 SDK_POLICY_ERROR。

策略判定是异步的：事务 2 在判定作出之前就返回，错误（如果有）稍后才会到达监听器。

---

## 3. 服务接口

### 3.1 描述符与约定

| 项 | 值 |
|---|---|
| 接口描述符 | `com.samsung.android.service.health.tracking.IClientEventListener` |
| 实现者 | `onBind` 返回的那个 binder |

注意这个名字很容易混淆：服务所实现的接口叫
`IClientEventListener`；客户端所实现的回调接口叫
`IServiceEventListener`（第 4 节）。

该接口上每个事务的约定：

- 请求 Parcel 以 `writeInterfaceToken(descriptor)` 开头。服务对码 1..16777215 强制校验该 token。
- 所有事务都是双向的（flags = 0，不是 oneway）。
- 应答 Parcel 以标准异常头开头。用 `readException()` 读取它；成功时它是单个 int 0。
  如果服务端方法抛出运行时异常（例如 null 的 `appId` 或追踪器类型字符串），
  应答会携带该异常，`readException()` 会把它重新抛出。
- 字符串用 `Parcel.writeString` 写入（UTF-16，带长度前缀；null 的长度为 -1）。
- 事务码 `1598968902`（`INTERFACE_TRANSACTION`）返回描述符字符串。

### 3.2 `appId` 参数

除码 5 以外的每次调用都以一个 `appId` 字符串开头。厂商客户端总是传入调用方应用自己的包名
（`Context.getPackageName()`）。服务把这个字符串用作客户端身份，用于：按客户端维护追踪器记录、
权限规则所需的目标 SDK 查找、策略查找与签名匹配，以及后续逐批次权限检查所用的 pid/uid 记录。
客户端必须传入自己的包名。它不能为 null。

### 3.3 用到的事务

| 码 | 名称 | 请求（接口 token 之后，按顺序） | 应答（异常头之后） |
|---|---|---|---|
| 5 | getSupportedHealthTrackerTypes | （无） | 字符串列表：int 计数（-1 = null），随后是 count 个字符串 |
| 1 | createHealthTracker | String appId；String trackerType；类型化对象 TrackerUserProfile（int 0 = null）；String exerciseType（可空） | （无） |
| 2 | setEventListener | String appId；String trackerType；客户端监听器的强 binder（第 4 节） | （无） |
| 3 | unsetEventListener | String appId；String trackerType | （无） |
| 4 | flush | String appId；String trackerType | （无） |

对 ECG，请使用以下确切取值：

| 字段 | ECG 的取值 |
|---|---|
| trackerType | `ECG` |
| TrackerUserProfile | 缺省：写入 int 0（null 标记），不再写其他内容 |
| exerciseType | null（`writeString(null)`） |

TrackerUserProfile 的布局，仅为完整起见（ECG 不使用）：int 1（非 null 标记），随后是
float height、float weight、int gender、int age。

该接口上还有其他码，但 ECG 不需要：6 setExerciseState（String appId、
String trackerType、String state），7 setExerciseData（String appId、String trackerType、String
dataType、float 数组、long 数组），8 setPpgType（String appId、String trackerType、字符串列表）。

#### 码 5：getSupportedHealthTrackerTypes

在 binder 线程上同步执行。返回手表 sensor hub 所支持的线路追踪器类型字符串。
服务根据可用的传感器类型构建该列表；传感器类型 27 映射为 `ECG`。
可能的字符串：`HEART_RATE`、`ECG`、`PPG_GREEN`、`ACCELEROMETER`、`PPG_IR`、`PPG_RED`、`SPO2`、
`BIA`、`SWEAT_LOSS`、`SKIN_TEMPERATURE`、`SKIN_TEMPERATURE_CONTINUOUS`、`PPG_CONTINUOUS`、
`PPG_ON_DEMAND`、`EDA_CONTINUOUS`、`MFBIA_ON_DEMAND`。当列表中含有 `ECG` 时，ECG 可用。

厂商客户端会在进程生命周期内缓存该列表，并拒绝创建类型不在其中的追踪器。
净室客户端应在每次连接时做一次同样的检查。

#### 码 1：createHealthTracker

在服务侧是异步的：binder 调用只是把请求排入服务那个唯一的请求处理线程，然后返回。
处理过程会创建（或替换）按 appId、按追踪器类型的条目。这里不做任何权限或策略检查。
不会产生回调。

对同一个 appId 和追踪器类型，它必须先于码 2。如果码 2 在没有先创建的情况下到达，
除了码 2 所述的权限与策略检查之外，服务会静默地什么也不做（没有数据，也没有错误）。

#### 码 2：setEventListener

服务侧的事件顺序：

1. 同步地，在 binder 线程上：针对调用方的 pid/uid 做权限检查（第 2.4 节）。
   - 失败时（权限缺失，或该类型没有权限映射），服务会在提供的监听器上调用
     `onThrowException(0)`（PERMISSION_ERROR），这一步仍在本事务之内（对客户端的嵌套调用；
     见第 7 节），然后正常返回。
   - 成功时它记录该 appId 的调用方 pid/uid，并把注册排入队列。
2. 异步地，在请求处理线程上：开发者模式 / SDK policy 检查（第 2.5 节）。
   拒绝时：`onThrowException(1)`。成功时：把监听器挂到追踪器上，并在该 ECG 传感器尚未为其他客户端
   运行时启动它。

码 2 的应答只表示「已接受处理」。没有肯定的确认；第一个数据批次（或一个错误）才是唯一的信号。

监听器参数用 `writeStrongBinder(listenerBinder)` 写入（等价于
`writeStrongInterface`）。必须非 null。

#### 码 3：unsetEventListener

在服务侧是异步的（排入队列）。解除该 appId 对该追踪器类型的监听器绑定。
当该追踪器类型上已没有任何客户端注册时，服务会停止传感器。
解除一个未注册过的东西是无操作。不会产生回调。

### 3.4 Flush（码 4）与 ECG

不要对 ECG 使用 flush。厂商客户端在本地就拒绝对 ECG 使用 flush（它只允许
`ACCELEROMETER`、`PPG_GREEN`、`HEART_RATE`、`SKIN_TEMPERATURE_CONTINUOUS`、`PPG_CONTINUOUS`、
`EDA_CONTINUOUS`），而服务的 ECG 追踪器没有 flush 实现，因此对 ECG
永远不会发送 `onFlushCompleted`。

---

## 4. 客户端监听器接口

| 项 | 值 |
|---|---|
| 接口描述符 | `com.samsung.android.service.health.tracking.IServiceEventListener` |
| 实现者 | 一个由客户端创建、在码 2 中传入的 `Binder` 对象 |

客户端 binder 应当附加描述符（这样 `INTERFACE_TRANSACTION` 才能被应答），对码 1..16777215
的入站数据调用 `enforceInterface(descriptor)`，并在处理完之后把
`writeNoException()`（int 0）写入应答。这三个调用都是双向的：服务线程会等待应答。

| 码 | 名称 | 请求（接口 token 之后） | 应答 |
|---|---|---|---|
| 1 | onDataUpdated | ServiceDataPoint 的类型化列表（布局见下） | 仅异常头 |
| 2 | onThrowException | int errorCode（第 6 节） | 仅异常头 |
| 3 | onFlushCompleted | （无） | 仅异常头 |

如果客户端抛出异常或它的进程已死，服务在投递时会收到 `RemoteException`，
然后移除该客户端的追踪器条目（等价于一次 unset）；见第 7 节。

### 4.1 onDataUpdated 的 Parcel 布局

载荷是 ServiceDataPoint 对象的类型化列表（`createTypedArrayList` 格式）。每个
ServiceDataPoint 包含一个时间戳，以及一个由 ServiceValue Parcelable 组成的通用列表
（`writeList` / `readList` 格式）。由于内层列表是用 `Parcel.writeList` 写入的，
每个元素都带有通用值头和 Parcelable 类名。

顶层，在接口 token 之后：

| # | 类型 | 含义 |
|---|---|---|
| 1 | int | N = 数据点个数；-1 表示 null 列表 |
| 2 | 重复 N 次 | 一个 ServiceDataPoint 条目（见下） |

ServiceDataPoint 条目：

| # | 类型 | 含义 |
|---|---|---|
| a | int | 非 null 标记：0 = null 元素（后面没有其他字段），非 0 = 存在 |
| b | long | 时间戳，自 Unix 纪元起的毫秒数（墙上时钟，见 4.3） |
| c | int | M = 值的个数；-1 表示 null 列表 |
| d | 重复 M 次 | 一个通用列表元素（见下） |

承载 ServiceValue 的通用列表元素（Parcelable 的标准 `Parcel.writeValue` 编码）：

| # | 类型 | 含义 |
|---|---|---|
| i | int | 值类型标签；ServiceValue 为 4（`VAL_PARCELABLE`） |
| ii | int | 后续 Parcelable 载荷（第 iii..vi 项）的字节长度。仅当写入方运行在 Android 13 / API 33 或更新版本时存在，当前手表就是这种情况。 |
| iii | String | Parcelable 类名，`com.samsung.android.service.health.tracking.data.ServiceValue` |
| iv | int | 整数字段 |
| v | float | 浮点字段 |
| vi | long | long 字段（ECG 中恒为 0） |

净室客户端的实现指南：用 `readInt`、`readLong`、`readString`、`readFloat` 手工解析这个布局。
不要依赖 `Parcel.readList` / `readValue`，因为它们要求客户端类加载器上有一个类名与厂商完全相同的
Parcelable 类。用长度字段（ii）来稳健地跳过未知或意外的元素：在读取它之后记录数据位置，
然后在「该位置 + 长度」处继续。由于写入方和读取方运行在同一块手表上，
长度字段是否存在可以用 `Build.VERSION.SDK_INT >= 33` 判定。防御性的解析器还可以额外检查：
读完标签 4 和长度之后，下一项是否正是预期的类名字符串。

### 4.2 ECG 取值映射

每个 ECG 数据点恰好携带 6 个 ServiceValue。位置如下：

| 位置 | 整数字段 | 浮点字段 | 厂商库的键 |
|---|---|---|---|
| 0 | ECG ADC 计数（已扣除偏置） | ECG 电压，单位 mV（`ECG_MV`） | ECG_MV = 位置 0 的 float |
| 1 | PPG 绿光 ADC 计数（`PPG_GREEN`） | 未使用（0） | PPG_GREEN = 位置 1 的 int |
| 2 | 导联脱落状态（`LEAD_OFF`） | 未使用（0） | LEAD_OFF = 位置 2 的 int |
| 3 | 序号（`SEQUENCE`） | 未使用（0） | SEQUENCE = 位置 3 的 int |
| 4 | 最大阈值，ADC 计数 | 最大阈值，单位 mV（`MAX_THRESHOLD_MV`） | MAX_THRESHOLD_MV = 位置 4 的 float |
| 5 | 最小阈值，ADC 计数 | 最小阈值，单位 mV（`MIN_THRESHOLD_MV`） | MIN_THRESHOLD_MV = 位置 5 的 float |

厂商库只暴露最后一列的那些键（ECG_MV 为 float，PPG_GREEN int，
LEAD_OFF int，SEQUENCE int，MAX/MIN_THRESHOLD_MV 为 float）以及时间戳。位置 0 的原始 ADC 计数
和位置 4/5 的阈值 ADC 计数在线路上存在，但被库隐藏了。

单个批次内的逐样本有效性（重要）：

| 批次内的数据点索引 | 位置 0 | 位置 1（PPG 绿光） | 位置 2（导联脱落） | 位置 3（序号） | 位置 4/5（阈值） |
|---|---|---|---|---|---|
| 0 | 有效 | 第一个 PPG 样本 | 有效 | 有效 | 有效 |
| 5 | 有效 | 第二个 PPG 样本 | -1 | -1 | int -1，float -1.0 |
| 任意其他 | 有效 | -1 | -1 | -1 | int -1，float -1.0 |

因此导联脱落、序号和阈值都是按批次的，只由第一个数据点携带。使用方必须从索引 0 取它们，
并且必须把其他数据点里的 -1 当作「不存在」，而不是当作一个状态值。
（当前的 `EcgAdapter` 从批次最后一个数据点取导联值，按这个布局它永远是 -1。）

取值语义：

- **ECG mV（位置 0 的 float）**：由 sensor hub 的解析数据路径产生。如果手表的传感器
  框架不支持传感器 27 的解析数据特性，服务会回退到一条旧路径：此时 float 对每个样本都是常量
  -9999.0，只有 ADC 计数有意义。把 -9999.0 视为「mV 不可用」。
- **ECG ADC（位置 0 的 int）**：解析路径：原始样本减去传感器上报的每次事件 ADC 偏置；
  旧路径：原始样本减去 2097152（0x200000）。
- **导联脱落（位置 2，索引 0）**：解析路径：0 = 电极接触，5 = 导联脱落。旧路径：
  传感器事件中的原始导联状态字节（适配器的注释记为 0 = 手指，5 = 无接触）。
- **序号（位置 3，索引 0）**：解析路径：传感器事件的模式计数器；旧路径：传感器
  序号字的低 8 位。按 8 位回绕计数器处理。
- **阈值（位置 4/5，索引 0）**：解析路径：ADC 阈值减去偏置，以及传感器给出的
  正/负阈值（mV）。旧路径：ADC 值减去 0x200000，以及 0.0 mV。
- **PPG 绿光（位置 1）**：ADC 计数减去偏置；每批次最多两个样本（索引 0 和 5）。

### 4.3 批次、时序与顺序

- 来自 sensor hub 的每个传感器事件对应一次 `onDataUpdated` 调用。N = 该事件中的 ECG
  样本数（解析路径：该事件的 ECG 计数；旧路径：如果事件的计数字段等于
  1 则为 10，否则为 5）。当前适配器观察到并期望批次是 10 的整数倍。
- 同一批次内所有数据点共享同一个时间戳：服务收到该传感器事件时的墙上时钟时间
  （`currentTimeMillis`）。它既不是单调的，也不是逐样本的，还包含投递抖动。
  逐样本时间必须由采样率推导。
- 采样率不由服务配置（它以默认参数注册传感器）。适配器假定 500 Hz；见待解问题。
- 批次内的数据点按样本顺序排列。批次在服务里由单个按传感器的 worker 线程产生，
  且每次投递都是阻塞的双向调用，所以批次 N+1 不会在客户端应答批次 N 之前发出。
  在客户端，连续批次可能到达不同的 binder 线程；只有客户端在从调用返回之前完成处理
  （或按序入队），顺序才得以保留。
- 如果客户端很慢，它会拖慢该传感器所有客户端的 ECG 投递。处理函数必须快速返回
  （复制、入队、返回）。

### 4.4 PPG_ON_DEMAND 取值映射

`PPG_ON_DEMAND` 追踪器类型复用 4.1 中完全相同的 `onDataUpdated` 分帧；只有六个值位置的含义
不同。本节依据的是手表上观察到的服务实现（probe 运行加上服务反编译），而不是厂商 SDK 文档：
生产者 `PpgOnDemandTracker.fetchValueFromData` 总是按固定顺序为每个数据点写六个值——
绿光、绿光状态、红光、红光状态、红外、红外状态——而转换器
`ServiceDataPoint.convertPpgToDataPoint` 把位置 0..5 的整数字段映射到下面的厂商
键。与 ECG（4.2）不同，每个位置的 float 和 long 字段都未使用。

| 位置 | 整数字段 | 厂商库的键 |
|---|---|---|
| 0 | PPG 绿光 ADC 计数（`SemPpg100HzSensorEvent.getGreen()`） | `PPG_GREEN` |
| 1 | 绿光通道状态 | `GREEN_STATUS` |
| 2 | PPG 红光 ADC 计数 | `PPG_RED` |
| 3 | 红光通道状态 | `RED_STATUS` |
| 4 | PPG 红外 ADC 计数 | `PPG_IR` |
| 5 | 红外通道状态 | `IR_STATUS` |

取值语义：

- **通道状态（位置 1/3/5）**：0 = 正常（样本可用），-1 = 错误 / 无保证。当某个通道不存在时，
  生产者写入 ADC 计数 0、状态 -1，所以计数为 0 且状态为 -1 必须当作「无数据」。
- **ADC 计数**：传感器的原始值；服务不做任何偏置或缩放，也没有文档说明取值范围
  （它取决于传感器 HAL）。
- 所有六个值都是按数据点的——不存在像 ECG 的导联脱落/序号那样的按批次字段，
  批次内也没有「不存在」哨兵值。
- 绿光通道由码 8 选择（见下）；即使只请求 `GREEN`，红光和红外仍会以计数 0 / 状态 -1
  一起传输。

批次：服务对每个传感器事件发送一次 `onDataUpdated`，每个样本一个数据点
（线路上观察到 N = 1 个点，服务代码中每个事件构建一个点），每个点 M = 6
个值，与所选通道无关。标称传感器速率为 100 Hz（传感器类型 61）；
时间戳保持 4.1/4.3 的墙上时钟语义。`PPG_ON_DEMAND` 不允许 flush（见 3.4）；
数据无需 flush 就能流动，因为每个传感器事件都被直接投递。

`PPG_CONTINUOUS` 使用相同的六个位置和相同的码 8 通道选择（在一台 Galaxy Watch8、
SM-L320 上观察，请求 `RED` 和 `IR`：红光和红外计数带状态 0，绿光计数
0、状态 -1）。它在速率和投递上不同：sensor hub 以 25 Hz 采样，服务大约每 8 s 发送一次
`onDataUpdated`，N = 200 个数据点（每次调用约 185 kB）。每个数据点有自己的时间戳，
比前一个晚 40 ms，所以这里的逐样本时间无需推导。允许 flush（3.4）。
在两次调用之间 CPU 可以挂起，而在 `PPG_ON_DEMAND` 流式传输时它不能。

#### 码 8：setPpgType

请求在接口 token 之后，按顺序为：`String appId`、`String trackerType`、通道名
（`GREEN`、`RED`、`IR`）的字符串列表。服务用 `createStringArrayList` 读取该列表，
即与码 5 应答（3.3）相同的编码：先是 `int` 计数（-1 = null），随后是 count 个字符串；
probe 客户端是用 `Parcel.writeStringList` 写的。应答只携带异常头
（成功 = `readException()` 干净返回）。该调用在服务的请求处理线程上排队（第 7 节）。

顺序规则：通道选择对每个追踪器类型是全局的，并且只在追踪器（重新）注册其传感器时生效，
即追踪器尚未启动期间。因此对一个刚创建好的追踪器，`setPpgType` 必须先于码 2
（`setEventListener`）；之后发送它要到追踪器停止再启动才有效。一个创建并武装时未带码 8 的追踪器，
会保留最后一次武装它的那个客户端的通道集合。

### 4.5 PPG_CONTINUOUS

`onDataUpdated` 分帧相同，每个数据点的六个值也与 `PPG_ON_DEMAND` 相同
（4.4：绿光、绿光状态、红光、红光状态、红外、红外状态；未选中的通道为计数 0、状态 -1）。
在一台 Galaxy Watch7（One UI 8 Watch，Health Platform 1.7.00.05）上用 probe 客户端观察，
并从服务中读出：

- 服务注册的是传感器类型 60，即 25 Hz 的 PPG 传感器，而不是类型 61。LED
  通道来自码 8，与 `PPG_ON_DEMAND` 完全一样（在码 2 之前设置）。注意服务会把每个码 8
  列表*累加*进通道集合，直到追踪器被注销。
- sensor hub 会把样本分批：一次 `onDataUpdated` 携带一个数据点列表，每个数据点
  有自己的样本时间戳（与 4.3 不同，那里一批中的所有点共享一个时间戳）。在选中 `RED` 和 `IR`
  时，每批都持有 200 个点，大约每 8 s 一批；CPU 休眠期间观察到批次间隔最长
  约 19 s。
- `PPG_CONTINUOUS` 允许 flush（码 4），并由 `onFlushCompleted` 应答。
- 权限与 `PPG_ON_DEMAND` 相同（`BODY_SENSORS`，或者
  在 SDK 36 的手表上为 target SDK 36 的应用用 `READ_ADDITIONAL_HEALTH_DATA`）。
- 息屏时，只有这一个追踪器的客户端让 CPU 有 80-92 % 的时间在休眠，
  而 `PPG_ON_DEMAND` 让它 100 % 保持唤醒（每 100 Hz 样本一次 binder 调用）。

---

## 5. 连接顺序

1. 用第 2.1 节的 intent 调用 `bindService(intent, connection, BIND_AUTO_CREATE)`。如果它
   返回 false，说明服务缺失或不可见：报告失败。
2. 等待 `onServiceConnected(name, binder)`。把 `onNullBinding`（服务的策略存储尚未就绪，
   第 2.3 节）和 `onBindingDied` 视为连接失败。厂商库对绑定步骤使用 20 秒的
   总超时。
3. 事务 5。如果返回的列表不含 `ECG`，停止（不支持）。
4. 事务 1，参数为（packageName、`ECG`、null 的 profile 标记 0、null exerciseType）。
5. 事务 2，参数为（packageName、`ECG`、监听器 binder）。要在同一个线程上码 1 返回之后再发；
   服务会按到达顺序处理这两个。
6. 等待第一个 `onDataUpdated` 或一个 `onThrowException`。没有其他成功
   信号。厂商库在其「连接成功」回调里执行第 3 到第 5 步。

线路上没有握手、版本交换、会话 token 或客户端 SDK 版本字段。

---

## 6. 错误

### 6.1 服务投递的错误（监听器码 2，int 参数）

| 码 | 名称 | 何时 |
|---|---|---|
| 0 | PERMISSION_ERROR | 注册时权限检查失败（在码 2 内同步发送），或某次数据投递前权限检查失败（代替该批次发送，每批次一次，注册仍然保留） |
| 1 | SDK_POLICY_ERROR | 开发者模式关闭，且调用方在黑名单上、没有匹配的策略、策略已过期、不匹配策略的签名凭据，或策略查找失败（例如无网络） |

厂商库把 0 映射为 PERMISSION_ERROR，把任何其他值映射为 SDK_POLICY_ERROR。净室
客户端应当照做。

在 SDK_POLICY_ERROR 之后，监听器未挂上；客户端必须在原因修复后（例如开启开发者模式后）
重新注册（码 2）。在逐批次的 PERMISSION_ERROR 之后，注册仍然保留；权限重新授予后数据会恢复。

### 6.2 连接层失败（客户端侧，不在线路上）

| 情况 | 厂商库行为（供参考） |
|---|---|
| 服务包未安装 | 连接失败，码 0（PACKAGE_NOT_INSTALLED） |
| 服务 versionCode 低于库的最低要求 | 连接失败，码 1（OLD_PLATFORM_VERSION） |
| `bindService` 返回 false、超时、`onNullBinding`、`onBindingDied` | 连接失败，码 -1 |
| 事务抛出 `RemoteException` / `DeadObjectException` | 被库吞掉 |

净室客户端自行定义它的错误报告方式；这些码对服务没有意义。

---

## 7. 生命周期与线程

- **服务侧**：请求 1、2（后半部分）、3、4、6、7、8 被排入一个专用的
  「请求处理」线程并按 FIFO 顺序处理。码 5 以及码 2 的权限部分运行在
  入站 binder 线程上。
- **客户端回调**到达客户端的 binder 线程池。唯一的例外：码 2 期间抛出的
  PERMISSION_ERROR 是在客户端码 2 事务仍在进行时发起的嵌套调用，所以它会在发出码 2 的同一个
  客户端线程上、在 `transact` 返回之前被投递。如果错误处理函数需要某把锁，
  不要在码 2 调用期间持有不可重入的锁。
- **拆除顺序**：(1) 码 3 `unsetEventListener(packageName, "ECG")`；(2) `unbindService`。
  只解绑而不 unset 会让注册留在服务里，直到下一次投递以 `RemoteException` 失败，
  此时服务会移除它；如果服务进程一直活着而客户端进程也一直活着，传感器会继续运行。
  厂商库是在它的 disconnect 方法里同步调用自己的「连接结束」回调的；服务侧
  没有确认。
- **客户端进程死亡**：在服务下一次投递尝试时被检测到（`RemoteException`），
  这会移除该客户端的 ECG 条目，并在没有其他客户端时停止传感器。服务不对监听器
  使用 `linkToDeath`。
- **服务死亡或重启**：客户端收到 `onServiceDisconnected`（并且在系统重启服务后，
  因为用了 `BIND_AUTO_CREATE`，稍后会收到 `onServiceConnected`）。服务的所有状态都在
  内存里，因此追踪器和监听器都会丢失。厂商库不会重新武装任何东西；净室客户端如果仍在运行，
  应当在重连时重复第 5 节的第 3 到第 5 步。
  对服务 binder 使用 `linkToDeath` 可以得到更早的通知。
- **多个客户端**：注册以 (appId, 追踪器类型) 为键。对同一 appId 和类型的第二次创建会替换
  先前的条目。只要还存在至少一个 (appId, 类型) 注册，传感器就会运行。

---

## 8. Health Platform 开发者模式

- 它是服务内部的一个布尔特性开关，键为 `common_developer_mode`，默认关闭，保存在
  服务自己的偏好设置里。每次注册监听器（码 2）时都会读取它；改动之后无需重启。
- 开启时，SDK policy 检查（第 2.5 节）被完全跳过。权限检查（第 2.4 节）
  不受影响。
- 它从 Health Platform 设置界面（一个导出的 activity，action 为
  `com.samsung.android.service.health.intent.action.START_SETTINGS_ACTIVITY`）切换：连续点击该界面
  某个特定元素 10 次，每次都需在上一次点击后 10 秒内。每 10 次点击的序列翻转一次该标志。
  关闭它也会关掉依赖它的「feature mode」标志。
- 在所有者手表上（Health Platform 1.7.00.05），该元素是界面标题，资源 id 为
  `com.samsung.android.service.health:id/title`。标志开启时，界面会在标题下方显示副标题
  `[Dev mode]`（资源 id `...:id/dev_mode_subtitle`，各语言文本相同）。
  补丁器通过手表 ADB 从 `dumpsys activity top` 的视图层级中读取这两者
  （视图列为 `app:id/title` 和 `app:id/dev_mode_subtitle`，bounds 相对于父容器），
  因此它能检测该标志并把它打开（对标题执行 10 次 `input tap`，仅在副标题不存在时进行，
  因为点击是翻转式的）。它不使用 UI Automator：结束一次 UI Automator 会话会
  重新应用用户的屏幕旋转，而在按钮位于右侧佩戴的手表上，这会导致每次 dump 之后屏幕都上下颠倒。
- 变更时服务会向自己发送一个包内广播，
  `com.samsung.android.service.health.intent.action.SETTINGS_CHANGED_DEV_MODE`，附带布尔 extra
  `is_enabled`。其他应用无法接收它，所以客户端无法直接观察该标志。对客户端来说，
  唯一可观察的效果就是没有 SDK_POLICY_ERROR。

---

## 9. 待解问题 / 未验证

1. **写入方的长度前缀**：在设备上确认 `onDataUpdated` 中每个 ServiceValue 元素在类型标签 4
   之后都有 API 33+ 的长度 int（按手表的 OS 版本这是预期的）。解析器应校验类名字符串
   以发现不匹配。
2. **采样率**：通过该服务投递的 ECG 速率（适配器假定为 500 Hz），以及所有者手表上
   每批的典型 N（解析路径）。不由服务设置；取决于 sensor hub 默认值。
3. **解析路径还是旧路径**：所有者手表是否对传感器
   27 报告解析数据特性（真实 mV 值），还是使用旧路径（mV = -9999.0）。适配器记录的数值
   （直流耦合，约 -142 到 -31 mV）暗示是解析路径。
4. **短批次下索引 5 的 PPG**：在解析路径中，如果一批样本多于 5 个，但
   传感器只报告一个 PPG 样本，服务可能无法构建该批次。在设备上检查
   批次是否曾经缺失。
5. **导联脱落语义的实际情况**：确认索引 0 处 0 / 5 分别表示接触 / 无接触，以及
   导联脱落变化上报的频率。
6. **开发者模式元素**：已确认，见第 8 节（标题，`id/title`）。
7. **打过补丁的 SHM 的策略结果**：确认在开发者模式关闭时，打过补丁、
   重新签名的 SHM 会收到 SDK_POLICY_ERROR（签名不匹配），以及未修改的 SHM 包名是否
   在服务器上有策略。
8. **启动后 `onBind` 返回 null**：服务创建后（冷启动、无网络）策略存储未能在 2 秒内就绪
   从而导致 `onNullBinding` 的频率有多高，以及几秒后重试是否能在不杀掉服务进程的情况下成功。
9. **逐批次权限检查**：服务按注册时记录的 pid/uid 检查权限。如果客户端进程重启并以新的
   pid 注册，记录会被覆盖；确认重连之后不会出现因陈旧 pid 导致的失败。
10. **与原版 ECG 路径并发使用**：原生的 SHM ECG 传感器客户端与本服务能否同时
    持有传感器 27，以及第二个注册者会观察到什么。
