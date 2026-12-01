-- EROS Control Plane - migrazione 0004
-- Idempotenza delle scritture e permessi minimi.

BEGIN;

CREATE TABLE eros.idempotency_keys (
  key              text    NOT NULL PRIMARY KEY,
  method           text    NOT NULL,
  path             text    NOT NULL,
  body_sha256      text    NOT NULL,
  state            text    NOT NULL DEFAULT 'in_progress',
  response_status  integer,
  response_body    jsonb,
  created_at       eros.ts NOT NULL DEFAULT now(),
  completed_at     eros.ts,
  expires_at       eros.ts NOT NULL,

  CONSTRAINT idempotency_state CHECK (state IN ('in_progress', 'completed')),
  CONSTRAINT idempotency_body_sha256 CHECK (body_sha256 ~ '^sha256:[0-9a-f]{64}$'),
  CONSTRAINT idempotency_completed_consistent CHECK (
    (state = 'completed') = (response_status IS NOT NULL AND completed_at IS NOT NULL)
  ),
  CONSTRAINT idempotency_expiry_after_creation CHECK (expires_at > created_at)
);

CREATE INDEX idempotency_expiry_idx ON eros.idempotency_keys (expires_at);

-- Ruolo applicativo: nessun permesso di modifica sul registro eventi.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'eros_app') THEN
    BEGIN
      CREATE ROLE eros_app NOLOGIN;
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE NOTICE 'eros_app non creata: servono privilegi di creazione ruolo';
    END;
  END IF;
END;
$$;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'eros_app') THEN
    GRANT USAGE ON SCHEMA eros TO eros_app;
    GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA eros TO eros_app;
    GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA eros TO eros_app;
    REVOKE UPDATE, DELETE, TRUNCATE ON eros.events FROM eros_app;
    REVOKE UPDATE, DELETE, TRUNCATE ON eros.evidence FROM eros_app;
    REVOKE UPDATE, DELETE ON eros.outbox FROM eros_app;
  END IF;
END;
$$;

COMMIT;
