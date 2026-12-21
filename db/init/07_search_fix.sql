-- Better search: titles outrank text, stem prefixes, synonyms, prices by name and category.
-- Applied to every clinic database.
SET search_path = clinic, public;

-- Titles outrank text
DROP INDEX knowledge_chunks_tsv;
ALTER TABLE knowledge_chunks DROP COLUMN tsv;
ALTER TABLE knowledge_chunks ADD COLUMN tsv tsvector GENERATED ALWAYS AS (
  setweight(to_tsvector('russian', title), 'A') || setweight(to_tsvector('russian', content), 'B')) STORED;
CREATE INDEX knowledge_chunks_tsv ON knowledge_chunks USING gin (tsv);

-- Patient words → price list words
CREATE TABLE search_synonyms (term text PRIMARY KEY, expansion text NOT NULL);
INSERT INTO search_synonyms VALUES
  ('чистк', 'гигиена'), ('налет', 'гигиена'), ('камн', 'гигиена'),
  ('белизн', 'отбеливание'), ('нерв', 'пульпит каналов'),
  ('выдерн', 'удаление'), ('вырв', 'удаление'), ('мост', 'протез'),
  ('брекет', 'брекет ортодонтия'), ('прикус', 'ортодонтия');
GRANT SELECT ON search_synonyms TO clinic_app;

-- Query: stem prefixes joined with OR, minus words found everywhere, plus synonyms
CREATE OR REPLACE FUNCTION or_query(q text) RETURNS tsquery
LANGUAGE sql STABLE SET search_path = clinic, pg_temp AS $$
  WITH words AS (
    SELECT l FROM unnest(tsvector_to_array(to_tsvector('russian', coalesce(q, '')))) l
    WHERE length(l) >= 3 AND l NOT IN ('зуб', 'зубн', 'стоматолог', 'врач', 'клиник', 'прием')
  ), expanded AS (
    SELECT l FROM words
    UNION
    SELECT e FROM words w JOIN search_synonyms s ON w.l LIKE s.term || '%',
      unnest(tsvector_to_array(to_tsvector('russian', s.expansion))) e
  )
  SELECT coalesce(to_tsquery('simple',
           string_agg(DISTINCT quote_literal(left(l, greatest(4, length(l) - 2))) || ':*', ' | ')),
         ''::tsquery)
  FROM expanded
$$;

-- Prices: search in name and category
CREATE OR REPLACE FUNCTION get_prices(q text DEFAULT '')
RETURNS TABLE (branch text, category text, service text, price text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
  SELECT b.name, s.category, s.name, s.price_text
  FROM services s JOIN branches b ON b.id = s.branch_id, or_query(q) tq,
       LATERAL (SELECT setweight(to_tsvector('russian', s.name), 'A')
                    || setweight(to_tsvector('russian', coalesce(s.category, '')), 'C') AS v) d
  WHERE s.is_active AND b.is_active
    AND (btrim(coalesce(q, '')) = '' OR d.v @@ tq)
  ORDER BY ts_rank(d.v, tq) DESC, s.name, b.name
  LIMIT 20
$$;

GRANT EXECUTE ON FUNCTION or_query(text) TO clinic_app;
