# TvRemoteLock 发布指南与上线检查清单

本文档汇总 TV 端、手机端与 Web/服务端的正式发布构建步骤与上线前必做检查。

## 1. 上线前必须替换的配置项

1. **生产域名**（默认占位为 `https://tvremotelock.example.com`）：
   - TV 端：`tv/app/src/main/java/com/tvremotelock/tv/storage/DeviceRelayStore.kt` 中的 `DEFAULT_SERVER_URL`（以及 `values*/strings.xml` 中向导步骤 3 的下载网址）。
   - 手机端：`mobile/lib/models/tv_models.dart` 中的 `kDefaultServerBaseUrl`。
   - 服务端：生产环境变量 `PUBLIC_URL=https://<你的域名>`、`SUPPORT_EMAIL=support@<你的域名>`、`TV_APK_URL`、`MOBILE_APK_URL`。
2. **Creem 正式环境**：
   - 向 Creem 客服确认产品合规并保留书面答复（见 `docs/implementation.md` 10.1）。
   - 在 Creem 生产环境创建商品并配置 Webhook 地址 `https://<你的域名>/api/webhooks/creem`（切勿被 WAF / 防机器人拦截）。
   - 环境变量配置：`CREEM_API_URL=https://api.creem.io`、`CREEM_API_KEY`、`CREEM_WEBHOOK_SECRET`、`CREEM_PLANS`。
3. **APK 正式签名密钥**（切勿提交进仓库，务必离线安全备份）：
   - TV 端：配置 `tv/keystore.properties` 或设置环境变量 `TV_KEYSTORE_PATH`、`TV_KEYSTORE_PASSWORD`、`TV_KEY_ALIAS`、`TV_KEY_PASSWORD`。
   - 手机端：配置 `mobile/android/key.properties` 或设置环境变量 `RELEASE_STORE_FILE`、`RELEASE_STORE_PASSWORD`、`RELEASE_KEY_ALIAS`、`RELEASE_KEY_PASSWORD`。
4. **品牌图标**：按需替换 `mobile/android/app/src/main/res/mipmap-*/ic_launcher.png` 与 `tv/app/src/main/res/drawable/banner.xml`。

## 2. 三端构建与验收命令

### TV 端（Android TV / Kotlin）

```bash
cd tv
./gradlew testDebugUnitTest
./gradlew lintDebug
./gradlew assembleRelease
# 产物：tv/app/build/outputs/apk/release/app-release.apk
```

### 手机端（Flutter Android）

```bash
cd mobile
flutter pub get
flutter analyze
flutter test
flutter build apk --release
# 产物：mobile/build/app/outputs/flutter-apk/app-release.apk
```

### Web 与服务端（Node.js 22 + TypeScript + SQLite）

```bash
cd server
npm ci
npm run typecheck
npm run build
npm test
# 生产镜像构建：
docker build -t tvremotelock-server:latest .
```

## 3. 生产部署要点

- **单实例部署**：在线电视 WebSocket 连接保存在进程内存 `DeviceHub` 中，第一版请保持单实例运行。
- **HTTPS / WSS 反代**：前置 Nginx 或 Caddy，为 `/ws/device` 启用 WebSocket Upgrade 并将读写超时设为 `>= 120s`；设置 `TRUST_PROXY=true`。
- **SQLite 每日备份**：数据库开启了 WAL 模式，请使用 `server/README.md` 中的 `sqlite3 .backup` 每日定时备份，避免直接 `cp`。
- **健康检查**：探活路径为 `GET /health`（返回 `200 {"ok":true}`）。

## 4. 真机回归验收（推荐在公开发布前完成）

- 在 Android 12 / 13 / 14 的 Android TV / Google TV 真机上验证侧载安装、无障碍开启（含 ADB `WRITE_SECURE_SETTINGS` 自恢复）、全屏遮罩覆盖视频应用与 HDMI 信号源、静音与遥控器按键拦截、重启后保活。
- 验证手机与电视同 Wi-Fi 下 mDNS 自动发现、PIN 登录、加时/锁定/解锁/规则/历史，以及切换至移动网络后自动切外网中继、回 Wi-Fi 后自动切回局域网。
- 在 Creem 测试环境完成完整购买、Webhook 开通、取消订阅（周期内有效）、退款立即失效与账号删除全流程验证。
