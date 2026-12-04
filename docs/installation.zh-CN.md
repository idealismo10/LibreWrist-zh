# 安装（操作手册）

> 中文翻译版 · 原文：[docs/installation.md](installation.md) · 随镜像同步更新，如有偏差以英文原文为准。

以下所有内容都假定设备归你本人所有，并已开启 ADB 调试（手表上是无线调试）。`$P` = 手机的 ADB 序列号，`$W` = 手表的 ADB 序列号，`<prefix>` = 构建时使用的 `PKG_PREFIX`。

## 0. 构建

```bash
scripts/fetch_deps.sh
# put the official APKs in apks/ with the names and hashes listed in apks/SHA256SUMS
PKG_PREFIX=com.example scripts/build_all.sh
```

产物在 `dist/` 中：手机 SHM、手表 SHM、手机桥接、手表桥接以及闹钟分支版。两个 SHM 应用用同一把密钥签名（`config.env` 中的 `KEYSTORE`）；GMS 要求如此才能在它们之间投递消息。

## 1. 用原版流程配对

SHM 需要手机与手表之间的 GMS Data Layer，它由**原版** Galaxy Wearable 的配对或迁移创建（不做修改；Galaxy Wearable 及其 watch plugin 原样使用）。

迁移一块用过的旧手表时已知的坑：

- **向导卡在 `GoogleAssistantStep`**：手机的 GMS 里留着与手表 NodeId 相同的旧 Wear 配置。重装配套应用并不会删掉它。有效的做法是：`adb -s $P shell pm clear com.google.android.gms`（**破坏性操作**：会清空手机上所有 Wear 配置和 Play 服务状态；请事先决定）。蓝牙配对关系会保留（由蓝牙协议栈保存，不是 GMS）。
- **手机忘记配对关系后第一次重试出现 `AUTH_FAILURE`**：属于正常现象；第二次尝试即可配对。
- **如果旧向导弹出 `ERROR_RESET` 或 `ERROR_UNPAIR`，不要点确定**：点确定只会在手机侧解除绑定，把手表留在中间状态。
- **手表处于最后一步（`phone_switching_status=7`）时不要按取消**：让传输层自行连接。
- **迁移后表盘/Tiles 一直转圈**：watch plugin 带着过期状态启动了。强制停止 Galaxy Wearable 和你手表的 plugin（`am force-stop <plugin>`）再重新打开。plugin 因型号而异：`com.samsung.android.waterplugin`（Watch4、Watch FE）、`com.samsung.android.heartplugin`（Watch5）、`com.samsung.wearable.watch6plugin`（Watch6）、`com.samsung.wearable.watch7plugin`（Watch7、Watch Ultra）、`com.samsung.wearable.watchuniteplugin`（Watch8 及更新）。

检查：`adb -s $P shell dumpsys activity service com.google.android.gms/.wearable.service.WearableService` 必须显示手表配置为 `IsConnected=true`。

## 2. 安装顺序

1. **手机 SHM**：`adb -s $P install -r dist/<shm-phone>.apk`。在手机上完成 ECG/BP 引导流程。
2. **手表 SHM**：`adb -s $W install -r dist/<shm-watch>.apk`，然后按补丁目录授予相应权限（`appops set com.samsung.android.shealthmonitors SCHEDULE_EXACT_ALARM allow`）。
   它会与系统自带的 SHM 并存（包名不同）；系统那份会继续报地区错误，且不会被使用。
3. 手表上装**手表桥接**和**闹钟分支版**；手机上装**手机桥接**。需要授予的权限、appops、通知监听器和豁免项：见 `catalogue/catalogue.json` 的 `grants` 段（按产物给出；格式见 [patches.md](patches.zh-CN.md)），摘要见 [shm-bridge/README.md](../shm-bridge/README.zh-CN.md)。补丁目录的 `installOrder` 段给出上面的顺序；`stockAppsToDisable` 列出可选禁用的原版应用。

要在升级时不丢数据：使用与上次安装相同的密钥和相同的 `PKG_PREFIX`。

手表 SHM 产物上有一项授予是设备级（device-wide）的：补丁器会把
`Lcom/samsung/android/hardware/sensormanager/` 追加到 `settings get global hidden_api_blacklist_exemptions` 中逗号分隔的列表里，这样手表应用才能使用三星的 sensor-manager 类——Android 16 / One UI 8 Watch 会阻止非系统应用使用它们（ECG、血压和睡眠呼吸暂停需要这些类）。该豁免对所有应用生效，但只适用于这一个包前缀。补丁器的「撤销所有更改」会精确移除这一项；若想手动操作，请从列表中精确删除该项（保留其他项），并且只有在没有任何项剩余时才删除该设置：

```sh
adb -s $W shell settings get global hidden_api_blacklist_exemptions   # note the current list
adb -s $W shell settings put global hidden_api_blacklist_exemptions '<list without our entry>'
# or, when our entry was the only one:
adb -s $W shell settings delete global hidden_api_blacklist_exemptions
adb -s $W shell am force-stop com.samsung.android.shealthmonitors
```

## 3. Health Platform 开发者模式（手表）

手表 SHM 通过 Health Tracking SDK 测量 ECG。没有开启 Health Platform 开发者模式时，服务允许你创建 tracker，但**不提供任何数据**（手指按在传感器上也只返回空批次）。

手表 → 设置 → 应用 → Health Platform → 连续点击「Health Platform」标题数次，直到其下方出现 **`[Dev mode]`**。非正常重启后它可能会重置：如果 ECG 收不到数据，先检查这里。

## 4. 验证

- 手机 SHM：BP 卡片不会一直停在「连接中」；手表节点显示为已连接。
- 手表上的 ECG：做一次测量，确认结果出现在手机上。
- 桥接：手表日志中记录到与手机的 RFCOMM 连接和 `hello` 交换；手机上的闹钟在手表上以分支版界面响铃，在手表上关闭/稍后提醒会作用于手机的闹钟。

**另一个带自家 Wear 配套应用的闹钟应用**可能在闹钟响铃时于分支版界面之上再显示一个界面。如果这造成困扰，只在手表上禁用它：
`adb -s $W shell pm disable-user --user 0 <package>`（用 `pm enable <package>` 还原）。
