# Contratto API `/api/eros/v1`

Fonte normativa: `eros/openapi/eros-v1.yaml` (OpenAPI 3.1). Gli schemi delle risorse stanno in `eros/schemas/` e
sono riferiti dal documento. Questo file spiega le scelte e i casi che il YAML non racconta.

## 1. Convenzioni

| Voce | Regola |
| --- | --- |
| Base path | `/api/eros/v1` |
| Versionamento | major nell'URL; rotture in `v2`, mai dentro `v1` |
| Identificativi | UUIDv7 generati dal servizio |
| Timestamp | RFC 3339 UTC con suffisso `Z`, millisecondi |
| Importi | stringa decimale con massimo 6 cifre (`"12.500000"`), mai numero JSON |
| Errori | `application/problem+json` (RFC 9457) con `code` e `trace_id` |
| Paginazione | cursore opaco, `limit` massimo 100 |
| Scritture | `Idempotency-Key` obbligatoria, validità 24 ore |
| Aggiornamenti | `If-Match` obbligatoria con `ETag` corrente |
| Correlazione | `trace_id` nella risposta e nell'errore, `X-Request-Id` in ogni risposta |

Il numero di operazioni è 34 su 24 percorsi. Ogni operazione dichiara `operationId` stabile, un tag e
`x-eros-required-scope`, tranne `GET /health`: quella è pubblica (`security: []`) perché serve al controllo di
vita prima che un token esista. Il test `openapi.test.mjs` lo prevede esplicitamente.

## 2. Endpoint

### Progetti

| Metodo | Percorso | Codici | Note |
| --- | --- | --- | --- |
| GET | `/projects` | 200, 400, 401, 403, 429 | filtri `status`, `sort`; cursore |
| POST | `/projects` | 201, 200, 400, 401, 403, 409, 422, 429 | 200 = replica da chiave già usata |
| GET | `/projects/{id}` | 200, 401, 403, 404 | |
| PATCH | `/projects/{id}` | 200, 400, 404, 412, 422 | `If-Match` |
| POST | `/projects/{id}/archive` | 200, 404, 409, 412 | |

### Repository

| Metodo | Percorso | Codici |
| --- | --- | --- |
| GET | `/projects/{projectId}/repositories` | 200, 404 |
| POST | `/projects/{projectId}/repositories` | 201, 404, 409, 422 |
| GET | `/repositories/{id}` | 200, 404 |
| PATCH | `/repositories/{id}` | 200, 404, 412 |
| POST | `/repositories/{id}/archive` | 200, 404, 409, 412 |

### Task

| Metodo | Percorso | Codici |
| --- | --- | --- |
| GET | `/projects/{projectId}/tasks` | 200, 404 |
| POST | `/projects/{projectId}/tasks` | 201, 404, 409, 422 |
| GET | `/tasks/{id}` | 200, 404 |
| PATCH | `/tasks/{id}` | 200, 404, 412, 422 |
| POST | `/tasks/{id}/transitions` | 200, 404, 409, 412 |
| GET | `/tasks/{id}/dependencies` | 200, 404 |
| POST | `/tasks/{id}/dependencies` | 201, 404, 409, 422 |
| DELETE | `/tasks/{id}/dependencies/{dependsOnTaskId}` | 204, 404 |

### Run

| Metodo | Percorso | Codici | Note |
| --- | --- | --- | --- |
| GET | `/projects/{projectId}/runs` | 200, 404 | filtri `status`, `task_id` |
| POST | `/projects/{projectId}/runs` | 202, 404, 409, 422, 503 | risponde subito, esecuzione dopo |
| GET | `/runs/{id}` | 200, 404 | |
| POST | `/runs/{id}/cancel` | 200, 404, 409, 412, 504 | attende conferma dall'Agent Server |
| GET | `/runs/{id}/evidence` | 200, 404 | |
| POST | `/runs/{id}/evidence` | 201, 404, 409, 422 | |

### Approvazioni

| Metodo | Percorso | Codici |
| --- | --- | --- |
| GET | `/projects/{projectId}/approvals` | 200, 404 |
| POST | `/projects/{projectId}/approvals` | 201, 404, 422 |
| GET | `/approvals/{id}` | 200, 404 |
| POST | `/approvals/{id}/decision` | 200, 403, 404, 409, 412 |

