# SHM Bridge —— 手机端应用 + Wear OS 配套应用

> 中文翻译版 · 原文：[README.md](README.md) · 随镜像同步更新，如有偏差以英文原文为准。

我们自己的这一对应用，在 Android 手机和 Galaxy Watch 之间通过**一条直接的 RFCOMM 会话**同步**通知、闹钟和通话状态**（不需要 PC，也不需要 Wi-Fi）。其余内容（SHM 数据、ECG/BP）走原版 Galaxy Wearable 配对建立的 GMS Data Layer，不由这里处理：见 [../docs/architecture.md](../docs/architecture.zh-CN.md)。

```
┌──────────────────────────┐   RFCOMM (UUID 8b6d5c1e-…)   ┌──────────────────────────┐
│ Phone: SHM Bridge        │ ◄─────────────────────────── │ Watch: SHM Bridge        │
│  BridgeLink (RFCOMM      │   /__bridge__/* frames       │  RfcommLink + FrameMux   │
│  server) + CommsHub      │ ────────────────────────────►│  BridgeHub               │
│  StatusProvider          │                              │  ⇄ Alarm fork (intents)  │
└──────────────────────────┘                              └──────────────────────────┘
```

不用 GMS，也不用 Gradle：纯 Java，用 `javac` + `d8` + `aapt2` + `apksigner` 构建（`scripts/build-bridge.sh`）。

包前缀 `shminterop` 是一个占位标记：构建时会把它改写为 `PKG_PREFIX`（`config.env`，见 `scripts/lib/stage_prefix.py`）。本 README 中的示例使用默认值。

## 构建

```bash
./shm-bridge/scripts/build-bridge.sh   # writes $DIST_DIR/shm-bridge-watch.apk and -phone.apk
BRIDGE_ONLY=phone ./shm-bridge/scripts/build-bridge.sh   # only one of them (watch|phone)
```

它用本地密钥库签名（`config.env` 里的 `KEYSTORE`，缺失时会自动生成）。`versionCode` / `versionName` 来自各自的 `AndroidManifest.xml`（手表 17 / 1.16，手机 10 / 1.9）。可选的 `PATCHER_CERT_SHA256`：见下文「状态提供器」。

## 安装与授权

用 `adb install -r` 安装（要原地升级，密钥和 `PKG_PREFIX` 必须与上一次安装相同）。**权限、appops、通知监听器和豁免的权威清单是 [`catalogue/catalogue.json`](../catalogue/catalogue.json) 里的 `grants` 段**（格式见 [../docs/patches.md](../docs/patches.zh-CN.md)）；安装器应用从那里读取。每次重装后都必须重新执行一遍。下面是等价的、从目录推导出的手动命令：

```bash
# Watch bridge (output "bridge-watch")
W=shminterop.shmbridge.watch
for p in POST_NOTIFICATIONS BLUETOOTH_CONNECT READ_PHONE_STATE ANSWER_PHONE_CALLS; do
  adb -s $WATCH shell pm grant $W android.permission.$p; done
for op in SCHEDULE_EXACT_ALARM USE_FULL_SCREEN_INTENT SYSTEM_ALERT_WINDOW MANAGE_ONGOING_CALLS GET_USAGE_STATS; do
  adb -s $WATCH shell appops set $W $op allow; done
adb -s $WATCH shell cmd notification allow_listener $W/$W.SamsungAlarmListener
adb -s $WATCH shell dumpsys deviceidle whitelist +$W

# Alarm fork (output "alarm-fork")
F=shminterop.shmbridge.alarm
adb -s $WATCH shell pm grant $F android.permission.POST_NOTIFICATIONS
adb -s $WATCH shell appops set $F USE_FULL_SCREEN_INTENT allow
adb -s $WATCH shell dumpsys deviceidle whitelist +$F

# Phone bridge (output "bridge-phone")
P=shminterop.shmbridge.phone
for p in ANSWER_PHONE_CALLS READ_PHONE_STATE POST_NOTIFICATIONS BLUETOOTH_CONNECT; do
  adb -s $PHONE shell pm grant --user 0 $P android.permission.$p; done
for op in ACCESS_RESTRICTED_SETTINGS SYSTEM_ALERT_WINDOW; do
  adb -s $PHONE shell appops set --user 0 $P $op allow; done
adb -s $PHONE shell cmd notification allow_listener $P/$P.BridgeNotificationListener 0
adb -s $PHONE shell cmd deviceidle whitelist +$P
adb -s $PHONE shell am start-foreground-service --user 0 -n $P/.CommsService
```

