// Percorsi condivisi dai test di contratto.
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));

export const erosRoot = path.resolve(here, "../../..");
export const repoRoot = path.resolve(erosRoot, "..");
export const schemasDir = path.join(erosRoot, "schemas");
export const openapiFile = path.join(erosRoot, "openapi", "eros-v1.yaml");
export const migrationsDir = path.join(erosRoot, "migrations");
export const schemaBaseUri = "https://eros.local/schemas/";
