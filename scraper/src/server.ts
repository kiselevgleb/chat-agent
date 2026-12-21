import { createServer, type ServerResponse } from 'node:http';
import { timingSafeEqual } from 'node:crypto';
import pg from 'pg';
import type { SiteAdapter } from './types.js';
import { makeHttp, runScrape } from './run.js';

const { DATABASE_URL, SCRAPER_TOKEN = '', SITE_ADAPTER = 'example', SCRAPER_DELAY_MS = '2000' } = process.env;
if (!DATABASE_URL) throw new Error('DATABASE_URL is not set');
if (SCRAPER_TOKEN.length < 16) throw new Error('SCRAPER_TOKEN is not set or too short');
if (!/^[a-z0-9-]+$/.test(SITE_ADAPTER)) throw new Error('Invalid adapter name');

const adapter: SiteAdapter | undefined = (await import(`../sites/${SITE_ADAPTER}.js`)).default;
if (!adapter?.collect) throw new Error(`Adapter ${SITE_ADAPTER} not found`);

const pool = new pg.Pool({ connectionString: DATABASE_URL, max: 2 });
const http = () => makeHttp(Number(SCRAPER_DELAY_MS), 'Mozilla/5.0 (compatible; clinic-catalog-sync)');

const send = (res: ServerResponse, code: number, body: unknown) =>
  res.writeHead(code, { 'content-type': 'application/json; charset=utf-8' }).end(JSON.stringify(body));

const authorized = (header?: string) => {
  const a = Buffer.from(header ?? '');
  const b = Buffer.from(`Bearer ${SCRAPER_TOKEN}`);
  return a.length === b.length && timingSafeEqual(a, b);
};

createServer(async (req, res) => {
  if (req.method === 'GET' && req.url === '/health') return send(res, 200, { ok: true, adapter: adapter.name });
  if (req.method !== 'POST' || req.url !== '/run') return send(res, 404, { error: 'not found' });
  if (!authorized(req.headers.authorization)) return send(res, 401, { error: 'unauthorized' });
  const result = await runScrape(pool, adapter, http());
  send(res, result.status === 'ok' ? 200 : result.status === 'busy' ? 409 : 500, result);
}).listen(8080, () => console.log(`scraper: adapter=${adapter.name}, port 8080`));

// Daily run without an external scheduler. Moscow is UTC+3 all year.
const { SCRAPE_AT = '06:00', TELEGRAM_BOT_TOKEN, ADMIN_CHAT_ID } = process.env;
const MSK = 3 * 3600_000;

function msUntil(hhmm: string) {
  const [h, m] = hhmm.split(':').map(Number);
  const now = Date.now(), msk = new Date(now + MSK);
  let next = Date.UTC(msk.getUTCFullYear(), msk.getUTCMonth(), msk.getUTCDate(), h, m) - MSK;
  if (next <= now) next += 24 * 3600_000;
  return next - now;
}

async function alert(text: string) {
  if (!TELEGRAM_BOT_TOKEN || !ADMIN_CHAT_ID) return console.warn('alert not sent: TELEGRAM_BOT_TOKEN or ADMIN_CHAT_ID is missing');
  await fetch(`https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ chat_id: ADMIN_CHAT_ID, text: text.slice(0, 3500) }),
    signal: AbortSignal.timeout(15_000),
  }).catch(e => console.error('alert not sent:', e));
}

async function scheduledRun() {
  const r = await runScrape(pool, adapter!, http());
  console.log('scheduled run:', JSON.stringify(r));
  if (r.status === 'busy' || (r.status === 'ok' && !r.warnings.length)) return;
  const lines = r.status === 'ok' ? r.warnings
              : r.status === 'rejected' ? r.problems : [r.error];
  await alert(`Website scraper: ${r.status}\n${lines.join('\n')}`);
}

(function schedule() {
  setTimeout(() => scheduledRun().catch(e => console.error(e)).finally(schedule), msUntil(SCRAPE_AT));
})();
