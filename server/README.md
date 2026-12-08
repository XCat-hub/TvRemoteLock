# server

TvRemoteLock 服务端：账号、设备绑定、中继、订阅（Creem）、官网与订阅页。设计见 [docs/implementation.md](../docs/implementation.md) 第 7 节。

当前只有框架，各接口返回 `501 not_implemented`。

## 运行

```
npm install
npm run dev        # 开发
npm run typecheck  # 类型检查
npm test           # 单元测试
```

配置见 `.env.example`，通过环境变量传入。

## 目录

| 路径 | 内容 | 文档 |
| --- | --- | --- |
| `src/index.ts` | 入口，启动 HTTP 和 WebSocket | 7.9 |
| `src/app.ts` | 组装 Fastify 和各模块 | |
| `src/config.ts` | 读取环境变量 | |
| `src/db/` | SQLite 连接与建表 | 7.2 |
| `src/lib/` | 错误、加密与令牌、限流 | 4.6、7.8、8.1 |
| `src/account/` | 注册、登录、会话、删除账号、网页登录票据 | 7.3、7.7 |
| `src/devices/` | 设备注册、绑定、解绑、设备列表 | 7.3、7.5 |
| `src/relay/` | 电视长连接、在线表、中继接口 | 4.7、7.4 |
| `src/billing/` | 订阅有效性判断、Creem 对接、通知接口 | 7.6 |
| `src/web/` | 官网、法律页面、登录页、订阅页 | 7.3 |
