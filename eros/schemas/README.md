# Schemi EROS

| File | Cosa contiene |
| --- | --- |
| `common.json` | tipi condivisi: UUIDv7, timestamp, money, slug, attore, problema, codici di errore |
| `project.json` | risorsa Project |
| `repository.json` | risorsa Repository |
| `task.json` | risorsa Task |
| `run.json` | risorsa Run |
| `approval.json` | risorsa Approval |
| `event.json` | envelope di un evento |
| `event-payloads.json` | un payload per ogni `event_type` ammesso |
| `evidence.json` | risorsa Evidence |
| `support.json` | workspace, profilo agente, policy, dipendenza, decisione, budget |
| `requests.json` | corpi in ingresso, senza `id` né timestamp |
| `state-machines.json` | stati e transizioni di task e run (non è uno schema JSON) |
| `adapter-mapping.json` | mappatura degli stati OpenHands (non è uno schema JSON) |
| `oas-3.1-schema.json` | meta-schema ufficiale OpenAPI 3.1 |

Gli schemi dichiarano `$schema` 2020-12 e un `$id` sotto `https://eros.local/schemas/`. I riferimenti fra file
usano quell'URI, così lo stesso schema vale per l'API, per i test e per un futuro generatore di client.

`$ref: "https://eros.local/schemas/task.json"` è un URI simbolico: non c'è un server. Il validatore registra i file
locali con lo stesso `$id` e risolve in memoria.

## Provenienza di `oas-3.1-schema.json`

Copia del meta-schema ufficiale OpenAPI 3.1.0, scaricato il 2026-12-01 da
`https://spec.openapis.org/oas/3.1/schema/2022-10-07` (sha256
`da01ba28852cac0de53893797cb8d1942bc3b05084f526dcc216717dec314ed0`).

Autore: OpenAPI Initiative. Licenza: Apache 2.0. Il file è incluso senza modifiche per rendere la validazione
riproducibile senza rete. La deviazione applicata al momento della compilazione (sostituzione di `$dynamicRef`) è
nel codice dei test, non nel file.
