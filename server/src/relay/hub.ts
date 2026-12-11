import { randomUUID } from 'node:crypto';
import { WebSocket } from 'ws';
import { ApiError } from '../lib/errors.js';
import type { RequestMsg, ResponseMsg, ServerToDevice } from './messages.js';

const DEFAULT_RELAY_TIMEOUT_MS = 10_000;

interface PendingRequest {
  deviceId: string;
  ws: WebSocket;
  resolve: (res: ResponseMsg) => void;
  reject: (err: Error) => void;
  timer: NodeJS.Timeout;
}

/**
 * In-memory registry of online TV WebSocket connections.
 * See docs/implementation.md section 7.4 (single-instance deployment in v1).
 */
export class DeviceHub {
  private readonly sockets = new Map<string, WebSocket>();
  private readonly pending = new Map<string, PendingRequest>();

  /** Register an authenticated TV socket, replacing any stale socket for the same deviceId. */
  register(deviceId: string, ws: WebSocket): void {
    const previous = this.sockets.get(deviceId);
    this.sockets.set(deviceId, ws);
    if (previous && previous !== ws) {
      this.rejectPendingForSocket(previous, new ApiError(503, 'device_offline', 'Device reconnected'));
      try {
        previous.close(4000, 'replaced');
      } catch {
        // Ignore close errors on already-closing sockets
      }
    }
  }

  /** Unregister a TV socket only if it is still the active socket for this deviceId. */
  unregister(deviceId: string, ws: WebSocket): void {
    if (this.sockets.get(deviceId) === ws) {
      this.sockets.delete(deviceId);
    }
    this.rejectPendingForSocket(ws, new ApiError(503, 'device_offline', 'Device disconnected'));
  }

  isOnline(deviceId: string): boolean {
    const ws = this.sockets.get(deviceId);
    return ws !== undefined && ws.readyState === WebSocket.OPEN;
  }

  send(deviceId: string, msg: ServerToDevice): boolean {
    const ws = this.sockets.get(deviceId);
    if (!ws || ws.readyState !== WebSocket.OPEN) return false;
    try {
      ws.send(JSON.stringify(msg));
      return true;
    } catch {
      return false;
    }
  }

  /** Forward an HTTP request over WebSocket to the TV and wait for its correlated response. */
  request(
    deviceId: string,
    method: string,
    path: string,
    query: Record<string, string>,
    body: unknown,
    timeoutMs = DEFAULT_RELAY_TIMEOUT_MS,
  ): Promise<ResponseMsg> {
    const ws = this.sockets.get(deviceId);
    if (!ws || ws.readyState !== WebSocket.OPEN) {
      return Promise.reject(new ApiError(503, 'device_offline', 'Device is offline'));
    }

    const id = randomUUID();
    const frame: RequestMsg = {
      type: 'request',
      id,
      method,
      path,
      query,
      body,
    };

    return new Promise<ResponseMsg>((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new ApiError(504, 'timeout', 'Device did not respond within timeout'));
      }, timeoutMs);
      timer.unref();

      this.pending.set(id, { deviceId, ws, resolve, reject, timer });

      try {
        ws.send(JSON.stringify(frame));
      } catch {
        clearTimeout(timer);
        this.pending.delete(id);
        reject(new ApiError(503, 'device_offline', 'Device connection unavailable'));
      }
    });
  }

  /** Resolve a pending request when a matching `response` frame arrives from the TV. */
  handleResponse(deviceId: string, msg: ResponseMsg): void {
    const entry = this.pending.get(msg.id);
    if (!entry || entry.deviceId !== deviceId) return;
    clearTimeout(entry.timer);
    this.pending.delete(msg.id);
    entry.resolve(msg);
  }

  /** Close all active connections and fail in-flight requests on server shutdown. */
  closeAll(): void {
    for (const [id, entry] of this.pending) {
      clearTimeout(entry.timer);
      this.pending.delete(id);
      entry.reject(new ApiError(503, 'device_offline', 'Server shutting down'));
    }
    for (const [, ws] of this.sockets) {
      try {
        ws.close(1001, 'server_shutdown');
      } catch {
        // ignore
      }
    }
    this.sockets.clear();
  }

  private rejectPendingForSocket(ws: WebSocket, err: Error): void {
    for (const [id, entry] of this.pending) {
      if (entry.ws === ws) {
        clearTimeout(entry.timer);
        this.pending.delete(id);
        entry.reject(err);
      }
    }
  }
}
