import type { PoolClient } from 'pg';
import type { Parsed } from './types.js';
import { hash, nameKey } from './normalize.js';

type Counter = { added: number; updated: number; deactivated: number };
const counter = (): Counter => ({ added: 0, updated: 0, deactivated: 0 });
const tally = (c: Counter, rows: { inserted: boolean }[]) =>
  rows.forEach(r => (r.inserted ? c.added++ : c.updated++));

// Writes in one transaction (run.ts does BEGIN/COMMIT).
// A row is updated only if its hash changed or it was deactivated.
// Records missing from the website are not deleted, they get is_active = false.
export async function sync(db: PoolClient, p: Parsed) {
  const stats = {
    branches: counter(), doctors: counter(), services: counter(),
    articles: counter(), promotions: counter(), closedSlots: 0,
    goneDoctors: [] as string[],
  };

  for (const b of p.branches) {
    const { rows } = await db.query(
      `INSERT INTO branches (source_key, name, address, hours, phone, content_hash)
       VALUES ($1, $2, $3, coalesce($4, ''), $5, $6)
       ON CONFLICT (source_key) DO UPDATE SET name = excluded.name, address = excluded.address,
         hours = excluded.hours, phone = excluded.phone, content_hash = excluded.content_hash, is_active = true
       WHERE branches.content_hash IS DISTINCT FROM excluded.content_hash OR NOT branches.is_active
       RETURNING (xmax = 0) AS inserted`,
      [b.key, b.name, b.address, b.hours, b.phone, hash(b)]);
    tally(stats.branches, rows);
  }
  stats.branches.deactivated = (await db.query(
    `UPDATE branches SET is_active = false WHERE is_active AND NOT (source_key = ANY($1))`,
    [p.branches.map(b => b.key)])).rowCount ?? 0;

  const specialties = new Set([
    ...p.doctors.flatMap(d => d.specialties),
    ...p.services.flatMap(s => (s.specialty ? [s.specialty] : [])),
  ]);
  for (const name of specialties)
    await db.query(`INSERT INTO specialties (name) VALUES ($1) ON CONFLICT DO NOTHING`, [name]);

  for (const d of p.doctors) {
    const basics = { fullName: d.fullName, specialties: [...d.specialties].sort(), branchKey: d.branchKey };
    const { rows } = await db.query(
      `INSERT INTO doctors (source_key, full_name, branch_id, bio, booking_open, content_hash)
       VALUES ($1, $2, (SELECT id FROM branches WHERE source_key = $3), $4, $5, $6)
       ON CONFLICT (source_key) DO UPDATE SET full_name = excluded.full_name,
         branch_id = excluded.branch_id, content_hash = excluded.content_hash, is_active = true,
         bio = CASE WHEN $7::boolean THEN excluded.bio ELSE doctors.bio END,
         booking_open = CASE WHEN $7::boolean THEN excluded.booking_open ELSE doctors.booking_open END
       WHERE doctors.content_hash IS DISTINCT FROM excluded.content_hash OR NOT doctors.is_active
          OR ($7::boolean AND (doctors.bio IS DISTINCT FROM excluded.bio
                               OR doctors.booking_open IS DISTINCT FROM excluded.booking_open))
       RETURNING id, (xmax = 0) AS inserted`,
      [d.key, d.fullName, d.branchKey, d.bio, d.bookingOpen, hash(basics), p.biosComplete]);
    tally(stats.doctors, rows);
    if (rows[0]) {                                   // changed → rebuild specialties
      await db.query(`DELETE FROM doctor_specialties WHERE doctor_id = $1`, [rows[0].id]);
      await db.query(
        `INSERT INTO doctor_specialties SELECT $1, id FROM specialties WHERE name = ANY($2)`,
        [rows[0].id, d.specialties]);
    }
  }
  const gone = await db.query(
    `UPDATE doctors SET is_active = false WHERE is_active AND NOT (source_key = ANY($1))
     RETURNING id, full_name`, [p.doctors.map(d => d.key)]);
  stats.doctors.deactivated = gone.rowCount ?? 0;
  stats.goneDoctors = gone.rows.map(r => r.full_name);
  stats.closedSlots = (await db.query(               // free slots only, patient bookings stay untouched
    `UPDATE slots SET is_open = false WHERE doctor_id = ANY($1) AND starts_at > now() AND is_open`,
    [gone.rows.map(r => r.id)])).rowCount ?? 0;

  for (const s of p.services) {
    const { rows } = await db.query(
      `INSERT INTO services (branch_id, specialty_id, name_key, name, price, is_from, price_text, category, content_hash)
       VALUES ((SELECT id FROM branches WHERE source_key = $1), (SELECT id FROM specialties WHERE name = $2),
               $3, $4, $5, $6, $7, $8, $9)
       ON CONFLICT (branch_id, name_key) DO UPDATE SET specialty_id = excluded.specialty_id,
         name = excluded.name, price = excluded.price, is_from = excluded.is_from,
         price_text = excluded.price_text, category = excluded.category,
         content_hash = excluded.content_hash, is_active = true
       WHERE services.content_hash IS DISTINCT FROM excluded.content_hash OR NOT services.is_active
       RETURNING (xmax = 0) AS inserted`,
      [s.branchKey, s.specialty, nameKey(s.name), s.name, s.price, s.isFrom, s.priceText, s.category, hash(s)]);
    tally(stats.services, rows);
  }
  stats.services.deactivated = (await db.query(
    `UPDATE services s SET is_active = false FROM branches b
     WHERE b.id = s.branch_id AND s.is_active AND NOT (b.source_key || '|' || s.name_key = ANY($1))`,
    [p.services.map(s => `${s.branchKey}|${nameKey(s.name)}`)])).rowCount ?? 0;

  const keys: string[] = [];
  const perSource = new Map<string, number>();
  for (const a of p.articles) {
    const no = (perSource.get(a.source) ?? 0) + 1;
    perSource.set(a.source, no);
    keys.push(`${a.source}#${no}`);
    const { rows } = await db.query(
      `INSERT INTO knowledge_chunks (source, chunk_no, title, content, content_hash)
       VALUES ($1, $2, $3, $4, $5)
       ON CONFLICT (source, chunk_no) DO UPDATE SET title = excluded.title, content = excluded.content,
         content_hash = excluded.content_hash, embedding = NULL, is_active = true
       WHERE knowledge_chunks.content_hash IS DISTINCT FROM excluded.content_hash OR NOT knowledge_chunks.is_active
       RETURNING (xmax = 0) AS inserted`,
      [a.source, no, a.title, a.content, hash(a)]);
    tally(stats.articles, rows);
  }
  stats.articles.deactivated = (await db.query(
    `UPDATE knowledge_chunks SET is_active = false
     WHERE is_active AND NOT (source || '#' || chunk_no = ANY($1))`, [keys])).rowCount ?? 0;

  for (const a of p.promotions) {
    const { rows } = await db.query(
      `INSERT INTO promotions (source_key, title, content_hash) VALUES ($1, $2, $3)
       ON CONFLICT (source_key) DO UPDATE SET title = excluded.title,
         content_hash = excluded.content_hash, is_active = true
       WHERE promotions.content_hash IS DISTINCT FROM excluded.content_hash OR NOT promotions.is_active
       RETURNING (xmax = 0) AS inserted`, [a.key, a.title, hash(a)]);
    tally(stats.promotions, rows);
  }
  stats.promotions.deactivated = (await db.query(
    `UPDATE promotions SET is_active = false WHERE is_active AND NOT (source_key = ANY($1))`,
    [p.promotions.map(a => a.key)])).rowCount ?? 0;

  return stats;
}
