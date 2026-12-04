# Samsung Health 调研（账号登录、并存构建、受限功能）

> 中文翻译版 · 原文：[docs/samsung-health-survey.md](samsung-health-survey.md) · 随镜像同步更新，如有偏差以英文原文为准。

状态：**调研 + 已实现的手机侧补丁**（所有者已批准后续工作）。补丁位于补丁目录中（profile `shealth`，见 [patches.md](patches.zh-CN.md) 的「Samsung Health 7.2.0.041」），`scripts/build_shealth.sh` 会产出一个经过静态校验并已签名的构建（`dist/shealth-7.2.0.041-shealth.apk`）——**尚未安装到任何设备上**。手表侧的后续工作（GW5P 上的 Vascular Load）经调研确认是**硬件层面的不可行（no-go）**——见 [shealth-watch-survey.md](shealth-watch-survey.zh-CN.md)。数据存放在 `$WORK_DIR/shealth-survey/` 和 `$WORK_DIR/shealth-watch-survey/`（APK、解码后的目录树、证据日志）。来自 APK 的任何内容都不在仓库中；这些笔记只引用类名/方法名。

方法：用 jadx 1.5.6 逐 dex 反编译（`-j 4 -Xmx8g`；整包模式即使 10g 也会 OOM）以获得可读源码，另外用 apktool 3.0.3 完整解码（`d -r`）做无损的 smali 检索。有一个 dex（`classes8`）在任何堆大小下都会让 jadx 失败（总是在同一个类、约 45% 处崩溃）；它的包仍由 smali 覆盖。

全文使用的混淆名对照（来自这个构建）：`cln` = `OOBEManager`、`b11` = `AppStateManager`、`j9v` = `SamsungAccountManager`、`l220` = `TermsOfUseManager2`、`ozn` = 构建 flavor/国家工具、`m9v` = SA 应用 intent 派发器、`aa1` = sasdk web 流程、`dwc` = GMS 可穿戴辅助类、`tf80` = `WearOsNodeStatusHelper`。

## 1. 重新签名后的三星账号登录与云同步

### 应用实际发送了什么

**任何云端请求里都没有签名，也没有包名**。每一个面向云端的接口都用内嵌的 `client_id` `1y90e30264`，加上三星账号签发的 token 和设备哈希来标识自身：

| 接口面 | 端点 | 身份材料 | 计算位置 |
|---|---|---|---|
| SA 网页登录（内嵌 sasdk） | 经 Chrome Custom Tab 访问 account.samsung.com | `client_id`、`redirect_uri=sasdk://samsunghealthhybridweb/login`、PKCE `code_verifier` | `aa1.r/t`；scheme 在 manifest 中声明 |
| SA 应用登录（已安装 SA 应用时） | intent `com.msc.action.samsungaccount.SIGNIN_POPUP` 等 | extras `client_id`、`mypackage="com.sec.android.app.shealth"` | `m9v.e/f/c`（字面量） |
| Token 交换 | `POST /auth/oauth2/token`（account.samsung.com） | 授权码 + `client_id` + verifier，在应用内完成 | `SamsungAccountRequest.getTokenByAuthCode` |
| 健康后端 JWT | `https://api.samsungknowledge.com/knowledge-ws/v1.3/auth/access_token` | `Authorization: Bearer base64("at=<SA token>,su=<url>")`，查询参数 `pvid`/`svid` | `jwt/a.java`、`jwt/v2/HealthIdJwtApi` |
| 健康数据服务器 | `https://shealth-api.samsunghealth.com` | `app_id=1y90e30264`/`X-SC-App-ID`、`x-sc-uid`、`x-sc-access-token`；`User-Agent=model;build;healthsdk=7.00.6.011`；`ai`=SHA-256(android_id)、`sg`=SHA-256(SA userId) | `DataServerInterface`、`HeaderUtil`、`FingerPrintUtil.getHash` |
| SCloud/SCSP | `ers.samsungcloud.com`、`api.samsungcloud.com` | `x-sc-app-id=1y90e30264`、`x-sc-cdid/x-sc-pdid`=PBKDF2(Android ID)、SA access token | `scsp/framework/core/identity/api/IdentityHeader` |
| SMP 推送 | `com.sec.spp.push`（SPP agent，仅三星 ROM） | `sppAppId=12fb0a5b3859f81c` 字面量 | `SmpInitializerImpl`、`SppInterface.register` |
| AI 助手 | `https://api.samsunghealthai.com` | `X-SA-GUID`、SA access token、session token | `aiassistant/data/remote/interceptor/HttpHeaderType` |

