# 电视接口

> 框架。字段细节待阶段 1 补齐，以 docs/implementation.md 4.4 到 4.6 为准。

## 前缀

| 通道 | 前缀 |
| --- | --- |
| 局域网 | `http://<电视地址>:<端口>/api/tv` |
| 外网 | `https://<服务端>/api/devices/{deviceId}/tv` |

## 接口

| 方法 | 路径 | 示例 |
| --- | --- | --- |
| GET | `/info` | `examples/tv/info.response.json` |
| POST | `/auth/login` | `examples/tv/auth-login.request.json`、`examples/tv/auth-login.response.json` |
| POST | `/auth/pin` | TODO |
| GET | `/status` | `examples/tv/status.response.json` |
| GET / PUT | `/rules` | `examples/tv/rules.json` |
| POST | `/bonus` | `examples/tv/bonus.request.json` |
| POST | `/lock` | 应答同 `/status` |
| POST | `/unlock` | 应答同 `/status` |
| GET | `/history` | `examples/tv/history.response.json` |

## 错误

`{ "error": "<错误码>", "message": "<说明>" }`，示例见 `examples/tv/error.json`。

错误码：`unauthorized`、`pin_locked`、`invalid_argument`、`subscription_required`、`device_offline`、`timeout`。
