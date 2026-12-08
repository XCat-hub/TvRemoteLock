export interface Config {
  port: number;
  host: string;
  publicBaseUrl: string;
  dbPath: string;
  creem: {
    apiBase: string;
    apiKey: string;
    webhookSecret: string;
  };
}

export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  return {
    port: Number(env.PORT ?? 3000),
    host: env.HOST ?? '0.0.0.0',
    publicBaseUrl: env.PUBLIC_BASE_URL ?? 'http://localhost:3000',
    dbPath: env.DB_PATH ?? './data/tvremotelock.db',
    creem: {
      apiBase: env.CREEM_API_BASE ?? 'https://test-api.creem.io',
      apiKey: env.CREEM_API_KEY ?? '',
      webhookSecret: env.CREEM_WEBHOOK_SECRET ?? '',
    },
  };
}
