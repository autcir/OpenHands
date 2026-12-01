// Forma canonica e catena di hash degli eventi.
import test from "node:test";
import assert from "node:assert/strict";
import crypto from "node:crypto";
import {
  appendEvent,
  canonicalize,
  eventHash,
  verifyChain,
} from "./lib/canonical-event.mjs";
import { uuidv7 } from "./lib/uuidv7.mjs";

const PROJECT = uuidv7();
const AT = "2026-12-01T10:00:00.000Z";

function draft(type, payload, subjectType = "project", subjectId = PROJECT) {
  return {
    event_id: uuidv7(),
    event_type: type,
    schema_version: 1,
    occurred_at: AT,
    actor: { type: "user", id: "ciro" },
    project_id: PROJECT,
    subject_type: subjectType,
    subject_id: subjectId,
    correlation_id: null,
    causation_id: null,
    payload,
  };
}

test("canonicalize: chiavi ordinate e nessuno spazio", () => {
  assert.equal(canonicalize({ b: 1, a: "x" }), '{"a":"x","b":1}');
  assert.equal(canonicalize([3, 2, 1]), "[3,2,1]");
  assert.equal(canonicalize({ nested: { z: null, a: true } }), '{"nested":{"a":true,"z":null}}');
});

test("canonicalize: un numero frazionario non ha forma canonica stabile", () => {
  assert.throws(() => canonicalize({ cost: 1.5 }), /payload_non_canonico/);
  assert.throws(() => canonicalize({ nested: [1, 2.25] }), /payload_non_canonico/);
});

test("catena: tre eventi, hash diverso per ciascuno, catena valida", () => {
  const log = [];
  appendEvent(log, draft("project.created", { slug: "eros", name: "EROS", default_branch: "main" }));
  appendEvent(log, draft("task.created", { title: "Contratto", priority: "high" }, "task", uuidv7()));
  appendEvent(log, draft("task.transitioned", { action: "start", from: "ready", to: "running" }, "task", uuidv7()));

  assert.equal(log[0].prev_hash, null);
  assert.equal(log[1].prev_hash, log[0].hash);
  assert.equal(log[2].prev_hash, log[1].hash);
  assert.equal(new Set(log.map((event) => event.hash)).size, 3);
  assert.equal(verifyChain(log).ok, true);
});

test("catena: un payload modificato invalida l'evento e tutto cio' che segue", () => {
  const log = [];
  appendEvent(log, draft("project.created", { slug: "eros", name: "EROS", default_branch: "main" }));
  appendEvent(log, draft("task.created", { title: "Contratto", priority: "high" }, "task", uuidv7()));

  log[0].payload.name = "Altra cosa";
  const result = verifyChain(log);
  assert.equal(result.ok, false);
  assert.equal(result.index, 0);
  assert.equal(result.reason, "hash_non_coerente");
});

test("catena: riordinare gli eventi rompe i legami", () => {
  const log = [];
  appendEvent(log, draft("project.created", { slug: "eros", name: "EROS", default_branch: "main" }));
  appendEvent(log, draft("repository.added", { name: "canvas", provider: "github" }, "repository", uuidv7()));

  const reordered = [log[1], log[0]];
  const result = verifyChain(reordered);
  assert.equal(result.ok, false);
  assert.equal(result.index, 0);
});

test("catena: togliere l'ultimo evento non e' rilevabile dal registro interno", () => {
  // Questo test documenta il limite: la catena prova l'ordine degli eventi
  // presenti, non che ne manchino. Serve un punto di ancoraggio esterno
  // (checkpoint firmato) per accorgersene.
  const log = [];
  appendEvent(log, draft("project.created", { slug: "eros", name: "EROS", default_branch: "main" }));
  appendEvent(log, draft("repository.added", { name: "canvas", provider: "github" }, "repository", uuidv7()));

  const truncated = log.slice(0, 1);
  assert.equal(verifyChain(truncated).ok, true);

  const checkpoint = crypto
    .createHash("sha256")
    .update(`${log.length}:${log[log.length - 1].hash}`)
    .digest("hex");
  assert.notEqual(checkpoint, `${truncated.length}:${truncated[truncated.length - 1].hash}`);
});

test("l'hash non dipende dall'ordine di inserimento delle chiavi", () => {
  const base = draft("project.created", { slug: "eros", name: "EROS", default_branch: "main" });
  const swapped = {
    ...base,
    payload: { default_branch: "main", name: "EROS", slug: "eros" },
  };
  assert.equal(eventHash(base), eventHash(swapped));
});