两个桥接都没有启动器入口（图标只在应用列表里出现；Android 10+ 在手机上可能显示一个通用的「应用信息」条目，这是预期行为）。刚安装的应用处于停止状态，在被某样东西启动一次之前收不到 `BOOT_COMPLETED`，所以每装好一个桥接就要把它启动一次（补丁器会做这件事）：

```sh
adb -s $WATCH shell am broadcast -a shminterop.shmbridge.START -n $W/.BridgeAlarmReceiver -f 0x20
adb -s $PHONE shell am broadcast --user 0 -a shminterop.shmbridge.START -n $P/.CommsBootReceiver -f 0x20
```

手表侧的 START 可以携带布尔附加参数 `--ez alarms false`，这会完全关闭闹钟同步（不响分支版、不响回退铃声、不设本地闹钟、也不往三星闹钟应用里写任何东西；`alarm/stop` 仍然有效）。当用户没有包含闹钟分支版时，补丁器会发送它（否则发送 `--ez alarms true`）；不携带该附加参数时设置保持不变（默认开启）。

手表侧的链接在该 action 上启动，在开机后、升级后（`BridgeAlarmReceiver`，它同时会重新挂载镜像过来的闹钟）也会启动，以及当 `am start -n $W/.MainActivity` 打开状态界面时启动。手机侧的服务同样由这三个触发点启动（`CommsBootReceiver`）。

### 配套模式（手表侧，无通知）

当手机在手表的「配套设备管理器」（Companion Device Manager）里与手表桥接建立关联后，只要手机通过蓝牙连着，系统就会绑定 `LinkPresenceService`。这个绑定能让进程保持存活（可感知、永不被冻结，在 Doze 下也一样），于是链接无需 `BridgeService`、也无需它的常驻通知即可运行（`CompanionLink`）。没有关联时，桥接会退回到 `BridgeService`（一个 `connectedDevice` 前台服务，其通知有自己独立的渠道「手机连接」，用户可以关掉）。需要手表为 Android 13+。

补丁器在装好手表桥接后建立这个关联，在回滚时移除它。手动做法：先让桥接成功连接手机一次（它会记录手机的蓝牙地址，只有 shell 能读到）：

```sh
adb -s $WATCH shell content query --uri content://$W.link          # phone_mac=..., companion=0|1
adb -s $WATCH shell cmd companiondevice associate 0 $W <phone_mac>
adb -s $WATCH shell am broadcast -a shminterop.shmbridge.START -n $W/.BridgeAlarmReceiver -f 0x20
adb -s $WATCH shell cmd companiondevice list 0
adb -s $WATCH shell cmd companiondevice disassociate 0 $W <phone_mac>   # back to notification mode
```

更新一个已关联的桥接（`adb install -r`）后，配套设备管理器会在几秒后丢掉它的用户 Doze 豁免（在一台 Wear OS 5 的 Galaxy Watch 上观察到；未关联的包会保留豁免，重新关联不会移除它，`REQUEST_COMPANION_RUN_IN_BACKGROUND` 也阻止不了）。补丁器会在链接步骤之后把它放回去；手动做法是在更新后重新执行 `adb -s $WATCH shell cmd deviceidle whitelist +$W`。

## 通信通道 `/__bridge__/`（手表）

