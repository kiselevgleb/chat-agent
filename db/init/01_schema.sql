CREATE EXTENSION IF NOT EXISTS vector;
CREATE SCHEMA IF NOT EXISTS clinic;
SET search_path = clinic, public;

CREATE TABLE branches (
  id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source_key text NOT NULL UNIQUE,
  name text NOT NULL, address text NOT NULL, hours text NOT NULL,
  content_hash text, is_active boolean NOT NULL DEFAULT true
);
CREATE TABLE specialties (
  id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name text NOT NULL UNIQUE
);
CREATE TABLE doctors (
  id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source_key text NOT NULL UNIQUE,
  full_name text NOT NULL,
  branch_id int REFERENCES branches,          -- NULL: branch unknown
  content_hash text, is_active boolean NOT NULL DEFAULT true
);
CREATE TABLE doctor_specialties (
  doctor_id int REFERENCES doctors ON DELETE CASCADE,
  specialty_id int REFERENCES specialties,
  PRIMARY KEY (doctor_id, specialty_id)
);
CREATE TABLE services (
  id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  branch_id int NOT NULL REFERENCES branches,
  specialty_id int REFERENCES specialties,    -- links the service to doctors
  name_key text NOT NULL,                     -- normalized name
  name text NOT NULL,
  price int NOT NULL CHECK (price >= 0),
  is_from boolean NOT NULL DEFAULT false,     -- "from" price
  price_text text NOT NULL,
  content_hash text, is_active boolean NOT NULL DEFAULT true,
  UNIQUE (branch_id, name_key)
);
CREATE TABLE slots (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  doctor_id int NOT NULL REFERENCES doctors,
  starts_at timestamptz NOT NULL,
  is_open boolean NOT NULL DEFAULT true,
  UNIQUE (doctor_id, starts_at)
);
CREATE TABLE patients (
  id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  chat_id bigint NOT NULL UNIQUE,
  full_name text NOT NULL, phone text NOT NULL
);
CREATE TABLE appointments (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  slot_id bigint NOT NULL REFERENCES slots,
  patient_id int NOT NULL REFERENCES patients,
  status text NOT NULL DEFAULT 'booked' CHECK (status IN ('booked','cancelled')),
  reminded_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX one_booking_per_slot ON appointments (slot_id) WHERE status = 'booked';

CREATE TABLE chat_tokens (                    -- used instead of chat_id in agent arguments
  token uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  chat_id bigint NOT NULL,
  expires_at timestamptz NOT NULL DEFAULT now() + interval '10 minutes'
);
CREATE TABLE booking_requests (               -- waiting for the button press
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  chat_id bigint NOT NULL,
  slot_id bigint REFERENCES slots,
  appointment_id bigint REFERENCES appointments,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','done')),
  expires_at timestamptz NOT NULL DEFAULT now() + interval '15 minutes',
  CHECK (num_nonnulls(slot_id, appointment_id) = 1)   -- booking or cancellation
);
CREATE TABLE knowledge_chunks (
  id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source text NOT NULL, chunk_no int NOT NULL,
  content text NOT NULL, content_hash text NOT NULL,
  embedding vector(1536),
  is_active boolean NOT NULL DEFAULT true,
  UNIQUE (source, chunk_no)
);
CREATE TABLE agent_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  chat_id bigint, event text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}',
  created_at timestamptz NOT NULL DEFAULT now()
);
