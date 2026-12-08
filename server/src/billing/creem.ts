import crypto from 'node:crypto';
import type { Config } from '../config.js';
import type { SubscriptionStatus } from './subscription.js';

/** 通知转换后的结果：某个用户的订阅状态。 */
export interface SubscriptionUpdate {
  userId?: number;
  creemCustomerId?: string;
  creemSubscriptionId?: string;
  status?: SubscriptionStatus;
  currentPeriodEndMs?: number;
}

/**
 * 支付模块，见 docs/implementation.md 7.6。
 * 对服务端其余部分只提供三件事：生成结账链接、生成管理订阅链接、把通知转换成订阅状态。
 * 换收款平台只需重写这个类。
 */
export class CreemBilling {
  constructor(private readonly cfg: Config['creem']) {}

  /** 校验 creem-signature：对请求原文做 HMAC-SHA256。 */
  verifySignature(rawBody: string, signature: string | undefined): boolean {
    if (!signature || !this.cfg.webhookSecret) return false;
    const expected = crypto.createHmac('sha256', this.cfg.webhookSecret).update(rawBody).digest('hex');
    const a = Buffer.from(expected);
    const b = Buffer.from(signature);
    return a.length === b.length && crypto.timingSafeEqual(a, b);
  }

  async createCheckoutUrl(_userId: number, _productId: string, _successUrl: string): Promise<string> {
    // TODO(阶段 3): 调用 Creem 创建结账会话，把用户编号放进附加数据
    throw new Error('not implemented');
  }

  async createPortalUrl(_creemCustomerId: string): Promise<string> {
    // TODO(阶段 3): 申请客户门户链接
    throw new Error('not implemented');
  }

  parseWebhook(_payload: unknown): SubscriptionUpdate | null {
    // TODO(阶段 3): checkout.completed / subscription.* / refund.created / dispute.created
    return null;
  }
}
