// 中继消息类型，见 protocol/relay.md 与 docs/implementation.md 4.7

export interface HelloMsg {
  type: 'hello';
  deviceId: string;
  secret: string;
  appVersion: string;
  protocolVersion: number;
}

export interface ResponseMsg {
  type: 'response';
  id: string;
  status: number;
  body: unknown;
}

export interface StatusMsg {
  type: 'status';
  status: unknown;
}

export interface GetBindCodeMsg {
  type: 'get_bind_code';
}

/** 电视 → 服务端 */
export type DeviceToServer = HelloMsg | ResponseMsg | StatusMsg | GetBindCodeMsg;

export interface RequestMsg {
  type: 'request';
  id: string;
  method: string;
  path: string;
  query: Record<string, string>;
  body: unknown;
}

/** 服务端 → 电视 */
export type ServerToDevice =
  | { type: 'hello_ok'; bound: boolean; accountMask: string | null; serverTimeMs: number }
  | { type: 'hello_error'; reason: string }
  | RequestMsg
  | { type: 'bind_code'; code: string; expiresAt: number }
  | { type: 'bound'; accountMask: string }
  | { type: 'unbound' };
