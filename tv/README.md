# tv

Android TV / Google TV 端（Kotlin，原生 View）。设计见 [docs/implementation.md](../docs/implementation.md) 第 5 节。

当前只有框架，细节按第 9 节分阶段实现。

## 模块

| 包 | 职责 | 依赖 Android | 文档 |
| --- | --- | --- | --- |
| `engine` | 锁定引擎、规则与状态模型 | 否 | 5.2 |
| `command` | 指令处理层（实现 4.4 全部接口，传输无关） | 否 | 4.4、5.1 |
| `storage` | SharedPreferences 存储（规则与状态、鉴权、设备与中继） | 是 | 5.8 |
| `core` | 核心前台服务、计时器、开机接收器 | 是 | 5.3、5.5 |
| `accessibility` | 无障碍服务、锁屏遮罩、到时提醒、按键拦截 | 是 | 5.4 |
| `lan` | NanoHTTPD 局域网接口服务、mDNS 广播 | 是 | 4.3、5.6 |
| `relay` | OkHttp WebSocket 中继客户端 | 是 | 4.7、5.7 |
| `ui` | 首次设置向导、首页、管理界面、PIN 输入 | 是 | 5.9 |

## 构建与测试

```
./gradlew testDebugUnitTest   # 单元测试（不依赖设备）
./gradlew assembleDebug       # 构建调试 APK
```
