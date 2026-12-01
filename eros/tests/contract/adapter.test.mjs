// Il mapping degli stati dipende dal contratto installato dell'Agent Server:
// se upstream aggiunge o toglie uno stato, questo test fallisce invece di
// lasciare un run in uno stato che nessuno sa mappare.
import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { repoRoot, schemasDir } from "./lib/paths.mjs";

const mapping = JSON.parse(fs.readFileSync(path.join(schemasDir, "adapter-mapping.json"), "utf8"));
const machines = JSON.parse(fs.readFileSync(path.join(schemasDir, "state-machines.json"), "utf8"));
const packageJson = JSON.parse(fs.readFileSync(path.join(repoRoot, "package.json"), "utf8"));

function readUpstreamStates() {
  const file = path.join(repoRoot, mapping.upstream.enum_source);
  const source = fs.readFileSync(file, "utf8");
  const block = source.match(
    new RegExp(`export declare enum ${mapping.upstream.enum_name} \\{([\\s\\S]*?)\\n\\}`),
  );
  assert.ok(block, `enum ${mapping.upstream.enum_name} non trovato in ${mapping.upstream.enum_source}`);
  return [...block[1].matchAll(/=\s*"([^"]+)"/g)].map((match) => match[1]);
}

test("la versione del client installato e' quella fissata", () => {
  const pinned = packageJson.dependencies["@openhands/typescript-client"];
  assert.equal(pinned, mapping.upstream.version_pin);
  const installed = JSON.parse(
    fs.readFileSync(
      path.join(repoRoot, "node_modules/@openhands/typescript-client/package.json"),
      "utf8",
    ),
  );
  assert.equal(installed.version, mapping.upstream.version_pin);
});

test("ogni stato upstream ha una regola di mappatura", () => {
  const upstream = readUpstreamStates();
  assert.ok(upstream.length >= 8, `stati upstream letti: ${upstream.length}`);
  assert.deepEqual(Object.keys(mapping.map).sort(), [...upstream].sort());
});

test("ogni stato EROS di destinazione esiste nella macchina dei run", () => {
  const valid = new Set(machines.run.states);
  for (const [upstream, rule] of Object.entries(mapping.map)) {
    assert.ok(valid.has(rule.eros), `${upstream} mappato su stato inesistente ${rule.eros}`);
    assert.notEqual(rule.eros, "queued", `${upstream}: queued e' uno stato solo EROS`);
    assert.notEqual(rule.eros, "preparing", `${upstream}: preparing e' uno stato solo EROS`);
  }
});

test("finished non chiude il run: la chiusura passa dal gate delle prove", () => {
  assert.equal(mapping.map.finished.eros, "reviewing");
  assert.notEqual(mapping.map.finished.eros, "completed");
});

test("waiting_for_confirmation diventa una approvazione EROS", () => {
  assert.equal(mapping.map.waiting_for_confirmation.eros, "waiting_approval");
});

test("gli stati terminali upstream mappano su stati di errore o revisione", () => {
  assert.equal(mapping.map.error.eros, "failed");
  assert.equal(mapping.map.stuck.eros, "failed");
  assert.equal(mapping.map.stuck.retryable, true);
  assert.equal(mapping.map.deleting.eros, "cancelled");
});

test("uno stato sconosciuto non cambia il run", () => {
  assert.match(mapping.rules.mapping_precedence.join(" "), /unmapped_status/);
});