### Eventi

| Metodo | Percorso | Codici | Note |
| --- | --- | --- | --- |
| GET | `/projects/{projectId}/events` | 200, 400, 404 | `after_seq`, `event_type`, `subject_id` |
| GET | `/projects/{projectId}/events/stream` | 200, 404 | Server-Sent Events, `Last-Event-ID` |
| GET | `/events/{eventId}` | 200, 404 | |
| GET | `/events/verify` | 200, 401 | ricalcola la catena |

### Sistema

| Metodo | Percorso | Codici |
| --- | --- | --- |
| GET | `/health` | 200, 503 |
| GET | `/meta` | 200, 401 |

## 3. Corpo di errore

`application/problem+json`, RFC 9457, con tre campi nostri: `code`, `trace_id`, `errors[]`.

```json
{
  "type": "https://eros.local/problems/task-invalid-transition",
  "title": "Transizione non ammessa",
  "status": 409,
  "detail": "Da 'todo' l'azione 'approve' non è prevista.",
  "instance": "/api/eros/v1/tasks/0192f000-0000-7000-8000-000000000031/transitions",
  "code": "task.invalid_transition",
  "trace_id": "b1f0c2a4e5d6",
  "errors": [{ "pointer": "/action", "detail": "valore non ammesso", "code": "enum" }]
}
```

Il `code` è stabile e documentato: un client può ramificare su quello, non sul testo. L'elenco completo è
l'enum `errorCode` in `eros/schemas/common.json`.

I codici sono raggruppati per famiglia: `validation.*`, `auth.*`, `resource.*`, `project.*`, `repository.*`,
`task.*`, `run.*`, `approval.*`, `evidence.*`, `concurrency.*`, `idempotency.*`, `adapter.*`, `internal.*`.

## 4. Paginazione, filtri, ordinamento

La risposta di un elenco è sempre:

```json
{ "items": [], "next_cursor": null, "has_more": false }
```

Il cursore è opaco: codifica l'ultima chiave di ordinamento e l'ordinamento stesso. Ripetere un cursore con un
`sort` diverso risponde `400 validation.invalid_query` invece di restituire una pagina incoerente.

`has_more` esiste perché un client possa fermarsi senza fare una richiesta in più.

Filtri ammessi, per risorsa:

| Risorsa | Filtri |
| --- | --- |
| Project | `status`, `sort` (`created_at`, `-created_at`, `name`, `-name`) |
| Repository | `status` |
| Task | `status`, `priority`, `assignee_agent_id`, `sort` |
| Run | `status`, `task_id` |
| Approval | `status`, `subject_id` |
| Event | `after_seq`, `event_type` (prefisso con `*`), `subject_id` |

Nessun filtro libero, nessuna espressione SQL dal client.

## 5. Idempotenza

Ogni `POST` con effetti richiede `Idempotency-Key` (8..128 caratteri, `[A-Za-z0-9._:-]`).

| Situazione | Risposta |
| --- | --- |
| Chiave nuova | esegue, salva risposta, `201`/`202` |
| Chiave già usata, stesso metodo, percorso e corpo | replica la risposta, header `Idempotent-Replayed: true` |
| Chiave già usata con corpo diverso | `409 idempotency.key_reused` |
| Chiave in corso di esecuzione | `409 idempotency.in_progress` con `Retry-After` |
| Dopo 24 ore | la chiave scade, la richiesta è nuova |

L'impronta del corpo è `sha256` del JSON canonico: due client che inviano lo stesso oggetto con le chiavi in
ordine diverso ottengono la stessa impronta.

## 6. Concorrenza

`PATCH` e le transizioni richiedono `If-Match: "v3"`. Il servizio esegue l'aggiornamento con
`WHERE id = $1 AND version = $2` e risponde:

| Esito | Risposta |
| --- | --- |
| Una riga aggiornata | `200` con il nuovo `ETag` |
| Zero righe | `412 concurrency.version_mismatch` |
| `If-Match` assente | `428` (il documento lo dichiara obbligatorio; il client non deve indovinare) |
| Risorsa assente | `404`, non `412` |

Il client corretto rilegge la risorsa e riapplica la modifica. Non c'è merge automatico: due modifiche allo
stesso campo non si sommano.

## 7. Validazione

Tre livelli, con risposte diverse:

