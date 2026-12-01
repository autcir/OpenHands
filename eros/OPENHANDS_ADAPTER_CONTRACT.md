# Contratto dell'adapter OpenHands

L'adapter è l'unico punto in cui EROS parla con OpenHands. Sostituire l'Agent Server deve significare riscrivere
`eros/adapter/` e nient'altro.

Verificato contro: `@openhands/typescript-client` 1.65.0, Agent Server 1.65.0 (minimo accettato 1.63.1), come
dichiarato in `config/defaults.json`.

## 1. Cosa l'adapter non fa

- Non decide permessi: li riceve già decisi dal Control Plane.
- Non conserva stato del dominio: la verità è in PostgreSQL.
- Non espone identificativi upstream all'esterno: li traduce.

## 2. Mappatura degli identificativi

Tabella `eros.openhands_links`, unica sede dei riferimenti esterni.

| `kind` | `external_id` | A cosa punta | Note |
| --- | --- | --- | --- |
| `project` | id del progetto OpenHands | progetto coordinato upstream | opzionale |
| `conversation` | id della conversazione | `POST /api/conversations` | un solo `conversation` per run |
| `workspace` | `working_dir` o id runtime | `GET /api/conversations/{id}/runtime` | |
| `worktree` | percorso del worktree | creato dall'Agent Server con `worktree: true` | |
| `agent_profile` | id del profilo | `agent_profile_id` della richiesta | |
| `agent_execution` | id dell'esecuzione | stato interno dell'agente | solo per diagnostica |
| `event` | id dell'evento upstream | stream eventi | usato per deduplicare |

Vincoli nel database: `(kind, external_host, external_id)` unico, e un solo `conversation` per `run_id`.

`external_host` è vuoto quando l'Agent Server è quello locale. Serve perché lo stesso id possa esistere su due
installazioni.

## 3. Operazioni dell'adapter

Interfaccia minima, sei operazioni. Ogni altra cosa che serve a EROS si costruisce sopra queste.

### 3.1 `createConversation`

| Voce | Valore |
| --- | --- |
| Upstream | `POST /api/conversations` |
| Ingresso EROS | `run_id`, `project_id`, `repository_id`, `agent_profile_id`, `instruction`, `worktree`, `secrets_ref[]` |
| Uscita EROS | `{ conversation_id, workspace_path, branch }` |
| Effetto collaterale | riga in `openhands_links` per `conversation`, `workspace`, `worktree` |
| Errori | `adapter.unavailable` (5xx o timeout), `adapter.incompatible` (versione fuori intervallo) |

Corpo inviato, nella forma verificata nel fork (`src/api/agent-server-adapter.ts`):

```json
{
  "workspace": { "kind": "LocalWorkspace", "working_dir": "/percorso/scelto" },
  "confirmation_policy": { "kind": "..." },
  "max_iterations": 100,
  "worktree": true,
  "secrets": { "GITHUB_TOKEN": { "kind": "LookupSecret", "name": "..." } },
  "tags": { "clientsource": "agentcanvas" },
  "client_tools": [],
  "agent_profile_id": "..."
}
```

`workspace.kind` vale `DockerExecutionWorkspace` con `working_dir = "/workspace"` quando il run gira in
container. Il Control Plane non inventa percorsi: li riceve dal runtime o li sceglie dentro la radice dichiarata.

`secrets` contiene solo nomi. Il valore resta nel servizio dei segreti dell'Agent Server.

### 3.2 `getConversation`

| Voce | Valore |
| --- | --- |
| Upstream | `GET /api/conversations/{id}` |
| Uscita EROS | `{ status: ConversationExecutionStatus, updated_at, runtime_status }` |
| Uso | riconciliare lo stato dopo una riconnessione |

Non è una polling continua: si usa al riavvio e quando lo stream tace.

### 3.3 `streamEvents`

| Voce | Valore |
| --- | --- |
| Upstream | WebSocket `/sockets/events/{conversationId}` |
| Uscita EROS | sequenza di `{ upstream_event_id, kind, payload, at }` |
| Riconnessione | con l'ultimo `upstream_event_id` ricevuto |
| Errori | chiusura anomala → riconnessione con backoff, poi `adapter.unavailable` |

L'adapter non traduce ogni evento upstream in un evento EROS. Traduce i cambi di stato e i momenti che contano
(`finished`, `error`, richiesta di conferma, registrazione di una prova). Il resto resta nello stream e non entra
nel registro EROS: un registro con un milione di frammenti di pensiero non è un registro di fatti.

