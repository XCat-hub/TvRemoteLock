# protocol

TV 端、手机客户端、服务端共同遵守的接口约定。三端语言不同，不共用类型代码：各自定义数据类型，并用本目录下的示例 JSON 做测试。

完整说明见 [docs/implementation.md](../docs/implementation.md) 第 4 节与第 7 节。

## 文件

| 路径 | 内容 |
| --- | --- |
| `tv-api.md` | 电视接口（4.4）：路径、方法、鉴权、请求与应答 |
| `relay.md` | 中继消息（4.7）：电视与服务端之间的 WebSocket 帧 |
| `server-api.md` | 服务端 HTTP 接口（7.3）：账号、设备绑定、中继入口 |
| `examples/tv/` | 电视接口的请求与应答示例 |
| `examples/relay/` | 中继消息示例 |

## 版本

当前 `protocolVersion` 为 1。只做增量修改：只加字段和接口，不改不删；三端都忽略不认识的字段。
