export interface ServiceConfig {
  name: string;
  port: number;
  maxRetries: number;
  retryBackoffMs: number;
}

export function loadDefaultConfig(name: string): ServiceConfig {
  return {
    name,
    port: 8080,
    maxRetries: 3,
    retryBackoffMs: 250,
  };
}

export async function fetchWithRetry(
  url: string,
  cfg: ServiceConfig,
): Promise<Response> {
  let attempt = 0;
  while (true) {
    attempt += 1;
    try {
      const res = await fetch(url);
      if (res.ok || attempt > cfg.maxRetries) {
        return res;
      }
    } catch (err) {
      if (attempt > cfg.maxRetries) {
        throw err;
      }
    }
    await new Promise((r) => setTimeout(r, cfg.retryBackoffMs * attempt));
  }
}
