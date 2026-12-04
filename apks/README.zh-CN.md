# apks/ —— 官方输入 APK

> 中文翻译版 · 原文：[apks/README.md](README.md) · 随镜像同步更新，如有偏差以英文原文为准。

本目录存放补丁流水线作为输入的**官方、未修改**的 APK。它们不存放在仓库中（`apks/*.apk` 已被 git 忽略）；由每位用户自行提供。

`inputs.json` 是每个输入的规范描述：文件名、SHA-256、包名、`versionName`/`versionCode`、`minSdk`/`targetSdk`、ABI、变体（`nodpi`，纯 APK，不是 bundle）、目标设备，以及获取途径（APKMirror 应用页面，或你已有的文件）。`SHA256SUMS` 由它生成（`scripts/gen_sha256sums.py`；若已过期，`--check` 会失败，`--verify-apks` 还会比较此处现有 APK 的包名和版本）。构建脚本在使用每个文件之前都会对照 `SHA256SUMS` 校验。

| 文件 | 包名 | 版本（版本号） | 变体 | 设备 | 获取方式 |
|---|---|---|---|---|---|
| `shm-phone-1.5.3.011.apk` | `com.samsung.android.shealthmonitor` | 1.5.3.011 (1503011) | arm64-v8a + armeabi-v7a, nodpi, minSdk 31 | 手机 | APKMirror 的「Samsung Health Monitor」（`samsung-electronics-co-ltd/samsung-health-monitor-2`）。 |
| `shm-watch-1.5.2.009.apk` | `com.samsung.android.shealthmonitor` | 1.5.2.009 (1502009) | armeabi-v7a, nodpi, minSdk 30 | 手表 | APKMirror 的「Samsung Health Monitor (Wear OS)」（`samsung-electronics-co-ltd/samsung-health-monitor-wear-os`）。 |
| `alarm-watch-1.3.05.5.apk` | `com.samsung.android.watch.alarm` | 1.3.05.5 (130505000) | 无原生代码, nodpi, minSdk 34 | 手表 | APKMirror 的「Alarm (Wear OS)」，`samsung-electronics-co-ltd/alarm-wear-os`，发布 `alarm-wear-os-1-3-05-5-release`。 |
| `shealth-7.2.0.041.apk` | `com.sec.android.app.shealth` | 7.2.0.041 (7020041) | arm64-v8a + armeabi-v7a, nodpi, minSdk 29 | 手机 | APKMirror 的「Samsung Health」（`samsung-electronics-co-ltd/s-health`），发布 `samsung-health-7-2-0-041-release`。 |

输入是锁定版本的（SHA-256 + versionCode）；补丁器从不从设备上拉取 APK。请使用原版 APK，而不是打过补丁的副本（打过补丁的构建包名或签名不同，无法通过哈希校验）。

把文件复制到这里之后，请校验它们：

```bash
cd apks && sha256sum -c SHA256SUMS
```

只支持 `inputs.json` 中列出的版本；不同的构建会故意校验失败，因为补丁模式是针对这些确切版本编写的。
要支持新版本，请更新它在 `inputs.json` 中的条目、运行
`scripts/gen_sha256sums.py`，并修复任何锚点不再匹配的模式。
切勿提交这些文件。
