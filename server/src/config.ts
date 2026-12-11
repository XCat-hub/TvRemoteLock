export interface CreemPlan {
  id: string;
  productId: string;
  name: string;
  price: string;
  interval: string;
  trialNote?: string;
  description?: string;
  featured?: boolean;
}

export interface Config {
  port: number;
  host: string;
  publicUrl: string;
  databasePath: string;
  cookieSecure: boolean;
  trustProxy: boolean;
  supportEmail: string;
  tvApkUrl: string;
  mobileApkUrl: string;
  relayTimeoutMs: number;
  wsHelloTimeoutMs: number;
  wsHeartbeatTimeoutMs: number;
  creem: {
    apiUrl: string;
    apiKey: string;
    webhookSecret: string;
    plans: CreemPlan[];
  };
}

export const DEFAULT_CREEM_PLANS: CreemPlan[] = [
  {
    id: 'monthly',
    productId: 'prod_tvremotelock_monthly',
    name: 'Monthly Relay',
    price: '$3.99',
    interval: 'month',
    trialNote: '7-day free trial included',
    description: 'Control all bound Android TVs from anywhere outside your home Wi-Fi.',
    featured: false,
  },
  {
    id: 'yearly',
    productId: 'prod_tvremotelock_yearly',
    name: 'Annual Relay',
    price: '$29.99',
    interval: 'year',
    trialNote: '7-day free trial · Save 37%',
    description: 'Full remote control for all bound TVs under one account, billed yearly.',
    featured: true,
  },
];

function stripTrailingSlash(url: string): string {
  return url.replace(/\/+$/, '');
}

function parseBool(value: string | undefined): boolean | undefined {
  if (value === undefined || value.trim() === '') return undefined;
  const v = value.trim().toLowerCase();
  if (v === 'true' || v === '1' || v === 'yes') return true;
  if (v === 'false' || v === '0' || v === 'no') return false;
  return undefined;
}

function parsePositiveInt(value: string | undefined, fallback: number): number {
  if (!value) return fallback;
  const n = Number(value);
  return Number.isInteger(n) && n > 0 ? n : fallback;
}

export function parseCreemPlans(raw: string | undefined): CreemPlan[] {
  if (!raw || raw.trim() === '') {
    return DEFAULT_CREEM_PLANS.map((p) => ({ ...p }));
  }
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch (err) {
    throw new Error(`Invalid CREEM_PLANS JSON: ${(err as Error).message}`);
  }
  if (!Array.isArray(parsed) || parsed.length === 0) {
    throw new Error('CREEM_PLANS must be a non-empty JSON array');
  }
  return parsed.map((item, idx) => {
    if (!item || typeof item !== 'object') {
      throw new Error(`CREEM_PLANS[${idx}] must be an object`);
    }
    const obj = item as Record<string, unknown>;
    const productId = typeof obj.productId === 'string' ? obj.productId.trim() : '';
    const name = typeof obj.name === 'string' ? obj.name.trim() : '';
    const price = typeof obj.price === 'string' ? obj.price.trim() : '';
    const interval = typeof obj.interval === 'string' ? obj.interval.trim() : '';
    if (!productId || !name || !price || !interval) {
      throw new Error(`CREEM_PLANS[${idx}] requires productId, name, price, and interval`);
    }
    const id = typeof obj.id === 'string' && obj.id.trim() ? obj.id.trim() : productId;
    return {
      id,
      productId,
      name,
      price,
      interval,
      trialNote: typeof obj.trialNote === 'string' && obj.trialNote.trim() ? obj.trialNote.trim() : undefined,
      description:
        typeof obj.description === 'string' && obj.description.trim() ? obj.description.trim() : undefined,
      featured: Boolean(obj.featured),
    };
  });
}

export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  const publicUrl = stripTrailingSlash(
    env.PUBLIC_URL ?? env.PUBLIC_BASE_URL ?? 'http://localhost:3000',
  );
  const explicitCookieSecure = parseBool(env.COOKIE_SECURE);
  const cookieSecure = explicitCookieSecure ?? publicUrl.startsWith('https://');
  const trustProxy = parseBool(env.TRUST_PROXY) ?? false;

  return {
    port: parsePositiveInt(env.PORT, 3000),
    host: env.HOST?.trim() || '0.0.0.0',
    publicUrl,
    databasePath: env.DATABASE_PATH?.trim() || env.DB_PATH?.trim() || './data/tvremotelock.db',
    cookieSecure,
    trustProxy,
    supportEmail: env.SUPPORT_EMAIL?.trim() || 'support@tvremotelock.com',
    tvApkUrl:
      env.TV_APK_URL?.trim() ||
      'https://github.com/tvremotelock/TvRemoteLock/releases/latest/download/tvremotelock-tv.apk',
    mobileApkUrl:
      env.MOBILE_APK_URL?.trim() ||
      'https://github.com/tvremotelock/TvRemoteLock/releases/latest/download/tvremotelock-mobile.apk',
    relayTimeoutMs: parsePositiveInt(env.RELAY_TIMEOUT_MS, 10_000),
    wsHelloTimeoutMs: parsePositiveInt(env.WS_HELLO_TIMEOUT_MS, 10_000),
    wsHeartbeatTimeoutMs: parsePositiveInt(env.WS_HEARTBEAT_TIMEOUT_MS, 90_000),
    creem: {
      apiUrl: stripTrailingSlash(
        env.CREEM_API_URL?.trim() || env.CREEM_API_BASE?.trim() || 'https://test-api.creem.io',
      ),
      apiKey: env.CREEM_API_KEY?.trim() || '',
      webhookSecret: env.CREEM_WEBHOOK_SECRET?.trim() || '',
      plans: parseCreemPlans(env.CREEM_PLANS),
    },
  };
}
