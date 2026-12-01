// Gli schemi sono la fonte normativa: qui si verifica che accettino i documenti
// validi e rifiutino quelli che il contratto dichiara non ammessi.
import test from "node:test";
import assert from "node:assert/strict";
import { createValidator, formatErrors } from "./lib/schema-store.mjs";
import { uuidv7 } from "./lib/uuidv7.mjs";
import { schemaBaseUri } from "./lib/paths.mjs";

const validator = createValidator();
const ref = (name, pointer = "") =>
  `${schemaBaseUri}${name}${pointer ? `#${pointer}` : ""}`;

const AT = "2026-12-01T10:00:00.000Z";
const ID = uuidv7();

function expectValid(schemaRef, data, label) {
  const { valid, errors } = validator.validate(schemaRef, data);
  assert.equal(valid, true, `${label}: ${formatErrors(errors)}`);
}

function expectInvalid(schemaRef, data, label, pattern) {
  const { valid, errors } = validator.validate(schemaRef, data);
  assert.equal(valid, false, `${label}: doveva essere rifiutato`);
  if (pattern) {
    const text = formatErrors(errors);
    assert.match(text, pattern, `${label}: errore inatteso ${text}`);
  }
}

const project = {
  id: ID,
  slug: "eros-dev-studio",
  name: "EROS Dev Studio",
  goal: "Un progetto per ogni repository.",
  status: "active",
  default_branch: "main",
  settings: {
    require_evidence: true,
    max_run_cost_usd: "12.500000",
    worktree_retention_hours: 72,
  },
  created_at: AT,
  updated_at: AT,
  archived_at: null,
  version: 1,
};

test("project: documento valido", () => {
  expectValid(ref("project.json"), project, "project");
});

test("project: id non UUIDv7 rifiutato", () => {
  expectInvalid(
    ref("project.json"),
    { ...project, id: "3f2504e0-4f89-41d3-9a0c-0305e82c3301" },
    "project uuidv4",
    /pattern/,
  );
});

test("project: campo sconosciuto rifiutato", () => {
  expectInvalid(
    ref("project.json"),
    { ...project, owner: "ciro" },
    "project additionalProperties",
    /additional properties/,
  );
});

test("project: archiviato senza archived_at rifiutato", () => {
  expectInvalid(
    ref("project.json"),
    { ...project, status: "archived" },
    "project archived",
    /archived_at/,
  );
});

test("money: sette decimali rifiutati, sei ammessi", () => {
  expectValid(ref("common.json", "/definitions/money"), "0.123456", "money 6 decimali");
  expectInvalid(ref("common.json", "/definitions/money"), "0.1234567", "money 7 decimali", /pattern/);
  expectInvalid(ref("common.json", "/definitions/money"), 12.5, "money numero", /string/);
});

test("timestamp: senza Z rifiutato", () => {
  expectInvalid(
    ref("common.json", "/definitions/timestamp"),
    "2026-12-01T10:00:00+01:00",
    "timestamp offset",
    /pattern/,
  );
});

test("repository: provider local vuole local_path", () => {
  const repository = {
    id: uuidv7(),
    project_id: ID,
    name: "canvas",
    provider: "local",
    default_branch: "main",
    status: "active",
    created_at: AT,
    updated_at: AT,
    archived_at: null,
    version: 1,
  };
  expectInvalid(ref("repository.json"), repository, "repository local senza path");
  expectValid(
    ref("repository.json"),
    { ...repository, local_path: "/srv/repos/canvas" },
    "repository local con path",
  );
});

test("task: running senza assegnatario rifiutato", () => {
  const task = {
    id: uuidv7(),
    project_id: ID,
    title: "Scrivere il contratto",
    status: "todo",
    priority: "normal",
    requires_evidence: true,
    created_at: AT,
    updated_at: AT,
    closed_at: null,
    version: 1,
  };
  expectValid(ref("task.json"), task, "task todo");
  expectInvalid(
    ref("task.json"),
    { ...task, status: "running" },
    "task running senza agente",
    /assignee_agent_id/,
  );
  expectInvalid(
    ref("task.json"),
    { ...task, status: "done" },
    "task done senza closed_at",
    /closed_at/,
  );
});

test("run: failed senza errore rifiutato", () => {
  const run = {
    id: uuidv7(),
    project_id: ID,
    task_id: null,
    repository_id: uuidv7(),
    agent_id: uuidv7(),
    workspace_id: null,
    status: "queued",
    system: "system1",
    conversation_id: null,
    agent_server_host: null,
    created_at: AT,
    started_at: null,
    ended_at: null,
    cost_usd: "0",
    tokens_in: 0,
    tokens_out: 0,
    error: null,
    version: 1,
  };
  expectValid(ref("run.json"), run, "run queued");
  expectInvalid(
    ref("run.json"),
    { ...run, status: "failed", ended_at: AT },
    "run failed senza errore",
    /error/,
  );
  expectInvalid(
    ref("run.json"),
    { ...run, status: "completed" },
    "run completed senza ended_at",
    /ended_at/,
  );
});

test("approval: decisa senza decided_by rifiutata", () => {
  const approval = {
    id: uuidv7(),
    project_id: ID,
    subject_type: "run",
    subject_id: uuidv7(),
    kind: "deploy",
    status: "pending",
    requested_by: { type: "agent", id: "planner" },
    decided_by: null,
    reason: null,
    request_payload: {},
    expires_at: AT,
    created_at: AT,
    decided_at: null,
    version: 1,
  };
  expectValid(ref("approval.json"), approval, "approval pending");
  expectInvalid(
    ref("approval.json"),
    { ...approval, status: "approved" },
    "approval approved senza decider",
    /decided_by/,
  );
});

test("evidence: checksum obbligatorio e in forma sha256", () => {
  const evidence = {
    id: uuidv7(),
    project_id: ID,
    run_id: uuidv7(),
    task_id: null,
    kind: "test",
    uri: "eros/evidence/baseline-run.txt",
    checksum: `sha256:${"a".repeat(64)}`,
    summary: "lint e test verdi",
    created_at: AT,
  };
  expectValid(ref("evidence.json"), evidence, "evidence");
  expectInvalid(
    ref("evidence.json"),
    { ...evidence, checksum: "sha256:abc" },
    "evidence checksum corto",
    /pattern/,
  );
});

test("event: envelope valido e payload libero ma tipizzato", () => {
  const event = {
    event_id: uuidv7(),
    seq: 1,
    event_type: "project.created",
    schema_version: 1,
    occurred_at: AT,
    recorded_at: AT,
    actor: { type: "user", id: "ciro" },
    project_id: ID,
    subject_type: "project",
    subject_id: ID,
    correlation_id: null,
    causation_id: null,
    payload: { slug: "eros-dev-studio", name: "EROS", default_branch: "main" },
    prev_hash: null,
    hash: `sha256:${"b".repeat(64)}`,
  };
  expectValid(ref("event.json"), event, "event");
  expectInvalid(
    ref("event.json"),
    { ...event, event_type: "ProjectCreated" },
    "event_type senza punto",
    /pattern/,
  );
  expectInvalid(ref("event.json"), { ...event, seq: 0 }, "seq zero", /seq must be/);
});

test("ogni event_type documentato ha uno schema di payload", () => {
  const payloads = validator.documents.get(ref("event-payloads.json")).document;
  const declared = Object.keys(payloads.definitions);
  assert.ok(declared.length >= 20, `tipi dichiarati: ${declared.length}`);
  for (const type of declared) {
    assert.match(type, /^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$/, `tipo non valido: ${type}`);
  }
});
