# 健康追踪客户端（手表 ECG）

> 中文翻译版 · 原文：[docs/health-sdk.md](health-sdk.md) · 随镜像同步更新，如有偏差以英文原文为准。

## 它是什么

手表上有一个*健康追踪服务*（`com.samsung.android.service.health`，即 "Health Platform"）。持有常规健康权限的普通应用可以向它申请 ECG 跟踪器。重新签名的 SHM 无法直接访问特权的 ECG 传感器路径（SSENSOR），因此打过补丁的手表应用把传感器类型 0x1b 路由到 `watch-mod/src/shminterop/ecg/EcgAdapter.java`，由它把该服务的 ECG 批次重新打包成 SHM 流水线所期望的原始 `SemEcgSensorEvent`（数据布局、基线滤波与排序约束见该类的注释）。

客户端是我们自己的代码，位于 `watch-mod/src/shminterop/hsdk/`，依据 [health-tracking-protocol.md](health-tracking-protocol.zh-CN.md) 中的接口规范编写。它使用原始 `IBinder.transact` 与 `Parcel`；没有厂商类，没有运行时 SDK，构建时无需导入任何东西。

## 客户端做什么

- `HealthClient`：绑定服务（隐式 action + package，`BIND_AUTO_CREATE`），把 `bindService == false`、`onNullBinding`、`onBindingDied` 以及 20 s 超时视为连接失败，用 `linkToDeath` 监视服务 binder，并上报服务丢失与重连。
- `EcgTracker`：在每次（重新）连接时检查能力列表中是否有 `ECG`（code 5），创建跟踪器（code 1）并注册自己的监听 binder（code 2）；停止时取消设置（code 3），然后解绑。
- `ServiceProtocol`：纯 Java 的请求编码与批次解析，位于 `WireReader`/`WireWriter` 之后（设备端实现为 `ParcelWire`），因此可被主机测试覆盖（`watch-mod/test/run-tests.sh`）。
- `EcgBatch`/`EcgSample`：导联脱落、序列与阈值只取自数据点下标 0；`-9999.0` mV 上报为 `NaN`（不可用）。
- `HealthError`：线路码 0 为 `PERMISSION_ERROR`，其他一律为 `SDK_POLICY_ERROR`。

2026-10-09 在一台 Galaxy Watch（SM-R920）上验证：跟踪器成功启用且没有 `SDK_POLICY_ERROR`，导联脱落由 SHM 流水线上报，一段完整 ECG 完成分类并同步到手机。尚未解决的问题列在协议文档中。

## 权限

对 ECG 跟踪器，服务强制要求 `android.permission.BODY_SENSORS`，或者当调用包在 SDK 36 设备上以 SDK 36 为目标时（SHM 手表应用即是如此），要求 `com.samsung.android.hardware.sensormanager.permission.READ_ADDITIONAL_HEALTH_DATA`。两者都是必须授予的运行时权限。缺少权限会上报为 `PERMISSION_ERROR`。

## Health Platform 开发者模式门槛

服务会针对调用包与签名证书检查一项由服务端下发的策略。重新签名的应用不匹配，因此除非开启 Health Platform 开发者模式，服务会上报 `SDK_POLICY_ERROR`。该设置会在每次注册时读取（无需重启），在手表上通过连续点击 Health Platform 设置页的某个元素 10 次来切换（每次点击需在前一次点击后 10 秒内），而客户端除了通过 `SDK_POLICY_ERROR` 是否缺失来判断之外，无法观测它。见协议文档第 8 节。这是手表上的手动步骤。

一切都发生在手机与手表之间；不涉及 PC。
