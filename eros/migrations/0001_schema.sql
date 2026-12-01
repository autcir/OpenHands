-- EROS Control Plane - migrazione 0001
-- Schema, domini e funzioni comuni.
--
-- Bersaglio: PostgreSQL 17. Provato su PostgreSQL 18.6 (vedi eros/evidence/).
-- UUIDv7: generato dall'applicazione. PostgreSQL 17 non ha uuidv7() nativo; il
-- dominio eros_id verifica comunque versione e variante, quindi un id sbagliato
-- non entra nemmeno per errore.

BEGIN;

CREATE SCHEMA IF NOT EXISTS eros;

COMMENT ON SCHEMA eros IS
  'Tabelle del Control Plane EROS. Non contiene tabelle di OpenHands.';

-- Id EROS: UUID versione 7, variante RFC 4122.
CREATE DOMAIN eros.eros_id AS uuid
  CONSTRAINT eros_id_version_v7 CHECK (
    substring(lower(value::text) from 15 for 1) = '7'
  )
  CONSTRAINT eros_id_variant_rfc4122 CHECK (
    substring(lower(value::text) from 20 for 1) IN ('8', '9', 'a', 'b')
  );

COMMENT ON DOMAIN eros.eros_id IS
  'Identificativo EROS: UUIDv7. Un id upstream non ha la versione 7 e viene rifiutato.';

-- Importi: stringa decimale nel contratto, numeric qui. Mai float.
CREATE DOMAIN eros.money AS numeric(20, 6)
  CONSTRAINT money_non_negative CHECK (VALUE >= 0);

-- Timestamp con la stessa precisione dell'API (millisecondi).
CREATE DOMAIN eros.ts AS timestamptz(3);

-- Funzione comune a tutte le tabelle versionate: aggiorna updated_at e incrementa version.
CREATE OR REPLACE FUNCTION eros.touch_version() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at := now();
  NEW.version := OLD.version + 1;
  RETURN NEW;
END;
$$;

-- Verifica che un valore sia un UUIDv7 valido (usata dai test e dalle migrazioni).
CREATE OR REPLACE FUNCTION eros.is_uuidv7(candidate text) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT AS $$
  SELECT candidate ~ '^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$';
$$;

COMMIT;
