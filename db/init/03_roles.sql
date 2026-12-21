-- Role for the clinic workflows in n8n: reads tables, changes bookings only through functions
\getenv app_pw CLINIC_APP_PASSWORD
-- Roles are server-wide: created only if missing
SELECT format('CREATE ROLE clinic_app LOGIN PASSWORD %L', :'app_pw')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinic_app') \gexec
ALTER ROLE clinic_app SET search_path = clinic, public;
GRANT USAGE ON SCHEMA clinic TO clinic_app;
GRANT SELECT ON ALL TABLES IN SCHEMA clinic TO clinic_app;
GRANT INSERT ON clinic.chat_tokens, clinic.agent_log TO clinic_app;
GRANT UPDATE (reminded_at) ON clinic.appointments TO clinic_app;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA clinic FROM PUBLIC;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA clinic TO clinic_app;
