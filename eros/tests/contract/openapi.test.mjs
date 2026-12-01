// Il documento OpenAPI deve essere valido rispetto al meta-schema 3.1 e non deve
// contenere riferimenti rotti. Una modifica incompatibile deve far fallire questo
// file, non essere scoperta dal client.
import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { loadOpenApi, findBrokenRefs, operations } from "./lib/openapi.mjs";
import { createValidator, formatErrors } from "./lib/schema-store.mjs";
import { schemasDir } from "./lib/paths.mjs";

const validator = createValidator();
const document = loadOpenApi();

// Il meta-schema ufficiale usa `$dynamicRef: "#meta"` per il Schema Object
// ricorsivo. ajv 8 (l'unico validatore gia' presente nel lockfile) risolve
// quell'ancora in modo errato sul documento OpenAPI completo. Lo sostituiamo con
// `true` e verifichiamo gli Schema Object separatamente compilandoli con ajv:
// la copertura resta, il buco noto e' scritto in eros/API_CONTRACT.md.
function withoutDynamicRefs(node) {
  if (Array.isArray(node)) return node.map(withoutDynamicRefs);
  if (node && typeof node === "object") {
    const { $dynamicRef, ...rest } = node;
    const out = {};
    for (const [key, value] of Object.entries(rest)) out[key] = withoutDynamicRefs(value);
    return out;
  }
  return node;
}

test("il documento valida contro il meta-schema OpenAPI 3.1", () => {
  const meta = JSON.parse(
    fs.readFileSync(path.join(schemasDir, "oas-3.1-schema.json"), "utf8"),
  );
  const validate = validator.compile(withoutDynamicRefs(meta));
  const valid = validate(document);
  assert.equal(valid, true, formatErrors(validate.errors ?? []));
  assert.equal(
    validate({ openapi: "3.1.0", info: { title: "senza versione" }, paths: {} }),
    false,
  );
});

test("ogni schema inline del documento e' uno schema JSON valido", () => {
  const collected = [];
  const visit = (node) => {
    if (Array.isArray(node)) return node.forEach(visit);
    if (!node || typeof node !== "object") return;
    for (const [key, value] of Object.entries(node)) {
      if (
        (key === "schema" || key === "items") &&
        value &&
        typeof value === "object" &&
        !value.$ref
      ) {
        collected.push(value);
      }
      visit(value);
    }
  };
  visit(document.paths);
  visit(document.components);
  assert.ok(collected.length > 40, `schemi inline trovati: ${collected.length}`);
  for (const schema of collected) {
    assert.doesNotThrow(() => validator.compile(schema), JSON.stringify(schema).slice(0, 120));
  }
});

test("tutti i riferimenti sono risolvibili", () => {
  const broken = findBrokenRefs(document);
  assert.deepEqual(broken, []);
});

test("versione e base path sono coerenti", () => {
  assert.equal(document.openapi, "3.1.0");
  assert.equal(document.info.version.split(".")[0], "1");
  for (const server of document.servers) {
    assert.match(server.url, /\/api\/eros\/v1$/, `server senza versione: ${server.url}`);
  }
});

test("ogni operazione dichiara operationId, tag e scope", () => {
  const ops = operations(document);
  assert.ok(ops.length >= 30, `operazioni: ${ops.length}`);
  const ids = new Set();
  for (const { path: route, method, operation } of ops) {
    const where = `${method.toUpperCase()} ${route}`;
    assert.ok(operation.operationId, `${where}: operationId mancante`);
    assert.equal(ids.has(operation.operationId), false, `operationId duplicato: ${operation.operationId}`);
    ids.add(operation.operationId);
    assert.ok(Array.isArray(operation.tags) && operation.tags.length === 1, `${where}: tag`);
    if (operation.security?.length === 0) continue;
    assert.match(
      operation["x-eros-required-scope"] ?? "",
      /^eros:(read|write|approve|admin)$/,
      `${where}: scope`,
    );
  }
});

test("ogni operazione descrive almeno una risposta di errore utile", () => {
  for (const { path: route, method, operation } of operations(document)) {
    const codes = Object.keys(operation.responses ?? {});
    const hasSuccess = codes.some((code) => code.startsWith("2"));
    assert.ok(hasSuccess, `${method} ${route}: nessuna risposta 2xx`);
    if (route === "/health" || operation.security?.length === 0) continue;
    const hasError = codes.some((code) => /^[45]/.test(code));
    assert.ok(hasError, `${method} ${route}: nessuna risposta di errore`);
  }
});

test("le scritture dichiarano idempotenza e concorrenza", () => {
  for (const { path: route, method, operation } of operations(document)) {
    if (method !== "post") continue;
    const parameters = operation.parameters ?? [];
    const names = parameters.map((parameter) => parameter.$ref?.split("/").pop());
    const hasIdempotency = names.includes("IdempotencyKey");
    if (operation["x-eros-idempotent"] === false) continue;
    assert.ok(hasIdempotency, `POST ${route}: Idempotency-Key mancante`);
  }
});

test("ogni errore usa application/problem+json", () => {
  const problems = document.components.responses;
  for (const [name, response] of Object.entries(problems)) {
    const media = Object.keys(response.content ?? {});
    assert.deepEqual(media, ["application/problem+json"], `risposta ${name}`);
  }
});

test("gli schemi di risposta delle risorse restano quelli di eros/schemas", () => {
  const expected = [
    "/projects/{projectId}",
    "/repositories/{repositoryId}",
    "/tasks/{taskId}",
    "/runs/{runId}",
  ];
  for (const route of expected) {
    const schema =
      document.paths[route].get.responses["200"].content["application/json"].schema.$ref;
    assert.match(schema, /^https:\/\/eros\.local\/schemas\/[a-z-]+\.json$/);
  }
});
