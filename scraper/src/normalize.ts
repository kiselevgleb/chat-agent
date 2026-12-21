import { createHash } from 'node:crypto';
import type { Parsed } from './types.js';

export const clean = (s: string) =>
  s.replace(/[\u200b\u00a0]/g, ' ').replace(/\s+/g, ' ').trim();

export const nameKey = (s: string) =>
  clean(s).toLowerCase().replace(/ё/g, 'е').replace(/[«»"'.,:;()\-–—]/g, ' ').replace(/\s+/g, ' ').trim();

// «от 6 500 руб.», «от6 500 руб», «1 800 руб.» → { price, isFrom, priceText }
export function parsePrice(raw: string) {
  const priceText = clean(raw);
  const m = priceText.match(/^(от)?\s*(\d[\d\s]*?)\s*руб/i);
  return m ? { price: Number(m[2].replace(/\s/g, '')), isFrom: !!m[1], priceText } : null;
}

export function chunkText(paras: string[], max: number): string[] {
  const out: string[] = [];
  let cur = '';
  for (const p of paras) {
    if (cur && cur.length + p.length + 1 > max) { out.push(cur); cur = ''; }
    cur = cur ? `${cur}\n${p}` : p;
  }
  if (cur) out.push(cur);
  return out;
}

// Empty category → taken from the same service in the main branch
export function fillMissingCategories(services: Parsed['services'], mainKey: string,
                                      map: [RegExp, string][]) {
  const main = new Map(services.filter(s => s.branchKey === mainKey && s.category)
                               .map(s => [nameKey(s.name), s.category]));
  for (const s of services) if (!s.category) {
    s.category = main.get(nameKey(s.name)) ?? '';
    s.specialty = map.find(([re]) => re.test(s.category))?.[1] ?? null;
  }
}

export const hash = (v: unknown) => createHash('sha256').update(JSON.stringify(v)).digest('hex');