内嵌的 SA SDK（`com.osp.app.signin.sasdk.*`）**没有任何证书摘要计算**（没有 `MessageDigest`，没有 `GET_SIGNATURES`；唯一的 `getPackageInfo` 是 `browser/BrowserUtil` 里的存在性检查）。应用里所有证书哈希（`FingerPrintUtil.getFingerPrint`）都用来校验*其他*应用（SDK 策略调用方、easyMover、手表服务）——从不校验自己。

### 用户覆盖方案：向云端伪造包名 + 签名

调研结论是，更省事的方案就够了：**根本没有需要伪造的东西**。云端从来看不到 APK 的包名或签名证书——身份由 `client_id`（构建期常量）+ 绑定到用户账号的 SA token + 设备哈希（Android ID、SA GUID）构成。重新签名的 APK（无论什么包名）出示的都是同一套凭据。包名跨越信任边界的地方只有两处，而且都在本地、不在云端：

- **SA 应用交接**（`m9v`）：在发给 `com.osp.app.signin` 的 intent 里带上 `mypackage="com.sec.android.app.shealth"`。SA 应用是否校验调用方，是在 *SA 应用内部*决定的，不在这里——而在非三星手机上 SA 应用并不存在，于是 `DataConfig` 把 `SAMSUNG_ACCOUNT_CLIENT=false`，应用改用**内嵌的 Custom Tab 流程**，该流程完全自包含（重定向 scheme 是静态字面量，不是从包名推导出来的）。在**三星**手机上 SA 应用存在，应用就走上交接路径并失败（issue #19：SA 应用拒绝这个改过名、重新签名的副本，并答复说三星账号已存在）。模式 `shealth-samsung-account-absent` 让应用在每台手机上都表现得好像 SA 应用不存在：`DataConfig` 里的包名检查、`AccountManagerProvider` 的 metadata 检查、内嵌 SDK 的 SA 存在性检查以及存储的账号类型（`pref_health_account_type`）全都被中和。
- **SakAttestation**（`SakAttestation` 设置 `AttestationParameterSpec.setPackageName(...)`，字面量）：改过名的应用却以原包名做认证，产生的密钥认证链与它自己的 UID 包名对不上。只有服务端流程用到该认证时才会有影响。它在本地也有影响：在三星手机上（Android 12+、Knox API 级别 >= 20、支持 SAK），`KnoxAdapter.isAksSakMandatory()` 为 true，数据服务必须通过 Knox TIMA 密钥库或 SAK 创建数据库密钥，而它们会拒绝这个改过名的副本。首次启动设置随后以 `0x2700010` 停止（issue #19：`OOBE_ERROR_KNOX_INIT` = `0x27`，然后是 Knox 结果 16，经 `IcccAdapter.getValueWithHex` 为 `00010`）。模式 `shealth-knox-absent` 让 `KnoxAdapter.isSupportedKnoxVersion()` 返回 false，于是应用就像在其他手机上一样使用 Android 密钥库（`requestKeyInitForNonSamsung`）。

### 问题 1 的结论

