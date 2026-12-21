SET search_path = clinic, public;

CREATE FUNCTION generate_slots(days int DEFAULT 14) RETURNS int
LANGUAGE sql SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
  WITH ins AS (
    INSERT INTO slots (doctor_id, starts_at)
    SELECT d.id, (day + make_interval(hours => h)) AT TIME ZONE 'Europe/Moscow'
    FROM doctors d,
         generate_series((now() AT TIME ZONE 'Europe/Moscow')::date + 1,
                         (now() AT TIME ZONE 'Europe/Moscow')::date + days, interval '1 day') day,
         generate_series(10, 18) h
    WHERE d.is_active AND extract(isodow FROM day) < 7
    ON CONFLICT DO NOTHING RETURNING 1)
  SELECT count(*)::int FROM ins
$$;

CREATE VIEW free_slots AS
  SELECT s.id, s.doctor_id, s.starts_at FROM slots s JOIN doctors d ON d.id = s.doctor_id
  WHERE s.is_open AND d.is_active AND s.starts_at > now()
    AND NOT EXISTS (SELECT 1 FROM appointments a WHERE a.slot_id = s.id AND a.status = 'booked');

-- Called by the agent over MCP: only creates a request
CREATE FUNCTION propose_booking(p_token uuid, p_slot bigint) RETURNS uuid
LANGUAGE sql SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
  INSERT INTO booking_requests (chat_id, slot_id)
  SELECT t.chat_id, f.id FROM chat_tokens t, free_slots f
  WHERE t.token = p_token AND t.expires_at > now() AND f.id = p_slot
  RETURNING id
$$;
CREATE FUNCTION propose_cancel(p_token uuid, p_appointment bigint) RETURNS uuid
LANGUAGE sql SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
  INSERT INTO booking_requests (chat_id, appointment_id)
  SELECT t.chat_id, a.id FROM chat_tokens t
  JOIN patients p ON p.chat_id = t.chat_id
  JOIN appointments a ON a.patient_id = p.id AND a.status = 'booked'
  WHERE t.token = p_token AND t.expires_at > now() AND a.id = p_appointment
  RETURNING id
$$;

-- Called only by the button handler; p_chat comes from the Telegram callback
CREATE FUNCTION confirm_request(p_request uuid, p_chat bigint, p_name text DEFAULT NULL, p_phone text DEFAULT NULL)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = clinic, pg_temp AS $$
DECLARE r booking_requests; pid int;
BEGIN
  SELECT * INTO r FROM booking_requests WHERE id = p_request AND chat_id = p_chat FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;
  IF r.status = 'done' THEN RETURN 'already_done'; END IF;
  IF r.expires_at <= now() THEN RETURN 'expired'; END IF;

  IF r.appointment_id IS NOT NULL THEN
    UPDATE appointments SET status = 'cancelled' WHERE id = r.appointment_id AND status = 'booked';
    UPDATE booking_requests SET status = 'done' WHERE id = r.id;
    RETURN 'cancelled';
  END IF;

  IF p_name IS NULL OR p_phone IS NULL THEN RETURN 'need_contact'; END IF;
  IF NOT EXISTS (SELECT 1 FROM free_slots WHERE id = r.slot_id) THEN RETURN 'slot_taken'; END IF;
  INSERT INTO patients (chat_id, full_name, phone) VALUES (p_chat, p_name, p_phone)
    ON CONFLICT (chat_id) DO UPDATE SET full_name = excluded.full_name, phone = excluded.phone
    RETURNING id INTO pid;
  INSERT INTO appointments (slot_id, patient_id) VALUES (r.slot_id, pid)
    ON CONFLICT (slot_id) WHERE status = 'booked' DO NOTHING;
  IF NOT FOUND THEN RETURN 'slot_taken'; END IF;
  UPDATE booking_requests SET status = 'done' WHERE id = r.id;
  RETURN 'booked';
END $$;
