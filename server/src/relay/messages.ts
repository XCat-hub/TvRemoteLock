// Relay WebSocket message types, see protocol/relay.md and docs/implementation.md section 4.7

export interface HelloMsg {
  type: 'hello';
  deviceId: string;
  secret: string;
  appVersion: string;
  protocolVersion: number;
  deviceName?: string;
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

/** TV -> Server */
export type DeviceToServer = HelloMsg | ResponseMsg | StatusMsg | GetBindCodeMsg;

export interface RequestMsg {
  type: 'request';
  id: string;
  method: string;
  path: string;
  query: Record<string, string>;
  body: unknown;
}

/** Server -> TV */
export type ServerToDevice =
  | { type: 'hello_ok'; bound: boolean; accountMask: string | null; serverTimeMs: number }
  | { type: 'hello_error'; reason: string }
  | RequestMsg
  | { type: 'bind_code'; code: string; expiresAt: number }
  | { type: 'bound'; accountMask: string }
  | { type: 'unbound' };
