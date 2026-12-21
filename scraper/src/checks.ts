import type { Parsed, Kind } from './types.js';
import { nameKey } from './normalize.js';

export const countParsed = (p: Parsed): Record<Kind, number> => ({
  branches: p.branches.length,
  doctors: p.doctors.length,
  services: p.services.length,
  articles: p.articles.length,
});

// Threshold per type: at least the minimum and at least half of the last successful run
export function checkThresholds(now: Record<Kind, number>, min: Record<Kind, number>,
                                prev: Partial<Record<Kind, number>> | null): string[] {
  return (Object.keys(now) as Kind[]).flatMap(k => {
    const floor = Math.max(min[k], Math.ceil((prev?.[k] ?? 0) / 2));
    return now[k] < floor ? [`${k}: ${now[k]} < ${floor}`] : [];
  });
}

export function findDuplicateKeys(p: Parsed): string[] {
  const seen = new Set<string>();
  const dup: string[] = [];
  for (const s of p.services) {
    const k = `${s.branchKey}|${nameKey(s.name)}`;
    if (seen.has(k)) dup.push(`duplicate service: ${k}`);
    seen.add(k);
  }
  return dup;
}
