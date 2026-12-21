import type { Pool } from 'pg';
import type { SiteAdapter, Http } from './types.js';
import { countParsed, checkThresholds, findDuplicateKeys } from './checks.js';
import { sync } from './db.js';

const LOCK = 7311;                                    // one lock per database: no two runs at once
const sleep = (ms: number) => new Promise(r => setTimeout(r, ms));

export function makeHttp(delayMs: number, userAgent: string): Http {
  let last = 0;
  async function request(url: string, init: RequestInit = {}) {
    const wait = last + delayMs - Date.now();
    if (wait > 0) await sleep(wait);
    last = Date.now();
    const res = await fetch(url, {
      ...init,
      signal: AbortSignal.timeout(30_000),
      headers: { 'user-agent': userAgent, ...(init.headers as Record<string, string> | undefined) },
    });
    if (!res.ok) throw new Error(`${init.method ?? 'GET'} ${url}: HTTP ${res.status}`);
    return res.text();
  }
  return {
    get: url => request(url),
    post: (url, form) => request(url, {
      method: 'POST',
      body: new URLSearchParams(form),
      headers: { 'x-requested-with': 'XMLHttpRequest' },
    }),
  };
}

export async function runScrape(pool: Pool, adapter: SiteAdapter, http: Http) {
  const db = await pool.connect();
  let locked = false;
  try {
    locked = (await db.query('SELECT pg_try_advisory_lock($1) AS ok', [LOCK])).rows[0].ok;
    if (!locked) return { status: 'busy' as const };
    const runId = (await db.query(
      `INSERT INTO scrape_runs (status) VALUES ('running') RETURNING id`)).rows[0].id;
    const finish = (status: string, stats: object, error: string | null) => db.query(
      `UPDATE scrape_runs SET status = $2, stats = $3, error = $4, finished_at = now() WHERE id = $1`,
      [runId, status, stats, error]);
    try {
      const parsed = await adapter.collect(http);   // any download error → the database stays unchanged
      const counts = countParsed(parsed);
      const prev = (await db.query(
        `SELECT stats->'counts' AS c FROM scrape_runs WHERE status = 'ok' ORDER BY id DESC LIMIT 1`,
      )).rows[0]?.c ?? null;
      const problems = [...findDuplicateKeys(parsed), ...checkThresholds(counts, adapter.minimum, prev)];
      if (problems.length) {
        await finish('rejected', { counts }, problems.join('; '));
        return { status: 'rejected' as const, runId, counts, problems };
      }
      await db.query('BEGIN');
      const stats = await sync(db, parsed);
      const warnings = [
        ...(parsed.biosComplete ? [] : ['doctor bios were not fully downloaded, kept the old ones']),
        ...stats.goneDoctors.map(n => `doctor no longer on the website: ${n}; free slots closed, check bookings`),
      ];
      await finish('ok', { counts, ...stats, warnings }, null);
      await db.query('COMMIT');
      return { status: 'ok' as const, runId, counts, stats, warnings };
    } catch (e) {
      await db.query('ROLLBACK').catch(() => {});
      await finish('failed', {}, String(e)).catch(() => {});
      return { status: 'failed' as const, runId, error: String(e) };
    }
  } finally {
    if (locked) await db.query('SELECT pg_advisory_unlock($1)', [LOCK]).catch(() => {});
    db.release();
  }
}