- **在代码层面，登录与同步与签名无关**。重新签名的副本——无论保留原包名还是改名——都通过内嵌 sasdk 流程出示同一套凭据。
- **早先的「卡住」并不是重新签名造成的。** 所有者此前在真机上尝试时卡在「Iniciar sesión」，跑的是**原版、三星签名**的应用（见 `shm-remake2/docs/protocol-gaps-2026-10-03.md`）：Chrome 把 `sasdk://samsunghealthhybridweb/login` 重定向投递给 `ResponseReceiverActivity`，而后者没做处理就关闭了。关掉 Custom Tab、把 Samsung Health 从最近任务中移除后重试，登录便完成了。这是一个不稳定的 Custom-Tab 交接问题，不是签名关卡，因此重新签名应当能以同样的方式登录；仅本地（Local-only）的 OOBE 补丁仍然**默认关闭**（`offByDefault`），作为重新签名的构建在设备上失败时的兜底。
- syncadapter 针对 authority `datastore` 声明了 accountType `com.osp.app.signin`（OS 级 SA 账号）；没有 SA 应用时，应用回落到自己的 authenticator（`com.samsung.health.auth`、`syncadapter_samsung_mobile_web.xml`）。
- 推送（SPP）在非三星手机上根本不会注册（`SMP_5002 SPP is not installed`）——属于预期情况，不阻塞任何事。

**实证测试（需要所有者参与，使用一次性的 AVD，不动所有者的设备）：** 安装未修改、重新签名的 APK；用一个临时 SA 账号走 OOBE 登录；观察三个环节：(1) Custom Tab 带着授权码返回 `sasdk://samsunghealthhybridweb/login`；(2) `POST /auth/oauth2/token` 成功；(3) 带 `X-SC-App-ID 1y90e30264` 的请求发往 `api.samsungcloud.com` 成功。三项全过 = 确认登录 + 同步可用。

## 2. 并存构建（改名副本与原版共存）

### 改名会触及什么（静态分析结果）

- Manifest：28 个 `<provider>` authority；其中 **16 个源自 `com.sec.android.app.shealth.*`，12 个源自 `com.samsung.android.app.shealth.*`**（它们*不*随包名变化，需要一张显式映射表），另有 8 个自定义 `<permission>`（部分为 `signature`）和自定义 action。现有的 `manifestRebrand` 操作（`superpatcher/engine.py:723`）只覆盖 package 属性和 `com.sec...` 前缀的 authority/权限——针对这个 APK，必须扩展成数据驱动的 authority 映射（以及自定义 action）。否则并存安装会因 authority/权限重复而失败。
- 代码：**167 个文件中共有 254 处字面量 `"com.sec.android.app.shealth"`**。根据手表链路分析分类如下：
  - *自我寻址，必须重写*：约 40 处 `intent.setPackage(...)`（BootReceiver、小部件、`message.a.i` 和 `connectivity.b.a` 中的 syncmanager 派发）、`setClassName` 调用（`TrackerSensorCommonIntentService`、计步器/Bixby 服务、运动卡片）、`CallerIdentity.isOtherApp`、`DataRequestAdapter` 的自我豁免与 blob 通道、`HealthDataStore` 的平台绑定、可穿戴身份 JSON（`ml80`、`qcn`、`wj80`），以及 `WearableMessageLibConstants.SHEALTH_PACKAGENAME`（它还供给 `WearableMessageLibSignatureCheckerLib.checkSignature`——内嵌的 5 张三星证书）。
  - *必须保留*：指向其他应用的字面量（`com.samsung.android.wear.shealth`、`watchmanager`、`shealthmonitor.*`、`com.samsung.android.service.health`），以及用作协议端点名（`provider`、`wearable.syncmanager`）和 intent action 的 `com.samsung.android.app.shealth.*` *类命名空间*字符串。

### 阻塞点：手表

手表链路**只在 GMS Wear OS 数据层**（这个 APK 里没有 SAP/SAAgent）。有两个监听器（`WearableListenerService`，监听 `wear://*/samsung_health/...`）；手表应用（`com.samsung.android.wear.shealth`）通过 manifest meta-data `wear-trusted-peer-packages` 和手表侧自身的配对与手机应用配对——两者都锚定在原版包名上。路由本身基于 URI/node，但应用内部的分发会用 `setPackage("com.sec.android.app.shealth")` 重新寻址载荷，而手机在 manager-capability JSON 里也用这个字面量向手表宣告自己。

