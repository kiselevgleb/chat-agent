-- Website data: new columns, promotions, run log, scraper role.
-- Applied to every clinic database.
SET search_path = clinic, public;

ALTER TABLE branches ADD COLUMN phone text;
ALTER TABLE doctors  ADD COLUMN bio text,
                     ADD COLUMN booking_open boolean;   -- "booking open" on the website
ALTER TABLE services ADD COLUMN category text;
ALTER TABLE knowledge_chunks ADD COLUMN title text NOT NULL DEFAULT '';

CREATE TABLE promotions (
  id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source_key text NOT NULL UNIQUE,                       -- promotion page path
  title text NOT NULL,
  content_hash text, is_active boolean NOT NULL DEFAULT true,
  first_seen timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE scrape_runs (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  started_at timestamptz NOT NULL DEFAULT now(),
  finished_at timestamptz,
  status text NOT NULL CHECK (status IN ('running','ok','rejected','failed')),
  stats jsonb NOT NULL DEFAULT '{}',   -- added / updated / deactivated by type
  error text
);

-- Scraper role: writes reference data only, cannot see patients or bookings.
-- Roles are server-wide: created only if missing.
\getenv scraper_pw CLINIC_SCRAPER_PASSWORD
SELECT format('CREATE ROLE clinic_scraper LOGIN PASSWORD %L', :'scraper_pw')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinic_scraper') \gexec
ALTER ROLE clinic_scraper SET search_path = clinic, public;
GRANT USAGE ON SCHEMA clinic TO clinic_scraper;
GRANT SELECT, INSERT, UPDATE ON branches, specialties, doctors, services,
      knowledge_chunks, promotions, scrape_runs TO clinic_scraper;
GRANT SELECT, INSERT, DELETE ON doctor_specialties TO clinic_scraper;
GRANT SELECT ON slots TO clinic_scraper;
GRANT UPDATE (is_open) ON slots TO clinic_scraper;   -- close slots of a doctor who left
GRANT SELECT ON promotions, scrape_runs TO clinic_app;