在手表上镜像手机的通知、闹钟和来电。协议记录在 `FrameMux`、`BridgeHub` 和 `NotifCodec` 的注释中，以及 [../docs/architecture.md](../docs/architecture.zh-CN.md) 里。

- `RfcommLink`（由配套绑定或 `BridgeService` 维持存活）连接手机的 RFCOMM 服务器（它会尝试已配对设备，失败后按退避策略重连），并驱动 `FrameMux`（纯 Java）：它双向解析 `[int len][short pathLen][path][data]` 帧。`/__bridge__/*` 帧交给 `BridgeHub`（进程内）；其他帧一律丢弃（每个会话只记一次日志，只记路径长度）。所有 RFCOMM 写入都在同一把锁下以完整帧进行，空闲 2 分钟后会发出自己的 `/__bridge__/ping` 保活（并对手机的每次 ping 作出应答），而荒谬的 `len`（小于 2 或大于 16 MB）或 `pathLen` 意味着失步，会直接关闭会话。
- `BridgeNotifier`（tag 为 `br:<id>`，渠道 `br_<pkg>` 为 DEFAULT、`br_<pkg>_hi` 为 HIGH，对应 msg/call/alarm 三类）、`AlarmMirror` + `AlarmRinger` + `RingActivity`（在 `t + 5 s` 设置一个受管的 `setAlarmClock`，如果手机的 `alarm/ring` 先到就不响）、`CallMirror`（带接听/拒接的 `CATEGORY_CALL` 通知）。
- 日志：tag 为 `SHMBridgeComms`，只记路径/id/包名/长度。
- 帧复用器的主机侧测试：`watch/test/run-tests.sh`。

调试（接收器受 `android.permission.DUMP` 保护：只有 shell 和应用自身能调用）：

```bash
R="-n shminterop.shmbridge.watch/.BridgeActionReceiver --include-stopped-packages"
# inject a frame as if it came from the phone
adb shell 'am broadcast '"$R"' -a shminterop.shmbridge.DEBUG_RECV --es path /__bridge__/notif/post --es json "{\"id\":\"t1\",\"pkg\":\"com.example\",\"app\":\"Example\",\"title\":\"Test\",\"text\":\"Hello\",\"cat\":\"msg\",\"actions\":[{\"i\":0,\"label\":\"Reply\",\"reply\":true,\"choices\":[\"Ok\"]}],\"dismissible\":true}"'
# send a frame to the phone
adb shell 'am broadcast '"$R"' -a shminterop.shmbridge.DEBUG_SEND --es path /__bridge__/hello --es json "{\"v\":1,\"role\":\"watch\",\"caps\":[]}"'
adb logcat -s SHMBridgeComms
```

## 通信通道 `/__bridge__/`（手机）

