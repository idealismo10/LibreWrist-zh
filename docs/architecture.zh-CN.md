# 架构与协议

> 中文翻译版 · 原文：[docs/architecture.md](architecture.md) · 随镜像同步更新，如有偏差以英文原文为准。

## 组件

```
watch: patched SHM   ⇄ GMS Data Layer (stock pairing) ⇄ phone: patched SHM
watch: bridge (RfcommLink/FrameMux) ⇄ direct RFCOMM ⇄ phone: bridge (BridgeLink)
watch: Alarm fork ⇄ local intents ⇄ watch bridge
```

一切都在手机与手表之间运行，不涉及 PC。

- **手表 SHM**（`com.samsung.android.shealthmonitors`）：官方应用，经改名后可和系统自带的那份共存，其中厂商/地区检查被禁用，ECG 通过健康追踪客户端（`watch-mod/src/shminterop/ecg/EcgAdapter.java`）测量，因为重新签名的应用无法访问专有的传感器通道。参见 [patches.md](patches.zh-CN.md) 和 [health-sdk.md](health-sdk.zh-CN.md)（健康追踪客户端）。
- **手机 SHM**：官方应用，与手表版使用相同的包名和相同的签名证书（GMS 只在相互匹配的「AppKey」（包名 + 证书）之间投递消息）。
- **桥接**（`shm-bridge/`）：我们自己的应用，用于镜像通知、闹钟和通话状态。在手表上，得益于闹钟应用的分支版（`shm-bridge/alarm-fork/`），闹钟会用原生界面响铃，由桥接发出的本地 intent 驱动。

## 帧格式

帧：`[int len][short pathLen][UTF-8 path][data]`，大端序，`len = 2 + pathLen + data.length`。心跳：内容为空的 `/__bridge__/ping` 帧。

两端都只处理 `/__bridge__/*` 帧；其他任何帧都会被丢弃（SHM 不使用这条链路：它走 GMS Data Layer）。帧格式违规（`len` < 2 或 > 16 MB，`pathLen` > `len - 2`）会关闭会话。

## 桥接传输

直接走 RFCOMM，不经过 PC：手机的 `BridgeLink` 是 RFCOMM 服务端（UUID `8b6d5c1e-3a24-4c0d-9f1b-6a7e2d5c4b3b`）；手表的 `RfcommLink` 探测已配对的设备并发起连接，由它的 `FrameMux` 承载会话。两端在 2 分钟没有发出任何帧后，各自发送 `/__bridge__/ping` 保活，且手表会回应手机的每一次 ping；手机在 6 分钟的清醒时间内没收到任何数据就丢弃会话（RFCOMM 没有读超时）。蓝牙链路断开时套接字会自行关闭，所以保活只用来发现「还在连、但已不再应答」的会话。请让保活周期保持在分钟级：来自手机的每一帧都会唤醒手表 CPU，早先 2.5 秒的保活让它在息屏状态下整夜约有 70% 的时间保持唤醒（约 9%/h）。

手表侧靠什么维持存活：当手机在手表上的 Companion Device Manager 中与手表桥接建立关联时（补丁器在安装桥接后通过 adb 完成这一步，用的是桥接在首次会话建立时记录、并通过 `<prefix>.shmbridge.watch.link` 暴露给 shell 的手机地址），系统会在手机连接期间绑定桥接的 `CompanionDeviceService`，进程无需通知也能保持可感知。没有关联时，链路由一个带常驻通知的 `connectedDevice` 前台服务支撑。更新已建立关联的桥接会让 Companion Device Manager 撤销它的 Doze 豁免，因此补丁器会在链路步骤之后重新施加豁免。
补丁器的还原操作会在卸载桥接之前移除该关联。

唯一的配置是被镜像的能力（`caps`），通过桥接的调试 receiver（`path=config`）修改；参见 `shm-bridge/README.md`。

## 状态提供者（手机）

手机桥接暴露一个只读的 `ContentProvider`：`<prefix>.shmbridge.phone.status`，向持有签名权限 `<prefix>.shmbridge.permission.STATUS` 的调用方、或由证书 SHA-256 出现在提供者 `<prefix>.shmbridge.PATCHER_CERT` meta-data 中的证书签名的调用方开放（该证书是补丁器应用的证书，由 `build-bridge.sh` 和端上引擎通过 `PATCHER_CERT_SHA256` 设置）；提供者在代码中用 `hasSigningCertificate` 校验这一点。只有一行数据：服务是否运行、链路是否可用、是否收到手表的 `hello`、对端与自身的能力、距上一帧的毫秒数，以及桥接的 `versionCode`。它绝不会创建 hub 或启动链路。各列与细节：[shm-bridge/README.md](../shm-bridge/README.zh-CN.md)。