**结论：在原版应用仍存活的情况下，改名副本收不到手表健康数据。** GMS 按可信对端配对（原版）投递，即使载荷被截获，也会被内部的 `setPackage` 分发重新路由进原版应用。禁用原版（`pm disable-user`）能消除手机侧的争用，但*手表侧*的配对仍指向原版包名 + 三星证书；要桥接这一点就得连手表 APK 也一起打补丁（工作量更大，本次未调研）。

可选方案，按应考虑的先后顺序：

1. **打补丁的副本保留原版包名；原版应用被移除**（由所有者在安装时明确决定；在 Motorola 上它是用户应用，可正常卸载）。这是选定的路径。手表配对、签名检查、认证和所有自我寻址都保持自洽，因为包名没变。失去的是：原版应用自身的 UI/云端使用。
2. **改名并完整重写字面量**：对云端/UI 实验以及仅用 Health Connect 的场景可行，但在处理手表侧之前，手表数据相关功能一直是死的。工作量见下文。
3. 真正的并存（原版存活 + 带手表数据的改名副本）：仅凭手机侧证据就判定 **no-go（不可行）**。

## 3. 无账号的 OOBE

- **向导本身没有登录步骤。** `res/res/navigation/oobe_nav_graph.xml`：欢迎 → 同意（条款/PP/PS + 可选的 AUTOSYNC/AGE 同意项）→ 权限 → `OOBEManager.done`（`cln.y0().w0(activity)`）。
- 持久化：SharedPreferences **`home_state_sharedpreferences`**（主进程）/ `home_state_sharedpreferences_remote`（`:remote`），键 **`home_state_oobe_checked=true`**（另有 `oobe_done_time`、`is_new_user`）。启动时会遍历 `AppStateManager$StateType`（DpError、MultiUser、HSUpgrade、ChinaMinorAge、**OOBE**、LockMode、**SamsungAccount**、……）。
- **账号关卡紧跟在 OOBE 之后**：`j9v`（`SamsungAccountManager`）的 `t0()`——当 `SamsungAccountUtils.isDeviceSignInSamsungAccount` 为 false 时 `s0()` 返回 `LOG_OUT`；在非中国版构建上这是一个停止状态，会在首次打开仪表盘时拉起 `HomeSaSignInActivity`（action `SA_MANDATORY_GUIDE`），按返回键会关闭应用。**中国版 flavor 恰好短路了这个停止状态**（`ozn.X()`）。
- 之后的复查：每个 activity 经 `BaseActivity`/`b11` → `j9v.t0`；SA 变更 → `clearApplicationUserData()`（清空 OOBE 状态）；SA 国家变更会重走向导（`l220.O0()`，action `HOME_OOBE_REONBOARDING_BY_SA_CC`）；服务端条款变更会重走同意流程。
- 最小补丁：让 `j9v.s0()` 报告为已登录（或让 `t0` 的尾部在非中国版上接受 `LOG_OUT`）——只改一个点，条款/同意流程保持完整。也可以选择预置 `home_state_oobe_checked` 来完全跳过向导。依赖账号的功能（同步、备份、AI）随后会各自降级，而不是把你弹回登录。

## 4. 受限功能

### 限制机制的一般原理

