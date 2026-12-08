import { randomUUID } from 'node:crypto';
import type { WebSocket } from 'ws';
import { ApiError } from '../lib/errors.js';
import type { RequestMsg, ResponseMsg, ServerToDevice } from './messages.js';

const RELAY_TIMEOUT_MS = 10_000;

interface Pending {
  resolve: (res: ResponseMsg) => void;
  reject: (err: Error) => void;
  timer: NodeJS.Timeout;
}

/**
 * 在线电视连接表（进程内存），见 docs/implementation.md 7.4。
 * 第一版只支持单实例部署。
 */
export class DeviceHub {
  private readonly sockets = new Map<string, WebSocket>();
  private readonly pending = new Map<string, Pending>();

  add(deviceId: string, ws: WebSocket): void {
    this.sockets.get(deviceId)?.close(4000, 'replaced');
    this.sockets.set(deviceId, ws);
  }

  remove(deviceId: string, ws: WebSocket): void {
    if (this.sockets.get(deviceId) === ws) this.sockets.delete(deviceId);
  }

  isOnline(deviceId: string): boolean {
    return this.sockets.has(deviceId);
  }

  send(deviceId: string, msg: ServerToDevice): boolean {
    const ws = this.sockets.get(deviceId);
    if (!ws) return false;
    ws.send(JSON.stringify(msg));
    return true;
  }

  /** 把请求转发给电视并等待应答，最多 10 秒。 */
  request(deviceId: string, req: Omit<RequestMsg, 'type' | 'id'>): Promise<ResponseMsg> {
    const id = randomUUID();
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new ApiError(504, 'timeout'));
      }, RELAY_TIMEOUT_MS);
      this.pending.set(id, { resolve, reject, timer });
      if (!this.send(deviceId, { type: 'request', id, ...req })) {
        clearTimeout(timer);
        this.pending.delete(id);
        reject(new ApiError(503, 'device_offline'));
      }
    });
  }

  /** 收到电视的 response 帧。 */
  handleResponse(msg: ResponseMsg): void {
    const p = this.pending.get(msg.id);
    if (!p) return;
    clearTimeout(p.timer);
    this.pending.delete(msg.id);
    p.resolve(msg);
  }
}
