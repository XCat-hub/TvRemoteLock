# 服务端接口约定

供手机客户端与电视中继客户端调用的服务端 HTTP 接口约定（对应 [docs/implementation.md](../docs/implementation.md) 第 7 节）。

## 鉴权

- 手机客户端请求需要登录的接口时，携带请求头：`Authorization: Bearer <sessionToken>`。
- 网页端通过 `HttpOnly; SameSite=Lax` Cookie（生产环境带 `Secure`）携带会话令牌。
- 错误应答格式与电视接口一致：`{ "error": "<错误码>", "message": "<说明>" }`。

## 账号接口（客户端）

### `POST /api/account/register`
- 请求：`{ "email": "parent@example.com", "password": "password123" }`（密码至少 8 位）
- 应答 `201`：`{ "token": "<sessionToken>", "user": { "email": "parent@example.com", "subscriptionActive": false, "currentPeriodEnd": null, "cancelScheduled": false } }`
- 错误：`400 invalid_argument`、`409 email_exists`、`429 rate_limited`

### `POST /api/account/login`
- 请求：`{ "email": "parent@example.com", "password": "password123" }`
- 应答 `200`：`{ "token": "<sessionToken>", "user": { "email": "parent@example.com", "subscriptionActive": false, "currentPeriodEnd": null, "cancelScheduled": false } }`
- 错误：`400 invalid_argument`、`401 unauthorized`、`429 rate_limited`

### `POST /api/account/logout`
- 鉴权：需要
- 应答 `200`：`{ "ok": true }`

### `GET /api/account/me`
- 鉴权：需要
- 应答 `200`：`{ "email": "parent@example.com", "subscriptionActive": true, "currentPeriodEnd": 1799292000000, "cancelScheduled": false }`

### `DELETE /api/account`
- 鉴权：需要
- 若订阅有效且未预约取消，返回 `409 { "error": "active_subscription", "message": "Please cancel your active subscription first." }`。
- 成功时删除用户及会话，解绑名下所有电视并清空缓存状态，向在线电视推送 `unbound`。
- 应答 `200`：`{ "ok": true }`

### `POST /api/account/web-ticket`
- 鉴权：需要
- 生成 60 秒有效的一次性网页登录票据。
- 应答 `200`：`{ "url": "https://<publicUrl>/subscribe?ticket=<rawTicket>", "expiresAt": 1796700060000 }`

## 设备接口

### `POST /api/device/register`（电视）
- 请求：`{ "deviceId": "<uuid>", "secret": "<randomSecret>", "deviceName": "Living Room TV", "appVersion": "0.1.0" }`
- 幂等：若 `deviceId` 已存在且 `secret` 匹配，更新 `deviceName` / `appVersion` 返回 `200 { "ok": true }`；若 `secret` 不匹配返回 `409 device_exists`。
- 应答 `201` / `200`：`{ "ok": true }`

### `GET /api/devices`（客户端）
- 鉴权：需要
- 应答 `200`：
```json
{
  "devices": [
    {
      "deviceId": "3f2c9a1e-0000-4000-8000-000000000001",
      "deviceName": "Living Room TV",
      "online": true,
      "lastSeenAt": 1796700000000,
      "lastStatus": { "...": "TvStatus or null" },
      "appVersion": "0.1.0",
      "boundAt": 1796600000000
    }
  ]
}
```

### `POST /api/devices/bind`（客户端）
- 鉴权：需要；每账号每小时限流 10 次。
- 请求：`{ "code": "482910" }`
- 应答 `200`：`{ "device": { "deviceId": "...", "deviceName": "...", "online": true, "lastSeenAt": 1796700000000, "lastStatus": null, "appVersion": "0.1.0", "boundAt": 1796700000000 } }`
- 错误：`400 invalid_bind_code`、`409 already_bound`、`429 rate_limited`

### `DELETE /api/devices/:deviceId`（客户端）
- 鉴权：需要
- 解绑电视并向在线电视发送 `unbound`。
- 应答 `200`：`{ "ok": true }`
- 错误：`404 not_found`

## 中继接口（客户端）

### `ALL /api/devices/:deviceId/tv/*`
- 鉴权：需要
- 按顺序校验：会话 (`401 unauthorized`) → 归属 (`404 not_found`) → 订阅 (`402 subscription_required`) → 限流 (`429 rate_limited`) → 电视在线 (`503 device_offline`，附 `lastStatus` 与 `lastSeenAt`) → 转发电视 10 秒超时 (`504 timeout`)。
- 成功时原样返回电视的状态码和 JSON 应答体。
