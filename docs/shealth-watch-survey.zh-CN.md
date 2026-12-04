# Samsung Health（Wear OS）调研 —— Galaxy Watch5 Pro 上的 Vascular Load

> 中文翻译版 · 原文：[docs/shealth-watch-survey.md](shealth-watch-survey.md) · 随镜像同步更新，如有偏差以英文原文为准。

状态：**调研**（尚未改动补丁目录或构建）。问题：能否用一块手表侧补丁补全手机侧的 Samsung Health 补丁（见 [samsung-health-survey.md](samsung-health-survey.zh-CN.md)），让所有者那台 Galaxy Watch5 Pro（SM-R920）上的 Vascular Load 可用——三星目前把它限制在 Watch8 世代？

## 输入

`com.samsung.android.wear.shealth` **7.00.0.131**（versionCode 7000131，minSdk 35，targetSdk 37，3 个 dex，arm64+armv7，141 MB），以只读方式经无线 ADB 从所有者的手表拉取（`$WORK_DIR/shealth-watch-survey/shealth-watch-7.00.0.131.apk`，sha256 `19ba5da4…f3a07`；解码目录树在 `decoded/`）。与手机版构建同属 7.00 世代：**完整的 Vascular Load 实现就在这个 APK 里**——`app/vascularload/`（activity）、`tracker/vascularload/`（data/domain/monitor，36 个类）、`tile/prototile/vascularload/`，甚至还有一个开发者用的 `TestVascularLoadActivity`。它是被 rollout 状态关掉的，而不是因为没有代码。

## 手机↔手表契约（来自手机侧调研，已在本目录树上确认）

- 手表会宣告一个包含 `tracker_feature` 的能力 JSON；手机读取 `tracker_feature.vascular_load_feature`，要求 **`version >= 1000`** 且 **`vascular_load_support == true`**（`ye80.checkMapCapability`；日志 tag `SHEALTH#VLWearManagerRepositoryImpl`）。否则手机会隐藏该磁贴（另外还有一个「三星账号国家 ≠ US」的检查，对本所有者已满足）。
- 手机也会发送自己的能力 blob（`xg80.a()`，键为 `antioxidant`、`vascular_load_feature` `{version:1002, vascular_load_support:true}`、`training_load_feature`、`vitals_feature`、……）——在手机侧这些已经硬编码为开启（见手机侧调研）。

## 手表侧的门槛链条

1. **`mg7`**（初始化协程，在应用进程启动时运行）用 `nsb.a(type, ctx)` = `SemSensorManager("sem_sensor").isAvailable(type)`（带缓存）探测三星私有传感器，并为每个传感器写一个 pref：`initSrbrSleepAnalyzerSensorCapability`（0x11…）、`initMovementSensorCapability`（0x38）、`initRespirationSensorCapability`（0x37）、`initAdvancedGlycationEndproductSensorCapability`，以及 **`initVascularLoadSensorCapability`**：写入 pref **`sensor_map_support`** = `isAvailable(0x45)`（传感器类型 69）。这是**唯一的写入者**；`p4c.C` 读取它时默认值为 **false**（`SharedPreferences.getBoolean(key, false)`）。
2. **`zte.<clinit>`** 构造对外宣告的 VL 能力：`{version: 1002 (0x3ea), vascular_load_support: p4c.C("sensor_map_support")}`——正是 `ye80` 要求的形态。`a47`/`oj0` 构造一个同族的 blob `{version: 1000, sensor_map_support, heart_health_support: sensor_map_support && lg9.a() >= 90000}`。
3. **`rue.a()`**（VL tracker 可用性）= `sensor_map_support && tracker.vascular_load registered (tub) && !tj0.a()`；`tj0` 是类似的 BP 趋势检查。tracker id 本身（`lub`，id `"45"`）是无条件注册的——那里没有门槛。
4. VL 链条中没有别的地方检查手表型号；世代门槛就是这个标志。

所以：**一个布尔 pref `sensor_map_support` 就能开关整个功能族**，而在这块手表上它只能是 false（除非探测通过，否则没有东西会写它；所有者看不到 VL）。

## 悬而未决的问题：GW5P 上的传感器类型 0x45 —— **已有答案：不可用**

`isAvailable(0x45)` 是向 sensorhub（`sem_sensor` 服务）询问一项私有能力。这一点已于 2026-10-12 经实测确定：在所有者同意后，于 `logcat` 持续输出的情况下重启了手表应用，`SHW - SensorCapabilityInitializer` 打印出整套结果：

```
[initSrbrSleepAnalyzerSensorCapability]         available=true
[initMovementSensorCapability]                  available=true
[initRespirationSensorCapability]               available=true
[initAdvancedGlycationEndproductSensorCapability] false
[initVascularLoadSensorCapability]              available=false
```

