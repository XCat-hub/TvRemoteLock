# 电视接口

完整说明见 [docs/implementation.md](../docs/implementation.md) 第 4 节。当前 `protocolVersion` = `1`。

## 通用约定

- 请求与应答均为 JSON，UTF-8（`Content-Type: application/json; charset=utf-8`）。
- 规则时长单位为分钟；用量与剩余时长单位为秒。
- 日期为电视本地日期，格式 `YYYY-MM-DD`。
- 星期下标 `0..6` 对应周一到周日。
- 局域网鉴权头：`Authorization: Bearer <token>`。
- 外网中继通道由服务端完成账号、归属、订阅校验，电视信任中继请求，不再校验局域网令牌。
- 错误格式：`{ "error": "<错误码>", "message": "<说明>" }`。

## 前缀

| 通道 | 前缀 |
| --- | --- |
| 局域网 | `http://<电视地址>:<端口>/api/tv` |
| 外网 | `https://<服务端>/api/devices/{deviceId}/tv` |

## 局域网 mDNS 广播

- 服务类型：`_tvremotelock._tcp`
- 端口：实际监听端口（默认 `8765`，被占用时尝试 `8766..8775`）
- TXT 属性：`deviceId`、`deviceName`、`protocolVersion`（字符串 `"1"`）

## 接口清单

| 方法 | 路径 | 鉴权 | 说明 | 示例 |
| --- | --- | --- | --- | --- |
| GET | `/info` | 否 | 设备基础信息 | `examples/tv/info.response.json` |
| POST | `/auth/login` | 否（仅局域网） | PIN 换取令牌（90 天有效）；外网调用返回 400 `invalid_argument` | `examples/tv/auth-login.request.json`, `examples/tv/auth-login.response.json` |
| POST | `/auth/pin` | 是 | 修改 PIN（需旧 PIN），修改后全部局域网令牌失效 | `examples/tv/auth-pin.request.json`, `examples/tv/auth-pin.response.json` |
| GET | `/status` | 是 | 当前锁定状态与当日用量 | `examples/tv/status.response.json` |
| GET | `/rules` | 是 | 读取规则 | `examples/tv/rules.json` |
| PUT | `/rules` | 是 | 覆盖规则，返回更新后的状态对象 | `examples/tv/rules.json`, `examples/tv/status.response.json` |
| POST | `/bonus` | 是 | 当日加时（`minutes` 为 1..180 整数），返回更新后的状态对象 | `examples/tv/bonus.request.json`, `examples/tv/status.response.json` |
| POST | `/lock` | 是 | 立即手动锁定，返回更新后的状态对象 | `examples/tv/status.response.json` |
| POST | `/unlock` | 是 | 解除手动锁定，返回更新后的状态对象 | `examples/tv/status.response.json` |
| GET | `/history` | 是 | 最近 N 天用量（查询参数 `days`，默认 30，范围 1..90），按日期倒序 | `examples/tv/history.response.json` |

## 错误码

| 错误码 | HTTP 状态 | 含义 | 附加字段 |
| --- | --- | --- | --- |
| `unauthorized` | 401 | 未登录、PIN 错误或令牌失效 | 无 |
| `pin_locked` | 429 | PIN 连续输错 5 次，暂时锁定 5 分钟 | 可选 `retryAfterSeconds` |
| `invalid_argument` | 400 | 参数不合法或格式错误 | 无 |
| `not_found` | 404 | 路径或设备不存在 | 无 |
| `subscription_required` | 402 | 订阅无效（仅外网） | 无 |
| `device_offline` | 503 | 电视不在线（仅外网） | `lastStatus`, `lastSeenAt` |
| `timeout` | 504 | 电视未在 10 秒内应答（仅外网） | 无 |
| `rate_limited` | 429 | 触发服务端限流 | 无 |