## `/__bridge__/` 通道 —— 消息（UTF-8 JSON，每帧 ≤ 64 KB）

链路打开时，双方各自发送 `/__bridge__/hello` `{"v":1,"role":"watch|phone","caps":[...]}`；幂等状态（`notif/sync`、`alarm/next`）会在每次 `hello` 之后完整重发。GMS 可用时，Galaxy Wearable 已经原生镜像了通知和通话，所以手机默认只声明 `caps=["alarm"]`。

### 通知
- 手机 → 手表：`notif/post`（稳定 id = 取 StatusBarNotification key 的 SHA-1 的前 16 个十六进制字符；相同 id 的 `post` 表示更新）、`notif/remove`、`notif/sync`（权威 id 列表）。
- 手表 → 手机：`notif/dismiss`、`notif/action`、`notif/reply`、`notif/open`（最后一个需要手机上的 BAL 豁免：appop `SYSTEM_ALERT_WINDOW allow`）。

### 闹钟
- 手机 → 手表：`alarm/next` `{"t":<epoch ms>|null}`（手表会在 `t + 5 s` 自行安排一个闹钟，即使链路断开也会响；除非下一个闹钟属于时钟应用，否则 `t` 为 null，因为其他应用的 `setAlarmClock()` 从不发起响铃）、`alarm/ring`、`alarm/stop`。
- 手表 → 手机：`alarm/snooze`、`alarm/dismiss`（手机先尝试时钟应用的通知操作，再尝试 `ACTION_SNOOZE_ALARM`/`ACTION_DISMISS_ALARM`，最后调用 `cancelNotification`）。
- 手表上的 UI 优先级：闹钟分支版 → `AlarmRinger`（我们自己的兜底）。
- 分支版 ⇄ 桥接（本地 intent，由签名权限 `<prefix>.shmbridge.permission.ALARM_LINK` 保护）：`/c_alarm/started`（startActivity 到 `LinkActivity`）、`/c_alarm/stopped|muted|snoozeChanged`（广播到 `LinkReceiver`），以及返回桥接的 `/w_alarm/dismiss|snooze`。

### 通话
- 手机 → 手表 `call/state` `{"s":"ringing|offhook|idle"}`；手表 → 手机 `call/answer`、`call/reject`。两台设备之间连上 HFP 后，音频和界面由系统负责；没有 HFP 时，我们自己的界面是兜底。

### 隐私
通知正文、姓名和号码从不记入日志：只记录 id、包名、路径和长度。

## 获取输入 APK（补丁器应用）

「获取」步骤会把每个输入与补丁目录中的 sha256 核对（这是唯一的信任锚点），无论它来自手动选择的文件还是下载。下载来自引导式浏览器：一个 WebView（`ApkMirrorWebView`）、一个引导界面（`GuidedBrowserHost`）和一个 `RedirectChain`，它们都由同一个 `SiteGuide`（`data/SiteGuide.kt`，纯 JVM）参数化：起始 URL、导航允许列表、引导步骤、下载判定、允许提供文件的 host，以及 `normalizeDownloadUrl`。`InputSource`（`ApkMirror`、`Yyb`）把导航参数（`Route.guidedBrowser(inputId, source)`）映射到对应的 guide，`InputApp.sources()` 列出某个输入可用的来源，主来源在前（第一个是卡片上的主按钮，其余放进「更多方式」菜单）。

- `ApkMirrorGuide`：https 的 `apkmirror.com` 页面，3 步引导，经一跳到其 CDN。
- `QqGuide`（应用宝，每个输入通过 `obtain.yyb` 单独启用）：起始页 `https://a.app.qq.com/o/simple.jsp?pkgname=<package>`，只允许 `a.app.qq.com` / `sj.qq.com` 上的页面。该页面直接以 http 链接到 `imtt[N].dd.qq.com/.../<32 hex>.apk`；该链接会被升级为 https（CDN 提供的是同一个文件），并且只接受完整文件的文件名，绝不接受 `_offset_` 分段镜像或 `microdown.myapp.com`。不做跳转，不使用 cookie。2 步引导；不解析版本号，由 sha256 判定。

两者最终都经由 `ApkDownloader`（仅 https）走到 `AcquireViewModel.downloadFrom` -> `InputStore.download`。

## 无设备测试

- `shm-bridge/watch/test/run-tests.sh` —— 手表 mux。