GW5P 的 sensorhub **不暴露能力 0x45（69）**——即 Vascular Load 的 MAP 算法所需的那项——也不暴露 advanced-glycation 那项。这是硬件/固件层面的门槛（较老的传感器世代），不是 rollout 开关：pref 被写成 `false`，是因为探测确实失败。强行设 `sensor_map_support=true` 只会打开一个背后没有数据的 UI。原始抓取：`$WORK_DIR/shealth-watch-survey/init-logcat.txt`。

为完整起见记录一个相关依赖：Vascular Load 由血压（MAP）数据推导而来，而在 Samsung Health 上这要求手表的 **BP 功能已完成校准**——鉴于探测结果，这一点已无意义。

## 手表构建的重新签名/配对工作

- **手表 manifest 里没有 `wear-trusted-peer-packages`**，但手表仍然钉住了手机：GMS 的远端对端映射表（手机上的 `dumpsys activity service com.google.android.gms/.wearable.service.WearableService`）把手表应用 `com.samsung.android.wear.shealth`（证书 `9ca5170f…`）列为可信对端 `AppKey[com.sec.android.app.shealth, 9741a0f3…]`，即原版手机证书（见下文「结局」）。`r7c` 内嵌了与手机侧检查器相同的 5 张三星证书，但它唯一的使用者是 `HealthDataProvider`（校验手表侧调用方），不受我们手机证书的影响。字面量 `com.sec.android.app.shealth` 出现在数据行里（默认对端包名），不是安全关卡。**不过手机侧需要一个模式**：我们的手机构建仍带有厂商 meta-data，钉住 `com.samsung.android.wear.shealth` + *原版*手表证书摘要；一旦手表应用重新签名，这个钉住就必须去掉——在 `shealth` profile 中加一个 `shealth-wear-trusted-peers` 模式（去掉该 meta-data，仿照 `shm-wear-trusted-peers`）。
- 手表的 `res/` 是干净的：**没有扩展名/魔数不匹配**（约 1800 个文件中 0 个），所以这个目标不需要 `renameFile` 操作。3 个 dex；apktool 能干净地解码（480 MB 目录树）。
- 该应用预装在手表上（uid 10086，系统分区）。安装重新签名的副本需要沿用所有者已对 SHM 手表版采用的做法：为用户 0 移除原版副本、安装我们的版本、保留原 APK 备份以便回滚。对这个包，`stockAppsToDisable` 的语义可能需要「卸载」这个变体（构建时再定）。
- 手表内部的自签名检查：这个检查器在手机上的副本属于遗留/失效状态（Tizen 时代的 nonce 流程）；手表构建是否需要把对应的检查中和掉，属于构建阶段的工作（与 `shm-watch` 已解决的那类检查相同）。

## 补丁点（数据驱动的候选，手表系列 `shealth-watch`）

| 候选 | 位置 | 效果 |
|---|---|---|
| A（首选，1 处） | `mg7.initVascularLoadSensorCapability`：在 `p4c.b0` 写入之前，把 `nsb.a(0x45, ctx)` 的结果替换为 `const/4 v3, 0x1` | 每个读取方（zte 能力、rue 可用性、a47/oj0 blob、tj0 BP 趋势）都会自然看到支持，与探测通过时完全一样 |
| B（等效，2+ 处） | `zte.<clinit>` 常量置 true + `rue.a()` 首项置 true | 效果相同，但改动点多 |

注释用的厂商覆盖（vendor-override）措辞：*sensor capability probe overridden*；只替换 MAP/vascular-load 能力对应的探测结果（`nsb.a` 本身保持不变——其他传感器保留真实的探测结果）。

## 可行性结论（go / no-go）

**GW5P 上的 Vascular Load 不可行（no-go）。** 实现就随手表应用分发，门槛只有一个 pref，但这个 pref 正是传感器探测的诚实答案：sensorhub 缺少能力 0x45。给它打补丁只会得到一个空功能；唯一剩下的路线是在手机上根据同步来的 BP 数据自行计算 vascular-load 分数——那是新功能开发，不是厂商覆盖，而且没有三星手机，BP 校准本身可能就跑不起来。Antioxidant Index 在这套硬件上同样行不通（`initAdvancedGlycationEndproduct…` 为 false）。这份手表调研就是「为什么」的记录；不计划做手表构建。

## 结局：两个手机应用，不做手表构建

用重新签名的手机构建对已配对的手表做测试表明，手表侧只信任三星签名的手机应用（证书摘要 `9741a0…`）：用我们的密钥签名的手机副本会停止与手表同步。既然不计划做手表构建，上面提到的 `shealth-wear-trusted-peers` 模式也就不需要了。最终交付的设计（见 `docs/patches.md`，Samsung Health）是：手表继续使用 Play 商店的原版 Samsung Health，而打补丁的副本以它自己的包名 `${PKG_PREFIX}.shealth` 安装，从三星云端读取同样的数据。
