# LibreWrist

> **中文翻译版** · 本文是 [LibreStatic/LibreWrist](https://github.com/LibreStatic/LibreWrist) 的 README 中文翻译，对应上游 commit 见仓库每次同步提交。本仓库代码与上游完全一致（MIT），只额外添加了中文译文（本文件，以及 `docs/` 等目录下的 `*.zh-CN.md`）和 [MIRROR.md](MIRROR.md)。译文若有偏差，以 [英文原文](README.md) 为准。

> LibreWrist 原名 OpenSHM（部分标识符至今仍沿用这个名字，例如 `io.openshm` 这个包名）。

让 Galaxy Watch 与**非三星** Android 手机之间实现个人级的互通。有了它，三星健康监测（Samsung Health Monitor，简称 SHM）应用就能在手表上测量心电图（ECG）、血压、不规则心律通知（IHRN）和睡眠呼吸暂停，并与手机同步。它还包含我们自己写的桥接程序，用来转发闹钟、通知和通话。

本仓库**不包含任何厂商代码，也不包含 APK**。这里只有：

- 以「锚定在官方 APK 上的模式」形式写成的补丁；
- 我们自己的代码；
- 用来从官方 APK 重新构建全部产物的工具——官方 APK 由每位用户自行获取。

最终生成的 APK 用用户自己的密钥签名，仅供个人使用，不对外分发。

> [!CAUTION]
> **LibreWrist 只是一个概念验证，它的健康读数未经验证。** 手表不允许修改过的三星应用使用三星自己的传感器通道，因此 LibreWrist 用自己的代码来喂数据，结果可能与未经修改的三星方案不同。它没有经过任何临床验证。目前只有 ECG 与未修改的应用做过对比：在一台与 Galaxy S24 Ultra 配对的 Galaxy Watch5 Pro 上，两者给出的分类和心率一致（[详情](docs/ecg-calibration.zh-CN.md) 第 5b 节）；血压和血氧尚未做对比。请勿用它做医疗决策。本软件按「现状」提供，不附带任何担保（见[许可证](LICENSE)）。

> [!WARNING]
> **本项目通过逆向工程实现，所以某些细节可能是推断错的。** 补丁、[健康追踪协议](docs/health-tracking-protocol.zh-CN.md)，以及各传感器适配器的格式与校准（[ECG](docs/ecg-calibration.zh-CN.md)、[血压](docs/bp-calibration.zh-CN.md)、[血氧](docs/spo2-calibration.zh-CN.md)、[IHRN](docs/ihrn-adapter.zh-CN.md)）都是从官方应用和固件中推导出来的，而不是来自厂商文档。这些适配器自行完成滤波、佩戴检测、质量检查和血氧估算，因此一个错误的假设就可能改变结果。如果发现异常，请[提交 issue](https://github.com/LibreStatic/LibreWrist/issues)。

> [!NOTE]
> **LibreWrist 不是 Dante 的 SHM MOD。** SHM MOD 保留三星自己的传感器和适配器原样不动；LibreWrist 则把它们替换成自己的实现，因此算法和结果都不同。LibreWrist 在 **One UI 8 Watch（Wear OS 6，Android 16 / API 36）** 上验证通过；更早的版本未经测试。

| 测试环境 | 版本 |
|---|---|
| 手表 | Galaxy Watch5 Pro（SM-R920），One UI 8 Watch，固件 `R920XXS2DZG3`（安全补丁 2026-08-05） |
| 手表上的 Health Platform | 1.7.00.05 |
| 三星健康监测（Samsung Health Monitor） | 1.5.2.009（手表），1.5.3.011（手机） |
| 三星健康（构建为 Samsung Health+，可选） | 7.2.0.041（手机） |
| 手机 | Motorola razr fold（非三星） |

补丁器能识别所有 Galaxy Watch 系列的 watch plugin，并附带一个修复：解决 Galaxy Watch8 上手表版 SHM 一打开就关闭的问题。补丁器界面提供英文和另外 18 种语言，桥接程序的文案与来电提示一样，覆盖同样的 88 种语言。

## 目录

- [快速上手视频](#快速上手视频)
- [入门：补丁器应用](#入门补丁器应用)
- [操作流程](#操作流程)
  - [1. 欢迎](#1-欢迎)
  - [2. 选择手表](#2-选择手表)
  - [3. 用 Galaxy Wearable 配对手表](#3-用-galaxy-wearable-配对手表)
  - [4. 通过 Wi-Fi 连接手表](#4-通过-wi-fi-连接手表)
  - [5. 准备官方应用](#5-准备官方应用)
  - [6. 检查补丁并构建](#6-检查补丁并构建)
  - [7. 在手机上安装](#7-在手机上安装)
  - [8. 在手表上安装](#8-在手表上安装)
  - [9. 自检](#9-自检)
  - [10. 主页](#10-主页)
  - [可选应用](#可选应用)
  - [完成之后会是什么样](#完成之后会是什么样)
  - [如何确认它能用](#如何确认它能用)
- [已知问题](#已知问题)
- [工作原理](#工作原理)
- [仓库结构](#仓库结构)
- [在 PC 上构建](#在-pc-上构建)
  - [构建补丁器应用](#构建补丁器应用)
- [测试](#测试)
- [范围](#范围)
- [许可证](#许可证)

## 快速上手视频

比起读文档，你更愿意看视频？这段 90 秒的视频逐步演示了整个安装过程。画面使用的是示例数据。点击可打开全画质的 MP4。

[![LibreWrist 快速上手](docs/media/quick-start.gif)](docs/media/quick-start.mp4)

[↑ 返回目录](#目录)

## 入门：补丁器应用

最省事的方式是用 **LibreWrist**（`patcher-app/`）。这个 Android 应用在手机上就能完成全部工作，不需要 PC。从 [Releases](https://github.com/LibreStatic/LibreWrist/releases) 页面下载最新 APK，装到手机上即可。

每个发布版还附带 `openshm-patcher-noguide-<version>-r<build>.apk`：同样的应用，但没有交互式引导（Tic），因此不声明无障碍服务。在 Play Protect 会拦截「声明无障碍服务」的应用的手机上，请用这个版本。它作为独立应用安装（包名 `io.openshm.patcher.noguide`），不会升级常规版本，并从自己的文件自我更新。

应用会带你走完以下步骤：

1. **配对**：先用原版 Galaxy Wearable 配对，再与手表做一次无线调试（ADB）配对。
2. **输入**：获取官方 APK（可从 APKMirror、本地文件，或从你自己的手表 / 手机中提取）。每个文件都会与目录中的哈希值校验。
3. **构建**：用一把在**你手机上生成、且始终留在你手机上**的密钥，对最多六个 APK 打补丁、签名并校验（三星健康监测和 Samsung Health+ 是可选的）：
   - 手机版和手表版的 SHM；
   - 手机桥和手表桥；
   - 闹钟应用的分支版；
   - **Samsung Health+**，可选，默认开启（见下文）。
4. **在手机上安装**：安装应用并授予权限。
5. **在手表上安装**：通过 Wi-Fi 安装应用、授予权限、打开 Health Platform 开发者模式，并关闭原版手表 SHM。不会卸载任何东西。
6. **自检**：自动检查，然后就你在设备上看到的情况回答几个问题。

补丁来自一个**已签名的目录**（`catalogue/`），应用可以从本仓库更新它。该目录只是数据：应用会校验它的 ECDSA 签名，绝不会执行其中的代码。

首次构建后，请从应用中导出签名密钥（导出和导入表单以对话框形式打开；首次构建后应用也会自动提供备份）。应用还会在你的 Google 账号中保存一份副本（Google Play 服务的 Block Store，手机设置了锁屏时为端到端加密），并在手机上没有密钥时（例如重装之后）自动恢复。要在升级已安装应用时不丢数据，必须使用**同一把密钥和同一个包前缀**。

[↑ 返回目录](#目录)

## 操作流程

本节从第一个界面讲到最后一个界面，逐步展示补丁器。截图来自一台**使用虚构数据**的模拟器：其中的地址、版本、大小和包前缀都是示例，你的屏幕会显示你自己的值。

### 1. 欢迎

打开 LibreWrist。**我的设备上会发生哪些变化？** 会列出将安装到手机和手表上的每个应用，以及每个应用被允许做什么。点**开始使用**。

<p>
  <img src="docs/images/walkthrough/01-welcome.png" width="260" alt="欢迎界面">
  <img src="docs/images/walkthrough/02-what-will-change.png" width="260" alt="「会发生哪些变化」面板">
</p>

### 2. 选择手表

选择你手表的 Wear OS 版本。如果手表已经可连接，补丁器会替你检查版本。这一步决定你需要哪些官方应用：健康监测，以及在 Wear OS 5 或更新版本上还需要闹钟应用。

<img src="docs/images/walkthrough/03-watch-profile.png" width="260" alt="手表配置">

### 3. 用 Galaxy Wearable 配对手表

照常规方式用 Galaxy Wearable 和 Play 商店里的 watch plugin 配对手表。三项检查全部打勾后才能继续。如果配对失败，**配对有困难？** 里列出了已知的解决办法。

<img src="docs/images/walkthrough/04-wearable-pairing.png" width="260" alt="Galaxy Wearable 配对">

### 4. 通过 Wi-Fi 连接手表

补丁器通过无线调试往手表上装应用。先把手机和手表接到同一个 Wi-Fi 网络，然后照屏幕引导操作：

1. 在手表上打开**设置 → 关于手表 → 软件信息**。
2. 连续点**软件版本**，直到开发者模式开启。
3. 在**开发者选项**中打开**无线调试**，允许它，然后选择**配对新手表**。

补丁器会自己在网络上找到手表。输入手表上显示的 6 位验证码，点**配对**。

<p>
  <img src="docs/images/walkthrough/05-watch-adb-pairing.png" width="260" alt="连接手表">
  <img src="docs/images/walkthrough/06-wireless-debugging-guide.png" width="260" alt="无线调试引导">
  <img src="docs/images/walkthrough/08-pairing-code.png" width="260" alt="已输入配对码">
</p>

### 5. 准备官方应用

官方三星 APK 需要你自己获取，补丁器从不附带它们。对每个应用，你可以：

- 点**在 APKMirror 上打开**，一个引导式浏览器会告诉你该选哪个变体（选 APK 而不是 bundle，选 `nodpi`），并接管下载；
- 或者点该按钮旁边的菜单，选择一个你已有的文件，或从你自己的手表 / 手机中提取该应用。

每个文件都会与目录中的校验和比对。全部匹配后，继续按钮才会解锁。

<p>
  <img src="docs/images/walkthrough/09-official-apps.png" width="260" alt="官方应用">
  <img src="docs/images/walkthrough/10-guided-download.png" width="260" alt="引导式下载">
</p>

### 6. 检查补丁并构建

必需的补丁是锁定的，其余可以关闭。默认值就是推荐值。点**构建**。构建在后台带通知运行，因此你可以离开应用。构建完成后，每个选中的应用都已用你自己的密钥打好补丁并签名。应用随后会提示备份这把密钥：**请务必去做**，因为将来的更新需要它。Google Play 服务可用时，还会往你的 Google 账号存一份副本。

之后的构建只会重新给那些输入或补丁发生变化的应用打补丁。其余应用会被复用，**已构建并签名** 会把它们标记为*未变化*。

<p>
  <img src="docs/images/walkthrough/11-patches.png" width="260" alt="补丁">
  <img src="docs/images/walkthrough/12-building.png" width="260" alt="构建中">
  <img src="docs/images/walkthrough/13-built.png" width="260" alt="已构建并签名">
</p>

### 7. 在手机上安装

点**开始安装**，并确认每一个 Android 安装提示。补丁器随后会检查每个应用所需的权限。缺少的权限旁边有**打开设置**按钮，由你自己去打开。

打开一次打过补丁的三星健康监测，完成它的设置流程。

<p>
  <img src="docs/images/walkthrough/14-install-phone.png" width="260" alt="在手机上安装">
  <img src="docs/images/walkthrough/15-phone-access.png" width="260" alt="手机权限">
</p>

#### 简单方式：让补丁器授予全部权限（在本机开启无线调试）

有些权限在设置里很难找，而在 Android 13 或更新版本上，其中一些会被当作*受限设置*而拦截。补丁器可以替你把这些权限全部打开。为此，它会通过 Android 自带的开发者功能——无线调试——连接到**这台手机本身**。

这听起来很技术，但其实只是一次性的几步点击设置。开始前请先把整份清单读一遍，因为你要在补丁器、设置和通知栏之间来回切换。

> 这需要 Wi-Fi：任何网络都行，哪怕没有外网。移动数据不够用。这里不会改动你的任何数据，完成后你可以把无线调试和开发者选项再关掉。

**步骤 A：在补丁器里点击按钮。** 向下滚动到**一次性授予全部权限**，点**通过无线调试授予全部权限**。卡片上会显示接下来的步骤。补丁器会在后台持续等待，并替你打开开发者选项。如果开发者选项还没开，请先做步骤 B。

<img src="docs/images/walkthrough/14a-phone-adb-offer.png" width="260" alt="通过无线调试授予全部权限">

**步骤 B：打开开发者选项**（只需第一次）。

1. 打开**设置 → 关于手机**。有些手机上它在*设置 → 系统 → 关于手机*下面。
2. 滚到底部，连续点七次**版本号**。有些手机上版本号在*软件信息*里。
3. 点几下之后 Android 会开始倒数（*“你距离成为开发者还差 1 步”*）。如果你设置了锁屏，最后它会要求输入 PIN 码。然后会提示*“你现在是开发者了！”*。

<p>
  <img src="docs/images/walkthrough/14b-phone-build-number.png" width="260" alt="关于手机里的版本号">
  <img src="docs/images/walkthrough/14c-phone-developer-toast.png" width="260" alt="开发者倒数提示">
</p>

**步骤 C：打开无线调试。**

1. 进入**设置 → 系统 → 开发者选项**。补丁器通常会自动帮你打开，并滚动到正确的位置。
2. 在*调试*区域找到**无线调试**，点它的**名称**（而不只是开关），打开它的页面。
3. 打开**使用无线调试**。Android 会问*“允许在此网络上进行无线调试吗？”*：点**允许**。

<p>
  <img src="docs/images/walkthrough/14d-phone-developer-options.png" width="260" alt="开发者选项">
  <img src="docs/images/walkthrough/14e-phone-allow-network.png" width="260" alt="允许在此网络上进行无线调试">
</p>

**步骤 D：获取配对码。** 在无线调试页面点**使用配对码配对设备**。Android 会显示一个六位的 **Wi-Fi 配对码**。请让这个窗口保持打开：关掉它，配对码就失效了。

<p>
  <img src="docs/images/walkthrough/14f-phone-wireless-debugging.png" width="260" alt="无线调试页面">
  <img src="docs/images/walkthrough/14g-phone-pairing-code.png" width="260" alt="Wi-Fi 配对码">
</p>

**步骤 E：把配对码交给补丁器。** 不要关掉配对码窗口：

1. 从屏幕顶部向下滑，打开通知栏。
2. 找到 LibreWrist 的**输入配对码**通知，点**输入配对码**。
3. 输入配对码窗口上显示的六位数字，点发送箭头。

你也可以回到补丁器里输入，但用通知更方便，因为它能让配对码窗口留在屏幕上。

<p>
  <img src="docs/images/walkthrough/14h-phone-notification.png" width="260" alt="「输入配对码」通知">
  <img src="docs/images/walkthrough/14i-phone-notification-code.png" width="260" alt="在通知中输入配对码">
</p>

**步骤 F：完成。** 配对码窗口会自动关闭。补丁器连接成功，并打开所有缺失的权限。回到补丁器：它会显示**全部就绪**，权限列表变绿。*LibreWrist* 现在会出现在无线调试的**已配对设备**下。配对会被记住，所以下次只要无线调试开着，补丁器就能直接重连，不用再输配对码。

<img src="docs/images/walkthrough/14j-phone-adb-done.png" width="260" alt="配对完成">

**如果出了问题：**

- *通知始终不提示输入配对码*：检查无线调试是否已打开、手机是否连着 Wi-Fi。也检查一下 LibreWrist 的通知权限是否已允许。
- *提示「配对码错误」*：窗口一关配对码就失效。重新点**使用配对码配对设备**，用新的配对码。
- *无线调试自己关掉了*：切换 Wi-Fi 网络时 Android 会把它关掉。重新打开即可，不需要新的配对码。

### 8. 在手表上安装

手表应用按顺序通过 Wi-Fi 安装：健康监测、桥接、手机闹钟。它们的权限会自动授予。然后：

- **Health Platform 开发者模式**：点**替我打开**，并保持手表解锁且在附近；或者照屏幕所示手动操作。没有它，手表就不会用打过补丁的应用做 ECG 测量。
- **旧版本副本**：由更早的包前缀留下的手表桥和闹钟副本会先被删除，因为它们会和当前桥争抢连接。手机安装步骤也会对手机桥、以及由更早前缀留下的 Samsung Health+ 副本做同样处理（它们是当前版本的重复副本，Android 会要求你确认每次卸载）。原版三星健康永远不会被动到。
- **手机桥连接**：手表上会把桥注册为手机的配套应用，因此它无需常驻通知也能保持连接。
- **关闭原版应用**：原版健康监测会被禁用而不是卸载，这样它就不会和打过补丁的版本争抢传感器。已经关闭的应用会被标记为完成。

<p>
  <img src="docs/images/walkthrough/16-install-watch.png" width="260" alt="在手表上安装">
  <img src="docs/images/walkthrough/17-developer-mode.png" width="260" alt="Health Platform 开发者模式">
  <img src="docs/images/walkthrough/18-disable-stock.png" width="260" alt="关闭原版应用">
</p>

### 9. 自检

补丁器会做这些检查：

- 确认两台设备上安装了什么、用的是哪个签名；
- 确认权限已授予；
- 检查两台设备上都没有遗留更早包前缀的我们的应用副本；
- 检查手机与手表之间的桥接链接是否连通。

然后它会就你在设备上看到的情况问你几个问题。所有检查都通过，就完成了。**分享报告**会生成一份只包含版本和结果的报告，出问题时有帮助。

<p>
  <img src="docs/images/walkthrough/19-self-test.png" width="260" alt="自检">
  <img src="docs/images/walkthrough/20-all-set.png" width="260" alt="全部就绪">
</p>

### 10. 主页

此后应用会打开在**主页**。它会显示：

- 最近一次测试的状态，以及**重新测试**；
- 你构建过的应用；
- 当更新的目录支持更新的官方应用时，显示更新卡片。

每个应用行有两个按钮：

- **重新构建**（*修改补丁并重新构建*）会打开补丁界面并聚焦到该应用，然后运行一次普通构建。没有变化的应用会被复用，安装步骤只覆盖重新构建过的应用。
- **恢复**只移除该应用。对手表版健康监测，它还会把原版应用重新打开，并重置补丁器改过的手表设置。

主页菜单里的**恢复手表**只撤销手表那一侧。被恢复的应用会从主页消失，直到你再次安装它。

<img src="docs/images/walkthrough/21-home.png" width="260" alt="主页">

#### 补丁器自身的更新

补丁器的发布版在启动时会去 GitHub 查找更新的正式版，之后大约每 12 小时在后台查一次。发现新版本时，应用会弹出更新对话框（如果后台检查先发现，还会发通知）；点**更新**会下载 APK，用发布页的 `SHA256SUMS` 校验它的 SHA-256，确认它是用同一把密钥签名的本应用，然后请 Android 安装它。更新时应用会关闭；之后重新打开即可。只有用同一把密钥签名的正式发布版才能更新本应用。没有交互引导的版本会在同一个发布里找它自己的 `openshm-patcher-noguide-…` 文件。

对 GitHub 的查询最多每小时一次；两次之间，应用每次打开时会展示上次找到的构建。**稍后**会在下次打开时再次显示；勾选**不再显示此版本**会隐藏该构建（对话框和通知都隐藏），直到出现更新的版本。**立即检查**则总是会显示它。

要关掉它，打开**设置**（首屏的齿轮，或主页菜单），关掉**自动检查更新**；这样启动检查和后台检查都会停止。同一屏幕里的**立即检查**仍然可用。没有更新仓库的本地构建从不检查更新。

#### 设备日志

当已配对的手表能通过 ADB 应答时，欢迎页和「全部就绪」页会显示**查看设备日志**链接。它会流式读取手表的 logcat，以及手机（经由手机自己的无线调试）的 logcat，并过滤出打过补丁的应用以及提到它们的系统日志行。一个前台服务会在后台持续采集，**导出**会把两份日志写进一个 `.txt` 文件，方便写 bug 报告。每个标签页会显示其设备是否已连接；点损坏的链接图标可以查看帮助，设备重新出现在网络上后它会自行重连。

#### 撤销所有更改

欢迎页、全部就绪页和主页菜单里都有**撤销所有更改**。它会查找两台设备上的每一个 LibreWrist 应用（当前包前缀下的，以及它能找到的任何更早前缀下的），并且只对实际存在的东西动手：

- 在手表上，移除桥的配套关联、卸载我们的应用、如果原版健康监测曾被禁用就重新打开它，并在 `doze_always_on` 读到 0 时把它恢复为 1；
- 在手机上，卸载我们的应用（Android 会要求你逐个确认）。

系统应用永远不会被动到，某一步失败也不会中止其余步骤。无法连接的手表可以重试或跳过，此时结果会被标记为部分完成。完整回滚之后，包前缀会解锁，已保存的构建会被清空。最后一步会询问是否卸载 LibreWrist Patcher 本身。

### 可选应用

目录里声明了这些应用（`catalogue/catalogue.json` 中的 `apps`，附带各自的文案和图标），所以下面的清单以它为准。在**官方应用**步骤中，每个可选应用都有自己的开关，默认全部开启（opt-out，即默认选中、可自行关闭）：

- **三星健康监测**（手机版和手表版共用一个开关）；
- **桥接**（我们的手机和手表应用，负责把通知、通话和闹钟送到手表，共用一个开关）；
- **手表上的手机闹钟**（在 Wear OS 5 及更新版本上，即手机闹钟的分支版）。它依赖桥接：关掉桥接它也会关掉，打开它也会把桥接打开；
- **Samsung Health+**（见下文）。

关掉健康监测后，Health Platform 开发者模式和原版应用的步骤会被跳过，因为它们只对它有意义。

#### Samsung Health+

三星健康的开关会把**三星健康**作为额外的输入。补丁器会把它构建为 **Samsung Health+**：重命名为 `<prefix>.shealth` 并用你的密钥签名，因此它会装在 Play 商店版三星健康的**旁边**，而不是替换它。

- 手表只信任三星签名的手机应用，所以**原版应用保留**，继续与手表同步并上传到三星云。
- Samsung Health+ 登录同一个三星账号，下载历史数据，并解锁在非三星手机上被隐藏的手机端功能（例如「能量分数」磁贴）。
- **打开它的健康数据同意开关。** 三星按应用分别记录健康数据同意，所以 Samsung Health+ 不会继承原版应用里给过的同意。在 Samsung Health+ 里打开**设置 → 隐私 → 同意处理健康和健身数据**之前，它永远不会与三星云同步：**设置 → 与三星账号同步** 会显示「无同步历史」，主页横幅也只会说数据已经好几天没同步了。如果你用周期追踪和用药功能，也请打开相应的同意。
- **允许三星应用在后台启动。** 新数据经由云端到达 Samsung Health+：原版应用在几分钟内上传，随后服务器向 Samsung Health+ 推送同步请求，由它下载。这两步都需要允许应用后台启动。在小米手机（HyperOS/MIUI）上这项默认关闭，而且会自动恢复为关闭：在**安全 → 自启动**（HyperOS 3 上叫*后台自动启动*）里为三星健康、Samsung Health+、Galaxy Wearable、Galaxy Watch 插件、健康监测和 SHM Bridge 允许自启动，并把它们的省电策略设为*无限制*。这样，在 Galaxy Watch7 上走的步数大约一分钟后就能到达 Samsung Health+。
- 它从打过补丁的健康监测读取睡眠呼吸暂停状态和血压测量标志，因此「睡眠」下会出现呼吸暂停卡片。这只有在两个应用都用你的密钥签名时才成立。
- 它的补丁会出现在补丁步骤里。可选的补丁会增加一个启动器角标（SHM 也可用）和一个仅本地模式，后者默认关闭。

如果你不想要它，把开关关掉即可。在 PC 上，`scripts/build_shealth.sh` 能构建同样的目标。

### 完成之后会是什么样

- **在手表上**，打过补丁的三星健康监测会取代原版出现在应用列表里。它提供 ECG 和血压（包括血压校准）。不规则心律通知可以从手机应用里打开。
- **睡眠呼吸暂停**在所有国家都可用（它的补丁默认开启，可以在补丁步骤里一起关掉）。手机应用会显示**睡眠**标签页，呼吸暂停设置从那里开始；之后手表会在你睡觉时记录血氧水平。记录期间，红光和红外传感器 LED 会整夜亮着，因此耗电会增加。
- **在手机上**，三星健康监测会把手表识别为兼容设备。手表上的读数会出现在这里，并可以导出为 PDF。
- **桥接**把手机通知、来电（可在手表上接听或拒接）和手机闹钟通过蓝牙送到手表，全程不涉及三星手机。安装之后，补丁器会在手表的「配套设备管理器」里把手机与手表桥关联起来，于是链接能保持存活（在 Doze 和省电模式下也一样），**无需常驻通知**。没有这个关联时，它会退回到带「手机连接」通知的前台服务；该通知有自己独立的渠道，因此你可以把它藏起来而不影响闹钟或来电。
- **在手表上响起的手机闹钟**可以用双指捏合来稍后提醒或关闭，前提是手表的闹钟设置里打开了该快捷操作。
- 没有任何原版应用被卸载。Galaxy Wearable 照旧管理手表。

### 如何确认它能用

1. **ECG**：
   - 在手表上打开三星健康监测，选择 **ECG**，把手臂放在桌上，把指尖按在顶部按钮上 30 秒。
   - 手表会显示结果（例如*窦性心律*）。一分钟内，同一个读数会出现在手机的三星健康监测里。
2. **血压**：
   - 在手机应用里用袖带血压计开始校准，测三次。手表会完成校准。
   - 之后从手表测量。结果会像 ECG 一样同步到手机。
3. **睡眠呼吸暂停**：
   - 在手机应用里打开**睡眠**标签页，完成睡眠呼吸暂停设置。
   - 戴着手表睡觉。短于 1 小时的夜晚会被忽略，得出结果大约需要 3 小时。醒来之后，结果会出现在手机应用里。
4. **桥接**：
   - 给自己发条消息，或给手机打电话：通知或来电会显示在手表上。
   - 在手机上设一个几分钟后的闹钟：手表会响。手表戴在手腕上时，双指捏合可以稍后提醒或关闭它。
5. **如果有东西没到**，从主页运行**重新测试**并分享报告。大多数问题都是以下之一：
   - 手表上的 Health Platform 开发者模式被关掉了；
   - 缺少某个权限；
   - 手表与 Galaxy Wearable 断开了连接。

[↑ 返回目录](#目录)

## 已知问题

这些来自用户报告。每条都链接到对应的 GitHub issue，进展在那里跟踪。

:mag: 调查中 · :construction: 修复进行中 · :hourglass_flowing_sand: 已发布修复，等待用户确认

如果你也遇到同样问题，最有帮助的是设备日志：打开手机和手表的无线调试，打开补丁器，点欢迎页底部的**查看设备日志**，复现问题，然后点**导出 .txt**。把文件附到 issue 里。

- :construction: **Samsung Health+ 获取新数据非常慢，而且部分数据可能丢失**（[#9](https://github.com/LibreStatic/LibreWrist/issues/9)）
  - **原因：** Samsung Health+ 与手表之间没有直接链接。原版三星健康把手表数据上传到三星云，Samsung Health+ 再从那里下载。这个来回可能超过一天，而一次中途停止的同步、或与 Samsung Health+ 已有数据冲突的同步，都会丢失部分数据。
  - **状态：** 已确认。更可靠的同步正在开发中。
  - **临时办法：** 原版三星健康应用里有最新的数据。三星健康监测（ECG、血压、IHRN、睡眠呼吸暂停）不受影响，因为它直接从手表同步。
  - **注意：** 如果 Samsung Health+ 完全不同步（**设置 → 与三星账号同步** 显示「无同步历史」），说明它自己的健康数据同意是关着的，它会故意跳过每一次同步（日志里显示 `Withdrawn to shd`）。在 Samsung Health+ 里打开**设置 → 隐私 → 同意处理健康和健身数据**，然后点**同步**。在小米手机上，还要允许三星应用后台自启动（见 [Samsung Health+](#samsung-health)）。
- :mag: **手表上的三星健康监测有几个较小的问题**（[#13](https://github.com/LibreStatic/LibreWrist/issues/13)）
  - :hourglass_flowing_sand: **睡眠呼吸暂停追踪很耗电，而且醒来后传感器灯仍然亮着。** 从 0.10.4 起，夜间记录会让手表保持唤醒，而 0.10.9 和 0.10.10 又为每个传感器采样续期这个保持（耗电约三倍）。健康监测也不总能通知记录结束。0.10.11 不再在传感器送数据时让手表保持唤醒，0.10.12 会在健康监测读取当晚数据时结束记录（或在 12 小时后，或 10 分钟没有睡眠会话后）。请用 0.10.12 重新构建并安装手表版健康监测。仍需受影响用户反馈电量已恢复正常、夜晚仍能被计入。
  - :hourglass_flowing_sand: **手表上每天一条无法关闭的「健康监测」通知。** 这是睡眠呼吸暂停服务发出的。从 0.10.4 起，如果补丁器已授予电池优化豁免，它就不显示通知；否则显示低重要性的「睡眠呼吸暂停」通知。仍需受影响用户反馈该通知已消失。
  - :mag: **ECG 读数有时会失败。** 手指接触瞬间中断一次就会取消读数；0.10.0 会忽略这种短暂中断，但报告者仍偶尔遇到失败。失败读数的设备日志会有帮助。
  - :mag: **ECG 时显示的心率跳动很大。** 从 0.10.0 起，设备日志会记录 ECG 期间的心搏时序，因此可以追溯这些跳动。传感器脏了、湿了或有划痕也可能导致。
- :mag: **有些睡眠呼吸暂停的夜晚没有被计入**（[#26](https://github.com/LibreStatic/LibreWrist/issues/26)）
  - **原因（第一晚）：** 手表上的健康追踪服务整夜拒绝了记录，这种情况发生在 Health Platform 开发者模式关闭时。之后记录每 15 秒重试一次，但始终没有成功。从 0.10.14 起，重试间隔更长，并在设备日志里写一次原因。
  - **原因（第二晚）：** 记录在午夜之后无声停止（应用被关掉，或手表关机）。从 0.10.14 起，设备日志会记录应用上次是如何关闭的，以及每 15 分钟的电量，因此这样一晚的日志能看出原因。
  - **临时办法：** 保持 Health Platform 开发者模式开启（见安装步骤），并在睡觉前给手表充电。
- :mag: **Google Play Protect 拦截安装**（[#31](https://github.com/LibreStatic/LibreWrist/issues/31)）
  - :hourglass_flowing_sand: **以「此应用可能请求访问敏感数据」为由拦截。** 在部分国家，Play Protect 会拦截商店之外安装、且声明了无障碍服务的应用，而 LibreWrist 为可选的交互式引导声明了一个。已确认。从 0.11.1 起，每个发布版还附带 `openshm-patcher-noguide-….apk`，即同样的应用但没有引导、不声明无障碍服务。仍需受影响用户反馈它能装上。
  - :mag: **以「已拦截有害应用」为由拦截。** 从 0.10.10 起 Play Protect 会标记发布文件。已在干净设备上确认。该标记与已发布的文件有关，而不是应用在手机上做了什么，原因不明。无引导版本不能解决这个问题，目前也还不知道那个文件是否会被同样标记。
  - **临时办法：** 在开发者选项里关掉**通过 USB 验证应用**，然后从 PC 经 ADB 安装该 APK；其余一切仍保持 Play Protect 开启。
- :hourglass_flowing_sand: **在 Android 12 上构建停在「应用补丁」并报 `NoSuchMethodError: readNBytes`**（[#41](https://github.com/LibreStatic/LibreWrist/issues/41)）
  - **原因：** 补丁引擎调用了一个只在 Android 13 及更高版本才存在的 Java 方法，且只有 Samsung Health+ 的构建会走到那里。测试跑在 Android 13 及更新版本上，所以没有发现。已在一台 MIUI 13（Android 12）的小米手机上确认。
  - **状态：** 已在 0.11.7 修复，构建流程现在也会针对 Android 12 检查引擎。仍需受影响用户反馈构建可用。
  - **临时办法（0.11.7 之前）：** 不要包含 Samsung Health+；其余应用仍能构建。

[↑ 返回目录](#目录)

## 工作原理

1. 手表通过原版 Galaxy Wearable 流程与手机配对，这会在两者之间建立 GMS Data Layer。
2. 两个打过补丁的 SHM 应用共用一个包名（`com.samsung.android.shealthmonitors`）和一份签名证书。GMS 需要两者齐备才能在两个应用之间传递消息。
3. 在手表上，我们的 ECG、血压和血氧适配器替代了特权传感器。它们通过一个净室实现的客户端（[协议](docs/health-tracking-protocol.zh-CN.md)）与健康追踪服务通信，而该服务只在 Health Platform 开发者模式开启时才会接受它们。
4. 桥接通过 RFCOMM 直接与手表通信，手机 ⇄ 手表。

一切都在两台设备上运行。详细内容见 [docs/architecture.md](docs/architecture.zh-CN.md)。

[↑ 返回目录](#目录)

## 仓库结构

| 路径 | 说明 |
|---|---|
| `patcher-app/` | LibreWrist Android 应用，一个 Gradle 工程，含三个模块：`:engine`（纯 JVM 补丁引擎）、`:adb`（ADB 客户端）和 `:app`（Compose 界面）。第三方许可证见 [patcher-app/THIRD_PARTY.md](patcher-app/THIRD_PARTY.zh-CN.md)。 |
| `catalogue/` | 已签名的补丁目录。`catalogue.json` 以数据形式描述输入、配置档和模式；`catalogue.json.sig` 和 `catalogue.pub` 是它的签名和公钥。详见 [docs/patches.md](docs/patches.zh-CN.md)。 |
| `superpatcher/`、`scripts/superpatcher.py` | Python 补丁引擎。它解释的目录与应用解释的是同一份。 |
| `watch-mod/` | 注入手表版 SHM 的我们自己的代码：ECG、血压和血氧适配器、健康追踪客户端以及厂商覆盖。 |
| `shm-bridge/` | 我们自己的桥接应用（手机 ⇄ 手表，走直接 RFCOMM）以及手表闹钟应用的分支版。 |
| `scripts/` | PC 端构建（`build_all.sh`、`build_shm_*.sh`、`build_shealth.sh`、`fetch_deps.sh`）、目录工具（`catalogue.py`），以及 `scripts/lib/` 中的共享辅助脚本。 |
| `apks/` | PC 构建时官方输入 APK 的存放位置。它们不进版本控制；见 [apks/README.md](apks/README.zh-CN.md) 和 `apks/inputs.json`。 |
| `docs/` | [架构](docs/architecture.zh-CN.md)、[安装手册](docs/installation.zh-CN.md)、[补丁](docs/patches.zh-CN.md)、[健康追踪客户端](docs/health-sdk.zh-CN.md)与[协议](docs/health-tracking-protocol.zh-CN.md)、[血氧适配器](docs/spo2-adapter.zh-CN.md)、传感器数据手册（[ECG](docs/ecg-calibration.zh-CN.md)、[血压校准](docs/bp-calibration.zh-CN.md)、[血氧](docs/spo2-calibration.zh-CN.md)），以及关于三星健康的研究笔记（[手机侧调研](docs/samsung-health-survey.zh-CN.md)、[手表侧调研](docs/shealth-watch-survey.zh-CN.md)）。 |

[↑ 返回目录](#目录)

## 在 PC 上构建

原来的 shell 流水线仍然可用，它产出同样的五个 APK：

```bash
scripts/fetch_deps.sh                 # 把 apktool 下载到 third_party/
# 按 apks/SHA256SUMS 中列出的名字，把官方 APK 复制到 apks/
PKG_PREFIX=com.example scripts/build_all.sh
```

所有配置都在 [`config.env`](config.env) 中，并可通过环境变量覆盖：包前缀、SDK、密钥库和目录。我们的源码使用包占位符 `shminterop`，构建时会把它改写为选定的 `PKG_PREFIX`。用 ADB 手动安装、配对以及已知的坑，见 [docs/installation.md](docs/installation.zh-CN.md)。

### 构建补丁器应用

启动脚本 `patcher-app/gradlew` 是一个不含 jar 的脚本，因为仓库不携带任何 jar。请用 JDK 17 和 Android SDK 运行它：

```bash
JAVA_HOME=/path/to/jdk17 patcher-app/gradlew :engine:test :app:testDebugUnitTest :app:assembleDebug
```

构建会用 `OPENSHM_KEYS_DIR` 中的 `patcher.p12` 和 `patcher.pass` 签名（密钥别名 `PATCHER_KEY_ALIAS`，默认为 `patcher`）。没有它们时，构建会退回到 SDK 调试密钥。发布版由 `.github/workflows/patcher-release.yml` 构建，并用 LibreStatic 发布密钥签名。`-PnoGuide`（或 `PATCHER_NO_GUIDE=1`）构建不带交互式引导的版本（包名 `io.openshm.patcher.noguide`，不使用无障碍服务）；工作流会发布两者。

[↑ 返回目录](#目录)

## 测试

```bash
python3 -m unittest discover -s superpatcher -p 'test_*.py'
python3 -m unittest discover -s scripts -p 'test_*.py'
shm-bridge/watch/test/run-tests.sh
watch-mod/test/run-tests.sh
JAVA_HOME=/path/to/jdk17 patcher-app/gradlew :engine:test :app:testDebugUnitTest
```

[↑ 返回目录](#目录)

## 范围

有意放弃的部分：

- PC 中继或网关，已由原生 GMS 和直接 RFCOMM 取代；
- Galaxy Wearable 代理，它从未真正可用。

从来不需要：

- 恢复出厂设置；
- 一台三星手机。

[↑ 返回目录](#目录)

## 许可证

我们自己的代码以 [MIT 许可证](LICENSE) 发布。MIT 许可证不覆盖：

- 三星的应用以及由它们构建出的 APK，它们仍受其权利人条款约束；
- 补丁器应用中附带的第三方库，它们保留各自的许可证（见 [patcher-app/THIRD_PARTY.md](patcher-app/THIRD_PARTY.zh-CN.md)）。

这是一个独立项目，与三星或 Google 均无隶属关系。
