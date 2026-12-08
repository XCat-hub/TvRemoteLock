import type { FastifyInstance } from 'fastify';
import { WebSocketServer } from 'ws';
import type { AppContext } from '../app.js';
import type { DeviceToServer } from './messages.js';

const HEARTBEAT_TIMEOUT_MS = 90_000;

/**
 * 电视长连接 /ws/device，见 docs/implementation.md 4.7、7.3。
 * 第一帧必须是 hello，认证通过后才登记到在线表。
 */
export function attachDeviceSocket(app: FastifyInstance, ctx: AppContext): void {
  const wss = new WebSocketServer({ noServer: true });

  app.server.on('upgrade', (req, socket, head) => {
    const url = new URL(req.url ?? '/', 'http://localhost');
    if (url.pathname !== '/ws/device') {
      socket.destroy();
      return;
    }
    wss.handleUpgrade(req, socket, head, (ws) => wss.emit('connection', ws));
  });

  wss.on('connection', (ws) => {
    let deviceId: string | null = null;
    let heartbeat = setTimeout(() => ws.terminate(), HEARTBEAT_TIMEOUT_MS);
    const resetHeartbeat = () => {
      clearTimeout(heartbeat);
      heartbeat = setTimeout(() => ws.terminate(), HEARTBEAT_TIMEOUT_MS);
    };

    ws.on('ping', resetHeartbeat);

    ws.on('message', (data) => {
      resetHeartbeat();
      let msg: DeviceToServer;
      try {
        msg = JSON.parse(data.toString()) as DeviceToServer;
      } catch {
        return;
      }

      if (deviceId === null) {
        if (msg.type !== 'hello') {
          ws.close(4001, 'hello required');
          return;
        }
        // TODO(阶段 2): 校验 deviceId 和 secret，查询绑定状态
        ws.send(JSON.stringify({ type: 'hello_error', reason: 'not_implemented' }));
        ws.close(4001, 'not implemented');
        return;
      }

      switch (msg.type) {
        case 'response':
          ctx.hub.handleResponse(msg);
          break;
        case 'status':
          // TODO(阶段 2): 缓存最后状态和最后在线时间
          break;
        case 'get_bind_code':
          // TODO(阶段 2): 生成绑定码，10 分钟有效
          break;
        default:
          break;
      }
    });

    ws.on('close', () => {
      clearTimeout(heartbeat);
      if (deviceId) ctx.hub.remove(deviceId, ws);
    });
  });

  app.addHook('onClose', async () => {
    wss.close();
  });
}
