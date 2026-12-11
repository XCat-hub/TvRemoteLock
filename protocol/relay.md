# 中继消息

完整说明见 [docs/implementation.md](../docs/implementation.md) 4.7 节。

WebSocket 路径 `/ws/device`，JSON 文本帧，每帧一个对象，用 `type` 区分。
心跳：WebSocket ping/pong，电视每 30 秒发送一次 ping，服务端 90 秒未收到消息或 ping/pong 即断开。

## 消息类型

| type | 方向 | 字段 | 示例 |
| --- | --- | --- | --- |
| `hello` | 电视 → 服务端 | `deviceId`, `secret`, `appVersion`, `protocolVersion`, 可选 `deviceName` | `examples/relay/hello.json` |
| `hello_ok` | 服务端 → 电视 | `bound`, `accountMask` (string \| null), `serverTimeMs` | `examples/relay/hello-ok.json` |
| `hello_error` | 服务端 → 电视 | `reason` | `examples/relay/hello-error.json` |
| `request` | 服务端 → 电视 | `id`, `method`, `path`, `query` (Record<string,string>), `body` (object \| null) | `examples/relay/request.json` |
| `response` | 电视 → 服务端 | `id`, `status`, `body` | `examples/relay/response.json` |
| `status` | 电视 → 服务端 | `status`（同 `GET /status` 应答） | `examples/relay/status.json` |
| `get_bind_code` | 电视 → 服务端 | 无其他字段 | `examples/relay/get-bind-code.json` |
| `bind_code` | 服务端 → 电视 | `code`（6 位数字）, `expiresAt`（毫秒时间戳） | `examples/relay/bind-code.json` |
| `bound` | 服务端 → 电视 | `accountMask` | `examples/relay/bound.json` |
| `unbound` | 服务端 → 电视 | 无其他字段 | `examples/relay/unbound.json` |