- **没有任何 tracker 以「是不是三星手机」为门槛。** `SsdkVendorCheck.isSamsungDevice()` 确实存在，但只守护 S-Cover SDK；`SemFloatingFeature` 只限制 AI 建议/Now Brief 路径（见下文）。非三星手机本身并不是本次调研的 tracker 的门槛。
- 功能开关在**本地**解析：`config/FeatureManager` → `config/Feature` 的值来自 SharedPreferences `final_feature_list_pref`（prod 版），覆盖 `config/FeatureGroup` 中的编译期默认值。**没有服务器写这些 pref。** 内置了一个覆盖 UI：`config/FeatureListActivity`（manifest 中 `exported=false`），当 `SdkDevPolicyControl.isDeveloperModeOn` **且** `FeatureManager.isEnabled()` 为真时，可从 `HomeSettingsAboutActivity.L1()` 进入（`FeatureManager.isEnabled()` 的条件是 `Build.TYPE == "eng"` **或** `/sdcard/Download/SamsungHealth/` 下存在 `FeatureSettingOn` 文件）。在分区存储（targetSdk 36）下，应用几乎肯定读不到这个标记文件——实际可用的解锁方式是对 `isEnabled()` 打一行补丁。
- tracker 磁贴真正的逐功能门槛，是**已连接手表通过可穿戴通道宣告的 `tracker_feature` 能力 JSON**（持久化在 `com.samsung.health.device_profile` 的 Health-Data 行中）。手表型号允许列表（`WearOsNodeStatusHelper$SupportDeviceForWearOs`、`AutoExerciseUtil$SupportDeviceList`）用于设备*注册*，不是用来限制 tracker 的。
- 有几个磁贴注册在 `Common_watch8_trackers` 之后（`HServiceFactory.java:279-308`）——而该键**默认为 `true`**（`FeatureGroup.java:343`，`.setDev(true)`），所以 antioxidant、vascular-load、training-planner 和 heart-health 这几个 HService 在这个构建里已经注册了。

### 逐功能表

| 功能 | 实际门槛 | 数据来源 | 分类 | 强制打开 UI 的单一开关 |
|---|---|---|---|---|
| Energy Score / Vitals（"vitality"） | 手表能力 `tracker_feature.vitality_score` → `hrv_support`（`ns70.d`、`c370.isDeviceSupportVitality`），锁存进 `VITALITY_IS_HRV_SUPPORTED_*` pref | `com.samsung.shealth.vitality_score`，**也在手机侧计算**（`VitalityDataGenerateWorker`），依据同步来的 HRV/睡眠/活动数据 | 混合：磁贴门槛由手表宣告；分数计算可通过补丁修改 | FeatureList `vitality_show_tile_without_capabilities` = true |
| Antioxidant Index | 注册在 `Common_watch8_trackers` 之后（默认 true）+ Labs pref `SETTING_LAB_ENABLE_ANTI_OXIDANT`（默认开启）；该磁贴不读取手表能力 | 实时测量**在手表上运行**（`AntioxidantWearableMessage`，MESSAGE_ID `tracker.antioxidant`），存储为 `com.samsung.health.antioxidant` | 依赖手表应用（测量） | 无需开关（已经打开）；除非手表应答，否则数据为空 |
| Vascular Load | 同样的注册（默认开启）+ Labs pref；**可见性：SA 账号国家 ≠ US**（`f73.d()` → `BpTrendCountryUtil.d()`、`ozn.h0()`）；手表能力 `vascular_load_feature` 版本 ≥ 1000 且支持（`ye80.checkMapCapability`） | 手表根据 MAP/bioactive 计算；`com.samsung.shealth.mean_arterial_pressure`、`vascular_load_raw_data`（双向同步） | 混合：账号门槛在本机；数据在手表侧 | 若账号是 US，则给 `BpTrendCountryUtil.d()` 打补丁；否则不需要 |
| Daily cardio load（"training_load"） | **无** —— `HServiceFactory.java:308` 无条件注册 | 手表发送 `training_load.*` 行（双向；目标是 phone→watch 可写） | 仅数据依赖手表应用 | 不需要 |
| Fitness Index（"pfi"） | **无** —— 无条件注册 | `com.samsung.shealth.physical_fitness_score`（这个 APK 里没有生产者）+ 服务端内容（`PFIContentNetworkManager`） | 混合：分数来自手表/同步，内容来自服务器 | UI 不需要 |
| 就寝引导 / 睡眠指导 | 计划无条件注册；手表计划通过 `tracker_feature.common_program_sync` + `program_spec` 同步；AI 建议的发布受 `ContextualInsightCapabilityProvider.isAvailable` 限制 | 就寝时间窗在**手机侧**根据睡眠会话计算（`OptimalBedtimeData`）；任务双向同步；指导视觉内容来自 `api.samsungknowledge.com`（`sleep_coaching_server` 标志） | 混合：就寝时间计算在本机，任务在手表，内容在服务器 | 磁贴不需要 |
| 跑步教练 / 运动 | 仅看手表能力：`auto_activity_recognition.supported_types.running`（`tcw.p()`）、`sport.max_hr_auto_update`、`sport.remote_control_version` | 手表运动数据 | 依赖手表应用 | mirror pref 可写但只是次要的；需要手表自己宣告 |
| AI insights / AI brief / Healix | `sdk/aisuggestion/.../Rune`：需要 `SEM_PLATFORM_INT ≥ 160000` + `SEC_FLOATING_FEATURE_FRAMEWORK_SUPPORT_PERSONALIZED_DATA_CORE`（One UI / 三星平台）——**OS 级，无法在这个 APK 里打补丁**；LLM 后端在服务器（`insight.samsunghealth.com`、`api.samsunghealthai.com`） | 服务端 LLM + 设备端文档发布 | 受服务器 + 三星平台限制 | 没有单一开关；服务器调用本身与签名无关 |

