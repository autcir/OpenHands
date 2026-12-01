// Forma canonica dell'evento e catena di hash.
//
// Implementazione di riferimento: il servizio deve produrre lo stesso hash. Il
// documento normativo e' eros/EVENT_CONTRACT.md, sezione 4.
import crypto from "node:crypto";

// JSON Canonicalization Scheme (RFC 8785) limitato ai tipi ammessi nel payload:
// niente numeri frazionari, quindi nessuna dipendenza da una libreria esterna.
export function canonicalize(value) {
  if (value === null) return "null";
  if (typeof value === "boolean") return value ? "true" : "false";
  if (typeof value === "number") {
    if (!Number.isInteger(value)) {
      throw new Error("payload_non_canonico: i numeri devono essere interi");
    }
    return String(value);
  }
  if (typeof value === "string") return JSON.stringify(value);
  if (Array.isArray(value)) {
    return `[${value.map((item) => canonicalize(item)).join(",")}]`;
  }
  if (typeof value === "object") {
    const keys = Object.keys(value).sort();
    const members = keys.map(
      (key) => `${JSON.stringify(key)}:${canonicalize(value[key])}`,
    );
    return `{${members.join(",")}}`;
  }
  throw new Error(`payload_non_canonico: tipo ${typeof value} non ammesso`);
}

export const EVENT_HASH_PREFIX = "eros.event.v1\n";

// Campi coperti dall'hash. `seq` e `recorded_at` sono assegnati dal database dopo
// il calcolo e non entrano: la loro coerenza e' garantita dal vincolo di catena.
export function hashableEvent(event) {
  const actor = { type: event.actor.type, id: event.actor.id };
  if (event.actor.display !== undefined && event.actor.display !== null) {
    actor.display = event.actor.display;
  }
  return {
    event_id: event.event_id,
    event_type: event.event_type,
    schema_version: event.schema_version,
    occurred_at: event.occurred_at,
    actor,
    project_id: event.project_id ?? null,
    subject_type: event.subject_type,
    subject_id: event.subject_id ?? null,
    correlation_id: event.correlation_id ?? null,
    causation_id: event.causation_id ?? null,
    payload: event.payload,
    prev_hash: event.prev_hash ?? null,
  };
}

export function eventHash(event) {
  const digest = crypto
    .createHash("sha256")
    .update(EVENT_HASH_PREFIX + canonicalize(hashableEvent(event)))
    .digest("hex");
  return `sha256:${digest}`;
}

// Aggiunge un evento a un registro in memoria. Non assegna seq: quello lo fa il
// database. Serve a dimostrare che la catena si costruisce e si verifica.
export function appendEvent(log, draft) {
  const prev = log.length === 0 ? null : log[log.length - 1].hash;
  const event = { ...draft, prev_hash: prev };
  event.hash = eventHash(event);
  log.push(event);
  return event;
}

export function verifyChain(log) {
  let prev = null;
  for (let index = 0; index < log.length; index += 1) {
    const event = log[index];
    if (event.prev_hash !== prev) {
      return { ok: false, index, reason: "prev_hash_non_coerente" };
    }
    if (eventHash(event) !== event.hash) {
      return { ok: false, index, reason: "hash_non_coerente" };
    }
    prev = event.hash;
  }
  return { ok: true, index: -1, reason: null };
}
