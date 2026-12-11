# tv

Android TV / Google TV 端（Kotlin，原生 View）。设计见 [docs/implementation.md](../docs/implementation.md) 第 5 节。

## 模块

| 包 | 职责 | 依赖 Android | 文档 |
| --- | --- | --- | --- |
| `engine` | 锁定引擎、规则与状态模型、跨天归档与到时提醒 | 否 | 5.2 |
| `command` | 指令处理层（实现 4.4 全部 10 个接口，传输无关） | 否 | 4.4、5.1 |
| `storage` | SharedPreferences 存储（规则与状态、鉴权、设备与中继） | 是 | 5.8 |
| `core` | 核心前台服务、计时器、开机接收器、无障碍自恢复 | 是 | 5.3、5.5 |
| `accessibility` | 无障碍服务、锁屏遮罩、到时提醒、按键拦截 | 是 | 5.4 |
| `lan` | NanoHTTPD 局域网接口服务、mDNS 广播与局域网 IP 获取 | 是 | 4.3、5.6 |
| `relay` | OkHttp WebSocket 中继客户端与协议编解码 | 是 | 4.7、5.7 |
| `ui` | 首次设置向导、首页、管理界面、PIN 输入弹窗 | 是 | 5.9 |

## 构建与测试

```bash
./gradlew testDebugUnitTest       # 单元测试（不依赖设备）
./gradlew lintDebug               # 静态检查
./gradlew assembleDebug           # 构建调试 APK
./gradlew assembleRelease         # 构建发布 APK（已启用 R8 混淆压缩）
```

## Release 签名配置

不要把任何私钥或 `.jks` 文件提交到仓库。构建正式签名 APK 时，提供以下任一种方式：

1. 在 `tv/keystore.properties`（已被 `.gitignore` 忽略）中填写：
   ```properties
   storeFile=/absolute/path/to/release.jks
   storePassword=...
   keyAlias=...
   keyPassword=...
   ```
2. 或通过环境变量传入：`TV_KEYSTORE_PATH`、`TV_KEYSTORE_PASSWORD`、`TV_KEY_ALIAS`、`TV_KEY_PASSWORD`。

未提供正式签名配置时，`assembleRelease` 会自动回退到 debug 签名以便验证构建流程。