### 「只对新款手表开放」的情形

凡是三星把某项功能限制到更新的手表*世代*，门槛就是手表侧 Samsung Health 宣告的 `tracker_feature` JSON——那套逻辑在**手表 APK** 里，不在这里。手机侧仍有两个可动用的杠杆：

1. 能力 mirror/锁存 pref，以及 `vitality_show_tile_without_capabilities` 这类标志，可以强制打开 UI；以及
2. 对于原始输入本来就会同步的功能（HRV、睡眠会话、MAP），手机有自己的计算路径（`VitalityDataGenerateWorker`、`OptimalBedtimeData`）——即使手表从不宣告该能力，分数也能在本地算出。而*测量*必须在手表上运行的功能（antioxidant）需要手表侧应用配合；那是另一个项目（手表 APK 未调研）。

## 5. 中国版构建 7.00.6.012（issue #8）

为什么重要：当构建 flavor（`fs90.u()`）不是中国版、而账号国家（`ozn.Y`）为 `CN` 时，国际版构建在使用中国大陆注册的三星账号登录后会自行关闭（`lcf`，日志 `"Global APK, China SACC, NO Smart Switch"` → `HomeAppCloseActivity`、`OOBE_GLOBAL_APK_CHINA_SACC_APP_CLOSE`）。可选的 `shealth-china-account-gate` 模式会跳过该检查，但服务器分区在构建时由 flavor 决定，所以国际版构建仍然连国际服务器，而 CN 账号的数据存在三星的中国基础设施上。中国版构建才是真正的解决办法。

来源：不在 APKMirror 上（7.00.6.012 的发布页是 404）。应用宝（YingYongBao）以单个 APK 提供（无拆分）：flavor `chinaFinalRelease`，sha256
`b40e9bc5e927db43dadbe5d5c41d2c99d7f7787c44c6d5bb664bceb5686e77ca`，365,359,180 字节。用 apktool
解码到 `$WORK_DIR/shealth-cn-survey/tree`。

发现（非三星手机、重新签名、改名）：
- **Flavor 检查**：`wr50.Y()`（flavor 包含 `chinaFinal`），51 处调用；它选择 `*.samsunghealthcn.com` 服务器，sasdk 使用 `account.samsung.cn`。
- **账号可选**：这里 `q7v` 是 `SamsungAccountManager`；`q7v.q0` 在中国版上跳过 `LOG_OUT` 停止状态，因此 `shealth-oobe-local` 模式是多余的（未纳入 `shealth-cn` profile），中国账号关卡同样多余（这个 flavor 上不存在该检查）。
- **sasdk 的 `CLIENT_ID`** 与 011 相同（`1y90e30264`），所以重新签名后登录行为与国际版构建一致（见 §1）。
- **ChinaMinorAge** 读取 `Settings.Secure` 的 `minors_mode`，非三星 ROM 没有这一项：不会拦截。
- 除 011 已有的之外，没有再发现签名、厂商或 CSC 方面的关卡。

锚点：一旦把混淆名替换成内容选择器，每个 `shealth` 模式都同时适用于两个构建（已用 `superpatcher.py analyze` 在两个 APK 上检查）：

