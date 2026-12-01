-- EROS Control Plane - migrazione 0003
-- Registro eventi append-only con catena di hash applicata dal database.

BEGIN;

CREATE TABLE eros.events (
  seq             bigint      PRIMARY KEY,
  event_id        eros.eros_id NOT NULL UNIQUE,
  project_id      eros.eros_id REFERENCES eros.projects (id) ON DELETE RESTRICT,
  event_type      text        NOT NULL,
  schema_version  integer     NOT NULL DEFAULT 1,
  occurred_at     eros.ts     NOT NULL,
  recorded_at     eros.ts     NOT NULL DEFAULT now(),
  actor_type      text        NOT NULL,
  actor_id        text        NOT NULL,
  actor_display   text,
  subject_type    text        NOT NULL,
  subject_id      eros.eros_id,
  correlation_id  eros.eros_id,
  causation_id    eros.eros_id,
  payload         jsonb       NOT NULL,
  prev_hash       text,
  hash            text        NOT NULL,

  CONSTRAINT events_type_format CHECK (event_type ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
  CONSTRAINT events_schema_version CHECK (schema_version >= 1),
  CONSTRAINT events_actor_type CHECK (actor_type IN ('user', 'agent', 'system')),
  CONSTRAINT events_actor_id_len CHECK (char_length(actor_id) BETWEEN 1 AND 128),
  CONSTRAINT events_subject_type CHECK (
    subject_type IN ('project', 'repository', 'task', 'run', 'approval',
                     'evidence', 'policy', 'agent', 'system')
  ),
  CONSTRAINT events_hash_format CHECK (hash ~ '^sha256:[0-9a-f]{64}$'),
  CONSTRAINT events_prev_hash_format CHECK (
    prev_hash IS NULL OR prev_hash ~ '^sha256:[0-9a-f]{64}$'
  ),
  CONSTRAINT events_seq_first CHECK (
    (seq = 1 AND prev_hash IS NULL) OR (seq > 1 AND prev_hash IS NOT NULL)
  )
);

CREATE INDEX events_project_seq_idx ON eros.events (project_id, seq);
CREATE INDEX events_subject_idx ON eros.events (subject_type, subject_id, seq);
CREATE INDEX events_type_seq_idx ON eros.events (event_type, seq);
CREATE INDEX events_correlation_idx ON eros.events (correlation_id) WHERE correlation_id IS NOT NULL;

-- Il payload deve essere rappresentabile in forma canonica stabile: niente numeri
-- frazionari, che JSON non scrive in modo univoco.
CREATE OR REPLACE FUNCTION eros.jsonb_is_canonical(value jsonb) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE
  kind  text := jsonb_typeof(value);
  child jsonb;
  key   text;
BEGIN
  IF kind = 'number' THEN
    RETURN position('.' in value::text) = 0 AND position('e' in lower(value::text)) = 0;
  ELSIF kind = 'array' THEN
    FOR child IN SELECT jsonb_array_elements(value) LOOP
      IF NOT eros.jsonb_is_canonical(child) THEN
        RETURN false;
      END IF;
    END LOOP;
    RETURN true;
  ELSIF kind = 'object' THEN
    FOR key, child IN SELECT * FROM jsonb_each(value) LOOP
      IF NOT eros.jsonb_is_canonical(child) THEN
        RETURN false;
      END IF;
    END LOOP;
    RETURN true;
  END IF;
  RETURN true;
END;
$$;

ALTER TABLE eros.events
  ADD CONSTRAINT events_payload_canonical CHECK (eros.jsonb_is_canonical(payload));

-- Assegna seq e lega l'evento all'ultimo hash. Il lock consultivo serializza gli
-- inserimenti: due scrittori concorrenti non possono leggere la stessa testa.
CREATE OR REPLACE FUNCTION eros.events_link_chain() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  head_hash text;
  head_seq  bigint;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('eros.events.chain'));

  SELECT hash, seq INTO head_hash, head_seq
    FROM eros.events
   ORDER BY seq DESC
   LIMIT 1;

  IF head_seq IS NULL THEN
    IF NEW.prev_hash IS NOT NULL THEN
      RAISE EXCEPTION 'events.chain_head: il primo evento deve avere prev_hash nullo'
        USING ERRCODE = '23514';
    END IF;
    NEW.seq := 1;
  ELSE
    IF NEW.prev_hash IS DISTINCT FROM head_hash THEN
      RAISE EXCEPTION 'events.chain_head: prev_hash non corrisponde alla testa %', head_seq
        USING ERRCODE = '23514';
    END IF;
    NEW.seq := head_seq + 1;
  END IF;

  NEW.recorded_at := now();
  RETURN NEW;
END;
$$;

CREATE TRIGGER events_chain BEFORE INSERT ON eros.events
  FOR EACH ROW EXECUTE FUNCTION eros.events_link_chain();

CREATE OR REPLACE FUNCTION eros.reject_mutation() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'events.append_only: % non ammesso su %', TG_OP, TG_TABLE_NAME
    USING ERRCODE = '23514';
END;
$$;

CREATE TRIGGER events_no_update BEFORE UPDATE ON eros.events
  FOR EACH ROW EXECUTE FUNCTION eros.reject_mutation();
CREATE TRIGGER events_no_delete BEFORE DELETE ON eros.events
  FOR EACH ROW EXECUTE FUNCTION eros.reject_mutation();

-- Le prove sono immutabili come gli eventi: si aggiungono, non si riscrivono.
CREATE TRIGGER evidence_no_update BEFORE UPDATE ON eros.evidence
  FOR EACH ROW EXECUTE FUNCTION eros.reject_mutation();
CREATE TRIGGER evidence_no_delete BEFORE DELETE ON eros.evidence
  FOR EACH ROW EXECUTE FUNCTION eros.reject_mutation();

-- Outbox transazionale: l'evento e la sua pubblicazione nascono nella stessa
-- transazione. Un dispatcher legge le righe non pubblicate e le consegna.
CREATE TABLE eros.outbox (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_id      eros.eros_id NOT NULL REFERENCES eros.events (event_id) ON DELETE RESTRICT,
  topic         text    NOT NULL,
  payload       jsonb   NOT NULL,
  created_at    eros.ts NOT NULL DEFAULT now(),
  published_at  eros.ts,
  attempts      integer NOT NULL DEFAULT 0,
  last_error    text,

  CONSTRAINT outbox_attempts_non_negative CHECK (attempts >= 0)
);

CREATE INDEX outbox_pending_idx ON eros.outbox (created_at) WHERE published_at IS NULL;
CREATE UNIQUE INDEX outbox_event_topic_key ON eros.outbox (event_id, topic);

COMMIT;
