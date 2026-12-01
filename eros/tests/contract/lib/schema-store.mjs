// Carica gli schemi JSON di eros/schemas/ in un validatore JSON Schema 2020-12.
//
// ajv 8 e' gia' nell'albero delle dipendenze (dipendenza transitiva di
// electron-builder, vedi eros/DEPENDENCY_GRAPH.md). Non aggiungiamo un pacchetto:
// se sparisce, questi test falliscono con un messaggio esplicito invece di
// saltare in silenzio.
import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";
import { schemasDir, schemaBaseUri } from "./paths.mjs";

const require = createRequire(import.meta.url);

function loadAjv2020() {
  const candidates = [
    "ajv/dist/2020.js",
    "app-builder-lib/node_modules/ajv/dist/2020.js",
  ];
  for (const candidate of candidates) {
    try {
      const mod = require(candidate);
      const Ajv2020 = mod.default ?? mod;
      return new Ajv2020({ strict: false, allErrors: true, validateFormats: false });
    } catch {
      // prova il candidato successivo
    }
  }
  throw new Error(
    "ajv 8 non trovato: i test di contratto richiedono ajv/dist/2020.js gia' presente nel lockfile",
  );
}

export function loadSchemaDocuments() {
  const documents = new Map();
  for (const name of fs.readdirSync(schemasDir).sort()) {
    if (!name.endsWith(".json")) continue;
    const file = path.join(schemasDir, name);
    const document = JSON.parse(fs.readFileSync(file, "utf8"));
    if (typeof document.$id !== "string" || !document.$id.startsWith(schemaBaseUri)) {
      continue;
    }
    documents.set(document.$id, { name, document });
  }
  return documents;
}

export function createValidator() {
  const ajv = loadAjv2020();
  const documents = loadSchemaDocuments();
  for (const [uri, { document }] of documents) {
    ajv.addSchema(document, uri);
  }

  return {
    documents,
    validate(ref, data) {
      let validateFn;
      try {
        validateFn = ajv.getSchema(ref) ?? ajv.compile({ $ref: ref });
      } catch (error) {
        throw new Error(`schema non compilabile ${ref}: ${error.message}`);
      }
      const valid = validateFn(data);
      return { valid, errors: validateFn.errors ?? [] };
    },
    compile(schema) {
      return ajv.compile(schema);
    },
  };
}

export function formatErrors(errors) {
  return errors
    .map((error) => `${error.instancePath || "/"} ${error.message}`)
    .join("; ");
}
