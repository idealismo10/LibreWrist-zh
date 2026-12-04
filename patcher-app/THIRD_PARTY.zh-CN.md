# 补丁器应用的第三方组件

> 中文翻译版 · 原文：[patcher-app/THIRD_PARTY.md](THIRD_PARTY.md) · 随镜像同步更新，如有偏差以英文原文为准。

应用或其引擎随附的每个库，在加入构建文件之前都必须在此列出并注明许可证。仅在构建时和仅在测试时使用的工具另行列出。

## 随应用分发

| 组件 | 坐标 | 许可证 | 使用方 |
|---|---|---|---|
| libadb-android | `com.github.MuntashirAkon:libadb-android:3.1.1`（JitPack） | GPL-3.0-or-later **或** Apache-2.0（我们采用 Apache-2.0；逐文件 SPDX 头为 `GPL-3.0-or-later OR Apache-2.0`；POM 里只写了「Other」） | `:adb` |
| spake2-java（Android 绑定） | `com.github.MuntashirAkon.spake2-java:spake2-android:2.2.1`（JitPack，由 libadb-android 引入） | LGPL-3.0（POM；动态链接的原生库，见注释） | `:adb`，经由 libadb-android |
| Bouncy Castle | `org.bouncycastle:bcprov-jdk15to18:1.81`（Maven Central；libadb-android 也以同一版本引入） | MIT（Bouncy Castle Licence） | `:adb`（自签 ADB 证书）、`:app`（自签的签名证书）以及 libadb-android |
| Conscrypt | `org.conscrypt:conscrypt-android:2.5.3`（Maven Central） | Apache-2.0 | `:adb`：为配对提供 TLS 1.3 和密钥材料导出，由 libadb-android 以反射方式加载 |
| AndroidX Annotation | `androidx.annotation:annotation:1.9.1`（由 libadb-android 引入） | Apache-2.0 | `:adb`，经由 libadb-android |
| Jetpack Compose（BOM、UI、foundation、runtime） | `androidx.compose:compose-bom` 及它所锁定的库 | Apache-2.0 | `:app` |
| Material 3（含 Expressive API：`MaterialExpressiveTheme`、`MaterialShapes`、波浪进度条） | `androidx.compose.material3:material3` | Apache-2.0 | `:app` |
| Material Icons Extended | `androidx.compose.material:material-icons-extended` | Apache-2.0 | `:app` |
| Compose Google Fonts（可下载字体 API；Roboto Flex 在运行时通过 Google Play 服务获取，不打包字体文件） | `androidx.compose.ui:ui-text-google-fonts` | Apache-2.0（Roboto Flex 本身：SIL OFL 1.1） | `:app` |
| Navigation Compose | `androidx.navigation:navigation-compose` | Apache-2.0 | `:app` |
| Credential Manager | `androidx.credentials:credentials` 1.5.0 | Apache-2.0 | `:app`；在系统密码管理器中保存并读取所导出的签名密钥的密码 |
| Credential Manager Play 服务提供方 | `androidx.credentials:credentials-play-services-auth` 1.5.0 | Apache-2.0 | `:app`；在 Android 12 和 13 上使用 Google 密码管理器。作为传递依赖引入 Google Play 服务认证客户端库（`com.google.android.gms`，适用 Android SDK / Play 服务条款，不是 Apache-2.0） |
| Google Play 服务 Block Store | `com.google.android.gms:play-services-auth-blockstore` 16.4.0 | Android SDK / Play 服务条款（不是 Apache-2.0） | `:app`；可选的额外副本，把签名密钥存到 Google 账号中（端到端加密的云备份）。仅在存在 Google Play 服务时使用；任何失败都会回落到常规的文件备份 |
| Lifecycle（Compose 的 runtime 和 ViewModel） | `androidx.lifecycle:lifecycle-runtime-compose`、`lifecycle-viewmodel-compose` | Apache-2.0 | `:app` |
| Activity Compose、Core KTX | `androidx.activity:activity-compose`、`androidx.core:core-ktx` | Apache-2.0 | `:app` |

注：libadb-android 声明其 spake2 依赖为 LGPL。它以独立库的形式动态链接，从而让应用自身的许可证选择保持开放；在锁定版本时必须核对该版本的确切许可证文本。已针对锁定版本核实：libadb-android 3.1.1 的源码带有 `GPL-3.0-or-later OR Apache-2.0` 头（其中一个文件还带有 `BSD-3-Clause`），spake2-android 2.2.1 的 POM 声明 LGPL-3.0。spake2-android 和 conscrypt-android 2.5.3 的原生库具有 16 KiB 的 ELF 段对齐（已在 arm64-v8a 上检查）。

