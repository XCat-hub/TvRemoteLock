# mobile

Flutter Android 手机客户端（仅发布 Android APK，不含任何支付代码、不展示订阅价格）。设计见 [docs/implementation.md](../docs/implementation.md) 第 6 节。

## 依赖选型

- `http`: JSON HTTP 请求（局域网直连与外网中继/账号接口）
- `flutter_secure_storage`: 系统安全存储（局域网令牌 `lan_token_<deviceId>`、账号会话令牌）
- `shared_preferences`: 本地轻量存储（电视列表、服务端地址配置、界面语言偏好）
- `multicast_dns` + Android 原生 `NsdManager` / `WifiManager.MulticastLock`（`MainActivity.kt`）：局域网 `_tvremotelock._tcp` mDNS 发现，兼顾 Android 原生可靠性与跨平台优雅降级
- `url_launcher`: 通过系统浏览器（`LaunchMode.externalApplication`）打开一次性订阅页链接
- `flutter_localizations`: 英文（默认）与简体中文多语言支持

## 模块

| 目录 | 职责 | 文档 |
| --- | --- | --- |
| `lib/models/` | 电视信息、状态、规则、历史、设备条目、账号与异常模型（忽略未知字段） | 4.5、4.8、6.2 |
| `lib/api/` | 电视接口层（封装 4.4 全部 10 个接口，对上层隐藏通道差异） | 4.4、6.1 |
| `lib/channel/` | 局域网通道、外网通道、通道自动选择（LAN 1.5s 探测 → Remote → Unreachable） | 6.1、6.3 |
| `lib/discovery/` | 局域网 mDNS 发现（`_tvremotelock._tcp`） | 4.3、6.1 |
| `lib/storage/` | 电视列表、局域网令牌、会话令牌、服务端地址存储与服务端设备合并 | 6.2 |
| `lib/account/` | 账号注册/登录/退出/删除、设备绑定/解绑、订阅状态与一次性订阅页跳转 | 6.1、6.4 |
| `lib/state/` | `AppController` 全局状态、生命周期通道重选与浏览器返回订阅自动重试 | 6.3、6.4 |
| `lib/l10n/` | 英文（默认）与简体中文本地化及全错误码映射 | 4.1、6.5 |
| `lib/pages/` | 电视列表、添加、PIN 登录、状态、规则、历史、电视设置、账号（共 8 页） | 6.5、6.6、6.7 |

## 运行与检查

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
flutter build apk --release
```

## Release 签名配置

`android/app/build.gradle.kts` 支持两种 release 签名配置方式（未提供时自动回退 debug 签名以便本地构建验证）：

1. 在 `mobile/android/key.properties` 中配置：
   ```properties
   storeFile=/path/to/release.jks
   storePassword=...
   keyAlias=...
   keyPassword=...
   ```
2. 或通过环境变量提供：`RELEASE_STORE_FILE`、`RELEASE_STORE_PASSWORD`、`RELEASE_KEY_ALIAS`、`RELEASE_KEY_PASSWORD`。
