// Lettura del contratto OpenAPI e controllo dei riferimenti.
import fs from "node:fs";
import { createRequire } from "node:module";
import { openapiFile, schemaBaseUri } from "./paths.mjs";
import { loadSchemaDocuments } from "./schema-store.mjs";

const require = createRequire(import.meta.url);
const yaml = require("js-yaml");

export function loadOpenApi() {
  return yaml.load(fs.readFileSync(openapiFile, "utf8"));
}

export function walkRefs(node, visit, pointer = "#") {
  if (Array.isArray(node)) {
    node.forEach((item, index) => walkRefs(item, visit, `${pointer}/${index}`));
    return;
  }
  if (node === null || typeof node !== "object") return;
  if (typeof node.$ref === "string") visit(node.$ref, pointer);
  for (const [key, value] of Object.entries(node)) {
    if (key === "$ref") continue;
    walkRefs(value, visit, `${pointer}/${key}`);
  }
}

export function resolvePointer(document, pointer) {
  const parts = pointer
    .replace(/^\//, "")
    .split("/")
    .filter((part) => part.length > 0)
    .map((part) => part.replace(/~1/g, "/").replace(/~0/g, "~"));
  let current = document;
  for (const part of parts) {
    if (current === null || typeof current !== "object" || !(part in current)) {
      return { found: false };
    }
    current = current[part];
  }
  return { found: true, value: current };
}

// Restituisce l'elenco dei riferimenti non risolvibili, ciascuno con il punto del
// documento in cui compare.
export function findBrokenRefs(document) {
  const schemas = loadSchemaDocuments();
  const broken = [];

  walkRefs(document, (ref, pointer) => {
    if (ref.startsWith("#")) {
      const { found } = resolvePointer(document, ref.slice(1));
      if (!found) broken.push({ ref, pointer, reason: "riferimento interno assente" });
      return;
    }
    if (ref.startsWith(schemaBaseUri)) {
      const [uri, fragment] = ref.split("#");
      const entry = schemas.get(uri);
      if (!entry) {
        broken.push({ ref, pointer, reason: "file di schema assente" });
        return;
      }
      if (fragment) {
        const { found } = resolvePointer(entry.document, fragment);
        if (!found) {
          broken.push({ ref, pointer, reason: `frammento assente in ${entry.name}` });
        }
      }
      return;
    }
    broken.push({ ref, pointer, reason: "schema esterno non ammesso" });
  });

  return broken;
}

export function operations(document) {
  const result = [];
  for (const [pathKey, pathItem] of Object.entries(document.paths ?? {})) {
    for (const method of ["get", "post", "put", "patch", "delete"]) {
      const operation = pathItem?.[method];
      if (!operation) continue;
      result.push({ path: pathKey, method, operation, pathItem });
    }
  }
  return result;
}
