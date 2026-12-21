-- Daily message limit: per chat and for the whole bot.
SET search_path = clinic, public;

CREATE TABLE message_counts (
  day date NOT NULL, chat_id bigint NOT NULL, n int NOT NULL,
  PRIMARY KEY (day, chat_id)
);

-- Counts the message and returns true while both limits hold.
-- Blocked messages do not use up the total, so one chat cannot exhaust it.
CREATE FUNCTION take_message(p_chat bigint, per_chat int, total int) RETURNS boolean
LANGUAGE sql SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
  WITH up AS (
    INSERT INTO message_counts AS m (day, chat_id, n) VALUES (current_date, p_chat, 1)
    ON CONFLICT (day, chat_id) DO UPDATE SET n = m.n + 1
    RETURNING n
  )
  SELECT up.n <= per_chat AND up.n + coalesce((
    SELECT sum(least(c.n, per_chat)) FROM message_counts c
    WHERE c.day = current_date AND c.chat_id <> p_chat), 0) <= total
  FROM up
$$;
REVOKE EXECUTE ON FUNCTION take_message(bigint, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION take_message(bigint, int, int) TO clinic_app;