1. **Sintassi e forma**: validazione contro lo schema JSON della richiesta. Errore `400 validation.invalid_body`
   con `errors[]` puntato ai campi (JSON Pointer).
2. **Regole di dominio**: transizioni, dipendenze, unicità, coerenza fra campi. Errore `409` o `422` con codice
   specifico.
3. **Vincoli del database**: ultima rete. Se scatta un vincolo non previsto dal servizio, la risposta è `500`
   `internal.unexpected` e l'evento finisce nei log con il `trace_id`. Un `500` è sempre un difetto nostro.

I campi sconosciuti sono rifiutati (`additionalProperties: false`) perché un client che invia `owner` a un
progetto deve scoprire l'errore subito, non fra sei mesi.

## 8. Autorizzazioni

| Scope | Consente |
| --- | --- |
| `eros:read` | tutte le letture |
| `eros:write` | creazione e modifica di progetti, repository, task, run, prove, richieste di approvazione |
| `eros:approve` | decisione di una approvazione |
| `eros:admin` | verifica della catena eventi, operazioni di manutenzione |

Il token dichiara `project_ids`. Se è presente, ogni richiesta su un progetto fuori elenco risponde `404`, non
`403`: non si conferma l'esistenza di una risorsa che il chiamante non può vedere.

Regole che il servizio applica oltre allo scope:

- chi ha chiesto una approvazione non può deciderla (`403 approval.self_decision_forbidden`);
- chi ha eseguito un task non può approvarlo;
- un progetto archiviato non accetta nuovi run (`409 resource.archived`).

## 9. Codici HTTP usati

| Codice | Quando |
| --- | --- |
| 200 | lettura o modifica riuscita, replica idempotente |
| 201 | creazione |
| 202 | accettato e accodato (run) |
| 204 | cancellazione riuscita |
| 400 | corpo o query non validi |
| 401 | token assente o non valido |
| 403 | scope o attore non ammesso |
| 404 | risorsa inesistente o non visibile |
| 409 | conflitto con lo stato corrente |
| 412 | versione diversa da quella attesa |
| 422 | corpo valido ma non ammesso dal dominio |
| 428 | `If-Match` mancante |
| 429 | limite di richieste |
| 500 | difetto del servizio |
| 503 | dipendenza non disponibile |
| 504 | dipendenza non risponde entro il tempo massimo |

## 10. Retry

Regola per il client:

| Codice | Ritentare? | Come |
| --- | --- | --- |
| 429, 503 | sì | rispettare `Retry-After`, backoff esponenziale con jitter |
| 504 | sì | una volta, poi segnalare |
| 500 | no | è un difetto, il retry lo ripete |
| 409 `idempotency.in_progress` | sì | dopo `Retry-After`, stessa chiave |
| 412 | no | rileggere e riapplicare |
| 4xx altri | no | correggere la richiesta |

Una richiesta ritentata riusa la stessa `Idempotency-Key`. Una richiesta con chiave nuova è una richiesta nuova.

## 11. Versionamento

- Aggiungere un campo opzionale in risposta: compatibile.
- Aggiungere un campo obbligatorio in richiesta: rottura, richiede `v2`.
- Rimuovere o rinominare un campo: rottura.
- Aggiungere un valore a un enum di risposta: compatibile solo se il client ignora i valori sconosciuti. Per
  questo gli enum di stato sono chiusi e un valore nuovo è una rottura dichiarata.
- Cambiare il significato di un codice di errore: rottura.

`GET /meta` dichiara `api_version`, `event_schema_version` e la versione dell'Agent Server osservata con
l'intervallo ammesso.

## 12. Limite noto della validazione OpenAPI

Il documento valida contro il meta-schema ufficiale OpenAPI 3.1 con una deviazione dichiarata: il nodo
`$dynamicRef: "#meta"` (il Schema Object ricorsivo) viene sostituito con `true` prima della compilazione, perché
ajv 8 risolve quell'ancora in modo errato sul documento completo.

La copertura resta perché ogni Schema Object inline del documento viene compilato separatamente con ajv
(`openapi.test.mjs`, test "ogni schema inline del documento è uno schema JSON valido"). Se in futuro si aggiunge
`@hyperjump/json-schema` come dipendenza di sviluppo, la deviazione si toglie.
