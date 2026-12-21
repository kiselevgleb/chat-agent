-- Agent search: read-only functions and the clinic_agent role that can call only them.
-- Applied to every clinic database.
SET search_path = clinic, public;

ALTER TABLE knowledge_chunks ADD COLUMN tsv tsvector
  GENERATED ALWAYS AS (to_tsvector('russian', title || ' ' || content)) STORED;
CREATE INDEX knowledge_chunks_tsv ON knowledge_chunks USING gin (tsv);

-- Query words are joined with OR, best matches first
CREATE FUNCTION or_query(q text) RETURNS tsquery
LANGUAGE sql IMMUTABLE AS $$
  SELECT to_tsquery('russian', replace(plainto_tsquery('russian', coalesce(q, ''))::text, ' & ', ' | '))
$$;

CREATE FUNCTION search_knowledge(q text, lim int DEFAULT 3)
RETURNS TABLE (source text, title text, content text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
  SELECT k.source, k.title, k.content
  FROM knowledge_chunks k, or_query(q) tq
  WHERE k.is_active AND k.tsv @@ tq
  ORDER BY ts_rank(k.tsv, tq) DESC
  LIMIT least(greatest(lim, 1), 5)
$$;

CREATE FUNCTION get_prices(q text DEFAULT '')
RETURNS TABLE (branch text, category text, service text, price text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
  SELECT b.name, s.category, s.name, s.price_text
  FROM services s JOIN branches b ON b.id = s.branch_id, or_query(q) tq
  WHERE s.is_active AND b.is_active
    AND (btrim(coalesce(q, '')) = '' OR to_tsvector('russian', s.name) @@ tq)
  ORDER BY ts_rank(to_tsvector('russian', s.name), tq) DESC, s.name, b.name
  LIMIT 20
$$;

CREATE FUNCTION get_doctors(q text DEFAULT '')
RETURNS TABLE (doctor text, specialties text, branch text, booking_open boolean, about text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
  SELECT d.full_name, string_agg(sp.name, ', ' ORDER BY sp.name), b.name,
         d.booking_open, left(d.bio, 400)
  FROM doctors d
  LEFT JOIN branches b ON b.id = d.branch_id
  LEFT JOIN doctor_specialties ds ON ds.doctor_id = d.id
  LEFT JOIN specialties sp ON sp.id = ds.specialty_id
  WHERE d.is_active
  GROUP BY d.id, d.full_name, b.name, d.booking_open, d.bio
  HAVING btrim(coalesce(q, '')) = ''
      OR d.full_name ILIKE '%' || q || '%'
      OR string_agg(sp.name, ', ') ILIKE '%' || q || '%'
  ORDER BY d.full_name
$$;

CREATE FUNCTION get_branches()
RETURNS TABLE (branch text, address text, phone text, hours text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
  SELECT name, address, phone, hours FROM branches WHERE is_active ORDER BY id
$$;

CREATE FUNCTION get_promotions()
RETURNS TABLE (title text, page text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
  SELECT title, source_key FROM promotions WHERE is_active ORDER BY id
$$;

-- Agent role: these five functions only. Created only if missing.
\getenv agent_pw CLINIC_AGENT_PASSWORD
SELECT format('CREATE ROLE clinic_agent LOGIN PASSWORD %L', :'agent_pw')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinic_agent') \gexec
ALTER ROLE clinic_agent SET search_path = clinic, public;
GRANT USAGE ON SCHEMA clinic TO clinic_agent;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA clinic FROM PUBLIC;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA clinic TO clinic_app;
GRANT EXECUTE ON FUNCTION search_knowledge(text, int), get_prices(text), get_doctors(text),
      get_branches(), get_promotions() TO clinic_agent;