### 3.4 `stopConversation`

| Voce | Valore |
| --- | --- |
| Upstream | cancellazione o interruzione della conversazione (l'endpoint esatto dipende dalla versione) |
| Uscita EROS | `{ confirmed: boolean, observed_status }` |
| Regola | il run passa a `cancelled` solo dopo conferma; altrimenti `504` al client |

Punto da verificare nella fase 3: il nome esatto dell'endpoint di stop nella 1.65.0 (`DELETE
/api/conversations/{id}` o equivalente). Il client espone `createConversation`, `getConversation`,
`getRuntime`, `reprovisionRuntime`, `searchEvents`, `getEvent`, `batchEvents`, `condense`, `loadPlugin`. La
cancellazione è gestita dal servizio conversazioni del fork (`AgentServerConversationService`), non dal client
tipizzato: l'adapter la riusa da lì invece di indovinare.

### 3.5 `getRuntime`

| Voce | Valore |
| --- | --- |
| Upstream | `GET /api/conversations/{id}/runtime` |
| Uscita EROS | `{ workspace_path, vscode_url, status }` |
| Uso | link all'editor, diagnostica del workspace |

L'URL di VS Code arriva da qui (o dal percorso unificato `/vscode`). EROS non costruisce un editor: apre quello.
`POST /api/conversations/{id}/runtime/reprovision` serve a ricreare il runtime quando è morto.

### 3.6 `getProjectContext`

| Voce | Valore |
| --- | --- |
| Upstream | `GET /api/conversations?ids=...` e lettura di `parent_conversation_id` |
| Uscita EROS | `{ coordinator_id, worker_ids[] }` |
| Uso | solo per il progetto OpenHands coordinato, se il progetto EROS lo usa |

## 4. Compatibilità

`GET /meta` del Control Plane dichiara:

```json
{
  "api_version": "v1",
  "event_schema_version": 1,
  "agent_server": {
    "observed_version": "1.65.0",
    "minimum_version": "1.63.1",
    "maximum_version": "1.x"
  }
}
```

Regole:

1. Se la versione osservata è sotto il minimo, l'adapter non parte (`adapter.incompatible`). Il fork Canvas ha la
   stessa regola in `compatibility.minimumAgentServer`.
2. Se è sopra il massimo testato, parte ma registra un avviso e marca il run con `observed_version`.
3. Un campo di risposta mancante che il contratto dichiara obbligatorio è `adapter.incompatible`, non un valore
   di default inventato.
4. Un valore di stato non mappato emette `integration.unmapped_status` e non cambia il run.

Il test `adapter.test.mjs` legge l'enum dal `.d.ts` installato: se upstream aggiunge uno stato, la suite fallisce
prima che il difetto arrivi in produzione.

## 5. Sostituzione futura

Requisiti perché un altro motore possa sostituire l'Agent Server:

| Requisito | Dove è garantito |
| --- | --- |
| Creare una conversazione con un workspace | contratto dell'adapter, §3.1 |
| Osservare lo stato di esecuzione | §3.2, §3.3 |
| Fermare l'esecuzione | §3.4 |
| Ottenere un URL di editor o di terminale | §3.5 |
| Elencare i progetti coordinati | §3.6 |

Se un motore non offre l'editor, `getRuntime` restituisce `vscode_url: null` e la UI nasconde l'icona. Non è una
rottura del dominio.

## 6. Errori e retry

| Situazione | Codice EROS | Retry |
| --- | --- | --- |
| Connessione rifiutata | `adapter.unavailable` | sì, backoff 1, 2, 4, 8 s, 5 tentativi |
| Timeout 30 s su `createConversation` | `adapter.unavailable` | sì, con `Idempotency-Key` del run |
| Versione fuori intervallo | `adapter.incompatible` | no |
| Risposta non conforme | `adapter.incompatible` | no |
| Stato non mappato | nessun errore, evento `integration.unmapped_status` | non applicabile |

`createConversation` è la sola chiamata non idempotente lato upstream. Per non creare due conversazioni la
richiesta usa un `conversation_id` scelto da EROS quando l'Agent Server lo accetta (il campo è opzionale nel
payload verificato). Se non lo accetta, l'adapter riconcilia cercando per tag `eros_run_id` prima di ritentare.
Quest'ultima parte va verificata nella fase 3 ed è annotata come debito.
