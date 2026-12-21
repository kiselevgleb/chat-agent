-- Prices: one row per service and price, branches comma-separated, so the limit cannot cut off a branch.
-- Applied to every clinic database.
SET search_path = clinic, public;

CREATE OR REPLACE FUNCTION get_prices(q text DEFAULT '')
RETURNS TABLE (branch text, category text, service text, price text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
  SELECT string_agg(b.name, ', ' ORDER BY b.name), min(s.category), s.name, s.price_text
  FROM services s JOIN branches b ON b.id = s.branch_id, or_query(q) tq,
       LATERAL (SELECT setweight(to_tsvector('russian', s.name), 'A')
                    || setweight(to_tsvector('russian', coalesce(s.category, '')), 'C') AS v) d
  WHERE s.is_active AND b.is_active
    AND (btrim(coalesce(q, '')) = '' OR d.v @@ tq)
  GROUP BY s.name, s.price_text
  ORDER BY max(ts_rank(d.v, tq)) DESC, s.name, s.price_text
  LIMIT 20
$$;
