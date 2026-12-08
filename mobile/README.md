# mobile

Flutter 手机客户端（仅发布 Android APK，不含任何支付代码）。设计见 [docs/implementation.md](../docs/implementation.md) 第 6 节。

当前只有框架；mDNS 发现插件、网络请求库、状态管理库按 3.2 约定在阶段 1 开工时选定并引入。

## 模块

| 目录 | 职责 | 文档 |
| --- | --- | --- |
| `lib/models/` | 电视状态、规则、历史、设备条目、账号模型 | 4.5、6.2 |
| `lib/api/` | 电视接口层（封装 4.4 全部接口，对上层隐藏通道差异） | 4.4、6.1 |
| `lib/channel/` | 局域网通道、外网通道、通道自动选择 | 6.1、6.3 |
| `lib/discovery/` | 局域网 mDNS 发现（`_tvremotelock._tcp`） | 4.3、6.1 |
| `lib/storage/` | 电视列表与局域网令牌存储 | 6.2 |
| `lib/account/` | 账号与订阅状态、打开服务端订阅页 | 6.1、6.4 |
| `lib/pages/` | 电视列表、添加、PIN 登录、状态、规则、历史、电视设置、账号 | 6.5 |

## 运行与检查

```
flutter pub get
flutter analyze
flutter test
```