手机侧代码在 `phone/src/shminterop/shmbridge/phone/`：`CommsService`（`specialUse` 前台服务；链接 `BridgeLink`，空闲 2 分钟后 ping `/__bridge__/ping`，处理 alarm/next 与 call/state）、`BridgeNotificationListener` + `NotifCodec`（notif/*、alarm/ring|stop）、`CommsHub`（分发与手表动作）、`StatusProvider`、`CommsDebugReceiver`、`CommsBootReceiver`，以及一个最小的 `MainActivity`：它启动服务，并显示与提供器相同的状态。

`BridgeLink` 在手机上用该服务 UUID 打开一个 RFCOMM 服务器。手表的 `RfcommLink` 会自行连接，其 `FrameMux` 投递 `/__bridge__/*` 帧。手机忽略通道之外的帧。SHM 不使用这个通道：它走原生 GMS Data Layer。从手表收到第一帧后，链接才算建立。

镜像能力（`caps`），默认为 `alarm`：手表经 Galaxy Wearable 配对时，通知和来电本身就原生到达，再镜像就会重复。配置（pref 项 `comms`，立即生效）：

```bash
P=shminterop.shmbridge.phone; r() { adb -s <phone-serial> "$@"; }
r shell am broadcast --user 0 -n $P/.CommsDebugReceiver -a shminterop.shmbridge.DEBUG_SEND \
  --es path config --es caps alarm            # or notif,alarm,call
r logcat -s SHMBridgeComms                    # only ids, packages, paths and lengths
# status / inject a frame as if it came from the watch / send one to the watch
r shell am broadcast --user 0 -n $P/.CommsDebugReceiver -a shminterop.shmbridge.DEBUG_SEND --es path status
r shell am broadcast --user 0 -n $P/.CommsDebugReceiver -a shminterop.shmbridge.DEBUG_SEND \
  --es path /__bridge__/notif/dismiss --es json "'{\"id\":\"<id>\"}'" --ez inject true
```

## 状态提供器（手机）

`<prefix>.shmbridge.phone.status`（`StatusProvider`，已导出）为补丁器应用提供桥接状态的只读单行视图。`query` 会校验调用方自身：它必须持有签名权限 `<prefix>.shmbridge.permission.STATUS`（由手机桥接声明），或用该权限 `knownCerts` 中列出的证书签名（见下）。之所以没有 `android:readPermission`，是因为补丁器应用无法申请一个名字里带每用户前缀的权限。其他调用方会得到 `SecurityException`；insert/update/delete 会抛 `UnsupportedOperationException`。它从不创建 hub，也不启动服务或链接：没有 hub 时它报告全 0 和空字符串。

| 列 | 含义 |
|---|---|
| `service_running` | 0/1：`CommsService` 正在运行 |
| `link_up` | 0/1：RFCOMM 会话已建立且手表发过帧（`BridgeLink.isUp()`） |
| `hello` | 0/1：当前链接上收到过手表的 `/__bridge__/hello` |
| `peer_caps` | 该 hello 中能力的 csv（`notif,alarm,call` 的子集），没有则为 `""` |
| `caps` | 手机自身镜像能力的 csv |
| `last_rx_age_ms` | 距最后一次收到手表帧的毫秒数，从未收到则为 `-1` |
| `version_code` | 手机桥接的 `versionCode` |

```bash
adb shell content query --uri content://shminterop.shmbridge.phone.status   # as the shell it needs the permission
```

**补丁器应用的签名者。** 补丁器应用用与桥接不同的密钥签名，因此单纯的 `signature` 权限匹配不上它。构建时设置 `PATCHER_CERT_SHA256`（64 位十六进制字符，冒号可有可无；`config.env`）：`build-bridge.sh` 随后会把该权限声明为 `signature|knownSigner` 并带上 `android:knownCerts="<digest>"`，同时把摘要写进 `<provider>` 内的 `<meta-data android:name="<prefix>.shmbridge.PATCHER_CERT">`（源码清单中为空）。`StatusProvider` 从自己的 `ProviderInfo` 读取这个 meta-data，当 `PackageManager.hasSigningCertificate(uid, digest, CERT_INPUT_SHA256)` 成立时放行调用方（API 28+；`knownCerts` 的 getter 是隐藏 API）；补丁器应用在设备上的构建也做同样这两处修改。留空（默认）时保持纯 `signature` 和空 meta-data，于是只有桥接自身的签名和 STATUS 权限持有者能进来。meta-data 检查在 API 29-30 上同样有效，那里 `knownSigner` 会被忽略（手机的 `minSdk` 是 29）。

## 闹钟分支版（`shminterop.shmbridge.alarm`）

三星闹钟应用（AlarmWatch 1.3.05.5）的一个分支，打包为 `shminterop.shmbridge.alarm`；它与系统应用共存。它把 Wear 数据层（GMS Wearable）替换为发往桥接的本地 intent，在手机闹钟响铃时使用三星的原生界面（CAlarmAlertActivity）。该分支由补丁流水线从官方 APK 生成；本仓库只包含它在 `alarm-fork/src` 下的源码类（见 `alarm-fork/README.md`）。

**优先级链**（在 `AlarmMirror` 中）：**AlarmFork** -> **AlarmRinger**。如果分支版已安装且手表桥接拥有 `SYSTEM_ALERT_WINDOW`（appop），闹钟使用三星原生界面。否则由 `AlarmRinger` 作为回退响铃。链接断开时由 `onFire` 产生的本地闹钟，在分支版可用时也使用分支版。

两个包（`watch` 和 `alarm`）都用同一个本地密钥库签名（`config.env` 里的 `KEYSTORE`，缺失时自动生成），并受签名权限 `shminterop.shmbridge.permission.ALARM_LINK` 保护（由桥接声明，由分支版使用）。

## 已知限制

- 手表经 Galaxy Wearable 配对时，镜像通知和来电会与原生到达的内容重复：这就是默认只镜像 `alarm` 的原因。
- STATUS 权限的 `knownSigner` 标志在 Android 10（API 29-30）上会被忽略；提供器自己的 `PATCHER_CERT` 检查不依赖它。

## 目录结构

```
shm-bridge/
├── watch/            # Wear OS companion (Java, no dependencies)
│   ├── AndroidManifest.xml
│   └── src/shminterop/shmbridge/watch/
│       ├── MainActivity.java     # minimal status screen + start the link
│       ├── CompanionLink.java, LinkPresenceService.java # companion mode (no notification)
│       ├── BridgeService.java    # FGS (connectedDevice): fallback host of the RFCOMM link
│       ├── LinkInfoProvider.java # shell-only link facts (phone_mac) for the installer
│       ├── RfcommLink.java       # RFCOMM client session with the phone + FrameMux
│       ├── FrameMux.java         # frame codec / session loop: RFCOMM <-> BridgeHub (pure Java)
│       ├── BridgeHub.java        # /__bridge__/ channel: dispatch, hello, send()
│       ├── BridgeNotifier.java   # mirrored notifications
│       ├── BridgeActionReceiver.java # actions/dismissals -> phone, DEBUG_SEND/DEBUG_RECV
│       ├── AlarmMirror.java, AlarmRinger.java, BridgeAlarmReceiver.java, RingActivity.java
│       ├── SamsungAlarm.java, SamsungAlarmListener.java # Samsung Alarm app integration
│       ├── AlarmFork.java        # integration with the Samsung Alarm app fork
│       ├── AlarmForkReceiver.java # receives dismiss/snooze from the fork
│       └── CallMirror.java, CallActivity.java, CallWatchService.java # incoming call (no audio)
│   └── test/                     # host-side FrameMux tests (run-tests.sh)
├── phone/            # phone app (Java, no dependencies)
│   ├── AndroidManifest.xml
│   └── src/shminterop/shmbridge/phone/
│       ├── MainActivity.java     # minimal status screen (same data as StatusProvider)
│       ├── CommsService.java     # FGS: link, alarm watcher, call watcher
│       ├── BridgeLink.java       # RFCOMM server + framing + keepalive
│       ├── CommsHub.java         # dispatch, state, capabilities, peer hello tracking
│       ├── StatusProvider.java   # read-only status ContentProvider (signature permission)
│       ├── BridgeNotificationListener.java, NotifCodec.java, CallNotice.java
│       └── CommsBootReceiver.java, CommsDebugReceiver.java
├── alarm-fork/       # source classes of the alarm fork (own short README)
│   └── src/shminterop/shmbridge/alarm/
│       ├── Link.java             # transport: /c_alarm/* in, /w_alarm/* -> bridge
│       ├── LinkReceiver.java     # BroadcastReceiver (stopped/muted/snoozeChanged)
│       └── LinkActivity.java     # invisible activity to reach the foreground (started)
└── scripts/
    ├── build-bridge.sh           # Gradle-free build (javac+d8+aapt2+apksigner)
    └── gen-call-notice-strings.py # generates the call_notice / alarm_label / bridge_strings resources
```
