// Le macchine a stati sono dichiarate in un file solo (schemas/state-machines.json)
// e devono restare allineate all'API e ai payload degli eventi.
import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { schemasDir } from "./lib/paths.mjs";
import { createValidator } from "./lib/schema-store.mjs";

const machines = JSON.parse(
  fs.readFileSync(path.join(schemasDir, "state-machines.json"), "utf8"),
);
const requests = JSON.parse(
  fs.readFileSync(path.join(schemasDir, "requests.json"), "utf8"),
);
const payloads = JSON.parse(
  fs.readFileSync(path.join(schemasDir, "event-payloads.json"), "utf8"),
);
const validator = createValidator();

function canTransition(machine, from, action, actor = "user") {
  return machine.transitions.some(
    (transition) =>
      transition.action === action &&
      transition.from.includes(from) &&
      transition.actors.includes(actor),
  );
}

function targets(machine, from, action) {
  return machine.transitions
    .filter((transition) => transition.action === action && transition.from.includes(from))
    .map((transition) => transition.to);
}

for (const [name, machine] of Object.entries(machines)) {
  if (name === "schema_version") continue;

  test(`${name}: stati, iniziale e terminali sono coerenti`, () => {
    assert.ok(machine.states.length > 0);
    assert.ok(machine.states.includes(machine.initial), "lo stato iniziale non esiste");
    for (const terminal of machine.terminal) {
      assert.ok(machine.states.includes(terminal), `terminale sconosciuto: ${terminal}`);
    }
    const reachable = new Set([machine.initial]);
    for (const transition of machine.transitions) {
      for (const from of transition.from) {
        assert.ok(machine.states.includes(from), `stato di partenza sconosciuto: ${from}`);
      }
      assert.ok(machine.states.includes(transition.to), `stato di arrivo sconosciuto: ${transition.to}`);
      assert.ok(transition.actors.length > 0, `transizione senza attori: ${transition.action}`);
    }
    // Ogni stato diverso dall'iniziale deve essere raggiungibile da qualche transizione.
    for (const transition of machine.transitions) reachable.add(transition.to);
    assert.deepEqual([...machine.states].filter((state) => !reachable.has(state)), []);
    // Uno stato terminale non ha uscite, salvo il ritorno esplicito (reopen/requeue).
    const terminalWithExit = machine.transitions
      .filter((transition) => transition.from.some((from) => machine.terminal.includes(from)))
      .map((transition) => transition.action);
    assert.deepEqual(
      terminalWithExit.sort(),
      name === "task" ? ["reopen"] : ["requeue"],
    );
  });
}

test("task: transizioni ammesse e vietate", () => {
  const task = machines.task;
  assert.equal(canTransition(task, "ready", "start"), true);
  assert.equal(canTransition(task, "todo", "start"), false);
  assert.equal(canTransition(task, "todo", "promote", "system"), true);
  assert.equal(canTransition(task, "todo", "promote", "user"), false);
  assert.equal(canTransition(task, "running", "approve"), false);
  assert.equal(canTransition(task, "review", "approve", "user"), true);
  assert.equal(canTransition(task, "review", "approve", "agent"), false);
  assert.equal(canTransition(task, "done", "cancel"), false);
  assert.deepEqual(targets(task, "ready", "start"), ["running"]);
});

test("run: transizioni ammesse e vietate", () => {
  const run = machines.run;
  assert.equal(canTransition(run, "queued", "prepare", "system"), true);
  assert.equal(canTransition(run, "queued", "start", "system"), false);
  assert.equal(canTransition(run, "preparing", "start", "system"), true);
  assert.equal(canTransition(run, "running", "complete", "system"), true);
  assert.equal(canTransition(run, "queued", "complete", "system"), false);
  assert.equal(canTransition(run, "completed", "cancel", "user"), false);
  assert.equal(canTransition(run, "failed", "requeue", "system"), true);
  assert.equal(canTransition(run, "failed", "requeue", "user"), false);
});

function divergenze(apiActions, machineTransitions) {
  const macchina = new Set(machineTransitions.map((transition) => transition.action));
  const soloApi = [...apiActions].filter((action) => !macchina.has(action)).sort();
  const soloMacchina = [...macchina].filter((action) => !apiActions.has(action)).sort();
  return { soloApi, soloMacchina };
}

test("le azioni dell'API coincidono con quelle della macchina a stati", () => {
  const apiActions = new Set(requests.definitions.task_transition.properties.action.enum);
  assert.deepEqual(divergenze(apiActions, machines.task.transitions), {
    soloApi: [],
    soloMacchina: [],
  });
});

test("una modifica incompatibile fra API e macchina a stati viene rilevata", () => {
  const complete = new Set(requests.definitions.task_transition.properties.action.enum);

  // Caso reale del 2026-12-01: `promote` era nella macchina e non nell'API.
  const senzaPromote = new Set([...complete].filter((action) => action !== "promote"));
  assert.deepEqual(divergenze(senzaPromote, machines.task.transitions), {
    soloApi: [],
    soloMacchina: ["promote"],
  });

  // Caso opposto: una azione nuova nell'API senza transizione dichiarata.
  const conAzioneInventata = new Set([...complete, "force_done"]);
  assert.deepEqual(divergenze(conAzioneInventata, machines.task.transitions), {
    soloApi: ["force_done"],
    soloMacchina: [],
  });
});

test("il payload task.transitioned accetta solo le azioni dichiarate", () => {
  const payloadActions = new Set(
    payloads.definitions["task.transitioned"].properties.action.enum,
  );
  const machineActions = new Set(machines.task.transitions.map((transition) => transition.action));
  assert.deepEqual([...payloadActions].sort(), [...machineActions].sort());
});

test("task.transitioned: da e verso seguono la macchina a stati", () => {
  const machine = machines.task;
  const definition = payloads.definitions["task.transitioned"];
  const declared = new Set(definition.properties.from.enum);
  assert.deepEqual([...declared].sort(), [...machine.states].sort());

  const schemaRef = "https://eros.local/schemas/event-payloads.json#/definitions/task.transitioned";
  for (const transition of machine.transitions) {
    for (const from of transition.from) {
      const payload = { action: transition.action, from, to: transition.to };
      const { valid, errors } = validator.validate(schemaRef, payload);
      assert.equal(valid, true, `${transition.action} ${from}->${transition.to}: ${JSON.stringify(errors)}`);
    }
  }
  // Una transizione non dichiarata (running -> done) deve restare rappresentabile
  // come payload ma non essere ammessa dalla macchina a stati.
  assert.equal(canTransition(machine, "running", "approve"), false);
});

test("run.status_changed copre tutti gli stati EROS", () => {
  const definition = payloads.definitions["run.status_changed"];
  assert.deepEqual(
    [...new Set(definition.properties.from.enum)].sort(),
    [...machines.run.states].sort(),
  );
  assert.deepEqual(
    [...new Set(definition.properties.to.enum)].sort(),
    [...machines.run.states].sort(),
  );
});
