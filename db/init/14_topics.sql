-- Question topics for analytics: a message belongs to every topic whose word starts a word in it.
-- Applied to every clinic database. Add words with INSERT INTO clinic.question_topics VALUES ('topic', 'word').
SET search_path = clinic, public;

CREATE TABLE question_topics (
  topic text NOT NULL,
  word text NOT NULL,   -- letters only; matches the start of a word, case-insensitive
  PRIMARY KEY (topic, word)
);

INSERT INTO question_topics (topic, word)
SELECT t.topic, unnest(t.words) FROM (VALUES
  ('prices',     ARRAY['цен', 'стоим', 'сколько', 'прайс', 'руб', 'price', 'cost', 'how much', 'fee']),
  ('booking',    ARRAY['запис', 'попасть', 'приём', 'прием', 'свободн', 'окошк', 'appointment', 'book', 'slot']),
  ('branches',   ARRAY['адрес', 'где', 'филиал', 'часы', 'работаете', 'график', 'телефон', 'номер', 'доехать',
                       'парковк', 'метро', 'address', 'where', 'branch', 'open', 'hours', 'phone', 'location']),
  ('doctors',    ARRAY['врач', 'доктор', 'хирург', 'ортодонт', 'терапевт', 'специалист', 'стоматолог',
                       'doctor', 'dentist', 'surgeon', 'orthodontist']),
  ('promotions', ARRAY['акци', 'скидк', 'бонус', 'подар', 'promo', 'discount', 'offer', 'deal']),
  ('treatment',  ARRAY['имплант', 'чистк', 'гигиен', 'брекет', 'элайнер', 'кариес', 'пломб', 'удален', 'удалит',
                       'зуб', 'корон', 'винир', 'отбел', 'протез', 'десн', 'лечен', 'боль', 'болит',
                       'implant', 'cleaning', 'hygiene', 'brace', 'aligner', 'filling', 'extraction',
                       'tooth', 'teeth', 'crown', 'veneer', 'whiten', 'pain'])
) AS t(topic, words);

-- True when the agent said it has no information.
CREATE FUNCTION no_info(answer text) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $$
  SELECT coalesce(answer ~* '(нет (такой |этой |точной )?информации|нет данных|no information|(don''t|do not) have (any )?(information|details))', false)
$$;
GRANT EXECUTE ON FUNCTION no_info(text) TO clinic_app, clinic_viewer;

CREATE OR REPLACE VIEW unanswered AS
SELECT created_at, chat_id, username, first_name, question, answer
FROM message_log
WHERE outcome = 'ok' AND no_info(answer);

-- One row per message and topic; messages without a topic get 'other'.
CREATE VIEW message_topics AS
SELECT l.id, l.created_at, l.chat_id, l.username, l.first_name, l.channel, l.outcome,
       l.question, l.answer, coalesce(t.topic, 'other') AS topic,
       l.outcome = 'ok' AND no_info(l.answer) AS no_info
FROM message_log l
LEFT JOIN LATERAL (
  SELECT DISTINCT q.topic FROM question_topics q WHERE l.question ~* ('\m' || q.word)
) t ON true
WHERE l.question IS NOT NULL;

GRANT SELECT ON question_topics, message_topics TO clinic_app, clinic_viewer;
