-- Message log for analytics: one row per incoming message, kept without a time limit.
-- Applied to every clinic database.
SET search_path = clinic, public;

CREATE TABLE message_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  created_at timestamptz NOT NULL DEFAULT now(),
  chat_id bigint NOT NULL,
  username text,
  first_name text,
  language text,
  channel text NOT NULL,      -- text, voice, other
  question text,              -- original text or voice transcript, phones not masked
  answer text,
  outcome text NOT NULL,      -- ok, error, limit, too_long, not_heard, not_text, not_private
  response_ms int             -- from the patient's message to the reply
);
CREATE INDEX message_log_created ON message_log (created_at);
CREATE INDEX message_log_chat ON message_log (chat_id, created_at);

-- n8n passes one JSON object, so commas and quotes in messages need no escaping.
CREATE FUNCTION log_message(p jsonb) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
  INSERT INTO message_log (chat_id, username, first_name, language, channel,
                           question, answer, outcome, response_ms)
  VALUES ((p->>'chat_id')::bigint, p->>'username', p->>'first_name', p->>'language',
          coalesce(p->>'channel', 'other'), p->>'question', p->>'answer',
          coalesce(p->>'outcome', 'unknown'), (p->>'response_ms')::int)
$$;
REVOKE EXECUTE ON FUNCTION log_message(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION log_message(jsonb) TO clinic_app;

-- Answers where the agent said it has no information: shows what the database lacks.
CREATE VIEW unanswered AS
SELECT created_at, chat_id, username, first_name, question, answer
FROM message_log
WHERE outcome = 'ok'
  AND answer ~* '(нет (такой |этой |точной )?информации|нет данных|no information|(don''t|do not) have (any )?(information|details))';

-- One row per day, Moscow time.
CREATE VIEW daily_stats AS
WITH firsts AS (SELECT chat_id, min(created_at) AS first_at FROM message_log GROUP BY chat_id)
SELECT (l.created_at AT TIME ZONE 'Europe/Moscow')::date AS day,
       count(DISTINCT l.chat_id) AS users,
       count(DISTINCT l.chat_id) FILTER (WHERE l.created_at = f.first_at) AS new_users,
       count(*) AS messages,
       count(*) FILTER (WHERE l.channel = 'voice') AS voice,
       count(*) FILTER (WHERE l.outcome = 'ok') AS answered,
       count(*) FILTER (WHERE l.outcome = 'error') AS errors,
       count(*) FILTER (WHERE l.outcome = 'limit') AS limited,
       round(avg(l.response_ms) FILTER (WHERE l.outcome = 'ok') / 1000.0, 1) AS avg_reply_s
FROM message_log l JOIN firsts f USING (chat_id)
GROUP BY 1;

GRANT SELECT ON message_log, unanswered, daily_stats TO clinic_app;

-- Read-only role for Grafana: sees only the log and its views.
\getenv viewer_pw CLINIC_VIEWER_PASSWORD
SELECT format('CREATE ROLE clinic_viewer LOGIN PASSWORD %L', :'viewer_pw')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinic_viewer') \gexec
ALTER ROLE clinic_viewer SET search_path = clinic, public;
GRANT USAGE ON SCHEMA clinic TO clinic_viewer;
GRANT SELECT ON message_log, unanswered, daily_stats TO clinic_viewer;