| 模式 | 011 位置 | 012 位置 | 选择器变化 |
|---|---|---|---|
| `shealth-ai-provider-start` | `GenerativeAiProvider.a()`（lambda `up1`） | 相同（lambda `lp1`） | 不带 lambda 类的 `bodyAll` |
| `shealth-vitality-tile` | `FeatureGroup.getGroupVitality`（工厂 `gz6.g`） | 相同（工厂 `rt.g`） | 对字面量使用 `insertInMethodAtMatch`，任意寄存器与工厂类 |
| `shealth-capability-gates` 第 2 步 | `xvx.K0(SleepItem, gc5)` | `wvo.Q(SleepItem, …)` | 无需文件；签名形态 + `getSleepTrackDeviceList(` |
| `shealth-launcher-badge` | 9 个图标 | 12 个图标（多出 3 个未使用的 `mipmap-anydpi*/ic_launcher*`） | `expect: atLeastOne` |
| `shealth-oobe-local` | `j9v.s0()La11;` | `q7v.n0()Lw01;` | 无需文件；函数体含 `LOG_IN`/`LOG_OUT` + `"getContext(...)"` |

尚未验证：在打过补丁的构建上用中国账号登录并与云端同步（我们没有 CN 账号；需要报告者参与，或在测试设备上准备一个 CN 账号）。

## 可行性与工作量（go / no-go）

| 部分 | 结论 | 粗略工作量（不含所有者投入的时间） |
|---|---|---|
| 重新签名副本上的登录 + 云端 | **预计可行（go）** —— 代码与签名无关；早先的卡住是原版应用不稳定的 Custom-Tab 重定向造成的（重试即可解决） | 在设备上测试补丁器构建出的 APK |
| 无账号 OOBE | **可行（go）** —— 已实现，默认关闭 | 已构建；待设备上验证 |
| 功能开关 UI + 本地关卡 | **可行（go）** —— 已实现（`isEnabled` + `L1` 补丁，vitality 默认值） | 已构建；待设备上验证 |
| GW5P 上的 Vascular Load / Antioxidant | **不可行（no-go）—— 硬件原因**：手表应用随附了这两个功能，但它的 sensorhub 缺少相应能力（`initVascularLoadSensorCapability available=false`、`initAdvancedGlycationEndproduct… false`）；见 [shealth-watch-survey.md](shealth-watch-survey.zh-CN.md) | 无；不要为此构建手表补丁 |
| Training load / Fitness Index / 就寝磁贴 | **本来就不受限，或可通过开关打开**（默认开启） | 只需在设备上验证 |
| AI brief / Now-Brief 发布 | **在这个 APK 里不可行** | 受三星平台限制（One UI 7 `SemFloatingFeature`），OS 级 |
| 原版存活 + 手表数据的并存 | **不可行** | 手表侧配对使它变成一个手表 APK 项目 |
| 改名构建（仅云端 / 仅 HC） | 有条件可行 | 引擎中的 authority 映射操作 + 字面量重写操作，约 1 周（含集成测试） |

推荐路径：打补丁的副本使用**原版包名，并移除原版应用**（由所有者在安装时决定），若重测通过则保留 SA 登录，否则把仅本地（Local-only）补丁改为默认开启。大多数 tracker 磁贴靠默认值就能亮起来；GW5P 保持原版（不对手表打补丁——那里没有可解锁的东西）。只有当所有者明确希望原版应用同时存活、并接受副本失去手表数据时，改名路径才值得构建。

## 明确未做的事

- 没有在任何设备上安装任何东西；构建出的 APK 只通过了静态校验（badging、res 一致性、arsc 引用、签名）。设备上验证是下一步。
- 尚未在重新签名的构建上跑过实证登录测试（早先的卡住发生在原版应用上，重试后消失；步骤见上文）。
- GW5P 保留原版手表应用——不存在手表构建，且根据 [shealth-watch-survey.md](shealth-watch-survey.zh-CN.md)，也不计划做（Vascular Load / Antioxidant 因硬件不可行）。
- 尚未提交任何内容。