曾考虑但未使用：`sun-security-android`（libadb-android 的 README 推荐的证书生成器）按其 POM 是 GPL-2.0，因此 ADB 证书改用 Bouncy Castle 生成。

### 补丁引擎（`:engine`）

| 组件 | 坐标 | 许可证 | 用途 |
|---|---|---|---|
| smali / baksmali / dexlib2 / smali-util | `com.android.tools.smali:smali`、`smali-baksmali`、`smali-dexlib2`、`smali-util` 3.0.10 | BSD-3-Clause | dex 反汇编与汇编 |
| ARSCLib | `io.github.reandroid:ARSCLib` 1.4.0 | Apache-2.0 | 二进制 AndroidManifest.xml 与 resources.arsc |
| apksig | `com.android.tools.build:apksig` 9.3.1 | Apache-2.0 | APK 签名与签名校验 |
| Kotlin 标准库 | `org.jetbrains.kotlin:kotlin-stdlib`、`org.jetbrains:annotations` | Apache-2.0 | 语言运行时 |
| Guava（Android 版）及其支持产物 | `com.google.guava:guava` 31.1-android、`failureaccess`、`listenablefuture`；`com.google.errorprone:error_prone_annotations`、`com.google.j2objc:j2objc-annotations` | Apache-2.0 | dexlib2 的传递依赖 |
| Checker Framework annotations | `org.checkerframework:checker-qual` | MIT | Guava 的传递依赖 |
| JSR-305 | `com.google.code.findbugs:jsr305` | BSD-3-Clause | dexlib2 的传递依赖 |
| JCommander | `org.jcommander:jcommander` | Apache-2.0 | smali 的传递依赖 |
| ANTLR 3 runtime、工具以及 ST4 / StringTemplate 3、ANTLR 2 | `org.antlr:antlr-runtime`、`antlr`、`ST4`、`stringtemplate`；`antlr:antlr` | BSD-3-Clause（ANTLR 2：BSD 风格，公有领域） | smali 汇编器的传递依赖 |
| Framework 资源 id | `engine/src/main/resources/io/openshm/patcher/engine/framework-ids.txt` | Apache-2.0（AOSP） | `android:` 属性与样式 id；由 `engine/tools/GenFrameworkIds.java` 从公开的 Android SDK `android.jar` 生成的纯 `name=id` 数据（未复制任何 SDK 代码） |

许可证信息抄录自锁定版本的已发布元数据；版本变更时请重新核对确切文本。本仓库不提交任何 jar。

## 仅构建与测试使用（从不进入应用）

| 组件 | 坐标 | 许可证 |
|---|---|---|
| Compose Driver（带 HTTP API 的无头 Compose 渲染器；`tools/compose-driver`，仅测试类路径） | `io.github.jdemeulenaere:compose-driver` 0.5.0 | Apache-2.0（来自产物 POM） |
| Robolectric（运行 Compose Driver 服务器和任何 Android 单元测试） | `org.robolectric:robolectric` | MIT（来自产物 POM） |
| AndroidX Test JUnit 扩展与 runner（`:adb` 的设备上测试） | `androidx.test.ext:junit`、`androidx.test:runner` | Apache-2.0 |
| Compose UI Test manifest（仅限启用了 driver 的 debug 构建） | `androidx.compose.ui:ui-test-manifest` | Apache-2.0 |
| Compose tooling 与 tooling-preview（`@Preview`，仅 debug 构建） | `androidx.compose.ui:ui-tooling`、`ui-tooling-preview` | Apache-2.0 |
| JUnit 4、kotlinx-coroutines-test | `junit:junit`、`org.jetbrains.kotlinx:kotlinx-coroutines-test` | EPL-1.0、Apache-2.0 |
| Android SDK build-tools（`d8`、`aapt2`）和平台 `android.jar`（用于在 `app/own-code.gradle.kts` 中构建自有代码资源；仅在构建时运行，从不随包分发；`PLATFORM_API` / `BUILD_TOOLS_VERSION`，默认 36 / 36.0.0） | Android SDK `build-tools;36.0.0`、`platforms;android-36` | Apache-2.0（build-tools、`d8`）；Android SDK 许可条款（平台） |
