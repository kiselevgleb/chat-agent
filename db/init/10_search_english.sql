-- English synonyms and common words. Applied to every clinic database.
SET search_path = clinic, public;

INSERT INTO search_synonyms VALUES
  ('clean', 'hygiene'), ('tartar', 'hygiene'), ('plaqu', 'hygiene'),
  ('remov', 'extraction'), ('pull', 'extraction'), ('cavit', 'filling'),
  ('invisalign', 'aligners'), ('pain', 'hurt')
ON CONFLICT (term) DO NOTHING;

CREATE OR REPLACE FUNCTION or_query(q text) RETURNS tsquery
LANGUAGE sql STABLE SET search_path = clinic, pg_temp AS $$
  WITH words AS (
    SELECT l FROM unnest(tsvector_to_array(to_tsvector('russian', coalesce(q, '')))) l
    WHERE length(l) >= 3 AND l NOT IN (
      'зуб', 'зубн', 'стоматолог', 'врач', 'клиник', 'прием',
      'tooth', 'teeth', 'dentist', 'dental', 'doctor', 'clinic')
  ), expanded AS (
    SELECT l FROM words
    UNION
    SELECT e FROM words w JOIN search_synonyms s ON w.l LIKE s.term || '%',
      unnest(tsvector_to_array(to_tsvector('russian', s.expansion))) e
  )
  SELECT to_tsquery('simple',
           string_agg(DISTINCT quote_literal(left(l, greatest(4, length(l) - 2))) || ':*', ' | '))
  FROM expanded
$$;
