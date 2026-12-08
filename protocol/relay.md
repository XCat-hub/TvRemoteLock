# 中继消息

> 框架。字段细节待阶段 2 补齐，以 docs/implementation.md 4.7 为准。

WebSocket 路径 `/ws/device`，JSON 文本帧，每帧一个对象，用 `type` 区分。

| type | 方向 | 示例 |
| --- | --- | --- |
| `hello` | 电视 → 服务端 | `examples/relay/hello.json` |
| `hello_ok` | 服务端 → 电视 | TODO |
| `hello_error` | 服务端 → 电视 | TODO |
| `request` | 服务端 → 电视 | `examples/relay/request.json` |
| `response` | 电视 → 服务端 | `examples/relay/response.json` |
| `status` | 电视 → 服务端 | TODO |
| `get_bind_code` | 电视 → 服务端 | TODO |
| `bind_code` | 服务端 → 电视 | TODO |
| `bound` | 服务端 → 电视 | TODO |
| `unbound` | 服务端 → 电视 | TODO |

心跳：WebSocket ping/pong，电视每 30 秒一次，服务端 90 秒未收到即断开。
