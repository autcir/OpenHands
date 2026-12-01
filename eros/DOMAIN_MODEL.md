# Modello di dominio EROS

Il dominio EROS descrive il lavoro di sviluppo: progetti, repository, task, run, approvazioni, eventi. Non
descrive conversazioni, agenti o sandbox di OpenHands. Quelli restano fuori, dietro un adapter
(`OPENHANDS_ADAPTER_CONTRACT.md`).

Regola generale: **nessun identificativo OpenHands è chiave primaria EROS**. Ogni riferimento esterno sta in
`eros.openhands_links`, con il tipo e l'host che lo hanno prodotto.

## 1. Le sei risorse principali

### 1.1 Project

**Responsabilità.** Raggruppa i repository su cui si lavora, le policy che valgono e i task aperti. È l'unità di
isolamento dei permessi e dei budget.

| Campo | Tipo | Note |
| --- | --- | --- |
| `id` | UUIDv7 | generato dal Control Plane |
| `slug` | string, 1..63, `^[a-z0-9][a-z0-9-]*$` | unico, immutabile |
| `name` | string, 1..120 | modificabile |
| `goal` | string, 0..4000 | testo libero |
| `status` | `active` \| `archived` | |
| `default_branch` | string, 1..255 | usato quando un repository non ne dichiara uno |
| `settings.require_evidence` | boolean | se vero, un task non passa in `review` senza prove |
| `settings.max_run_cost_usd` | money \| null | tetto per singolo run |
| `settings.worktree_retention_hours` | 1..720 | dopo quante ore il worktree viene rilasciato |
| `created_at`, `updated_at`, `archived_at` | timestamp UTC | |
| `version` | intero ≥ 1 | locking ottimistico |

**Identificativo.** `id` UUIDv7. Lo `slug` è una chiave naturale unica per le URL e per i comandi, non una chiave
primaria: cambiare nome a un progetto non deve rompere i riferimenti.

**Relazioni.** Ha molti `Repository`, molti `Task`, molti `Run` (per derivazione dai repository), molte `Approval`,
molti `Event`. Non ha un padre.

**Vincoli di integrità.**

- `slug` unico senza distinzione di maiuscole (indice su `lower(slug)`).
- `status = archived` se e solo se `archived_at` è valorizzato.
- Un progetto archiviato non accetta nuovi run né nuovi task.
- `version` strettamente positivo.

**Stati.** `active` → `archived`. Il ritorno a `active` non è previsto: si crea un progetto nuovo. Un progetto
archiviato resta leggibile per sempre.

**Proprietà immutabili.** `id`, `slug`, `created_at`.

**Archiviazione.** Logica. Nessuna cancellazione: i riferimenti dai run e dagli eventi devono restare validi.

**Autorizzazioni.** Lettura con `eros:read` e appartenenza al progetto. Scrittura con `eros:write`. Archiviazione
con `eros:write`.

**Errori.** Slug duplicato: `409 project.slug_conflict`. Corpo non valido: `422` con `validation.invalid_body`.
Progetto archiviato: `409 resource.archived`.

### 1.2 Repository

**Responsabilità.** Descrive dove sta il codice e come raggiungerlo. Non contiene credenziali.

| Campo | Tipo | Note |
| --- | --- | --- |
| `id` | UUIDv7 | |
| `project_id` | UUIDv7 | |
| `name` | string, 1..64, minuscolo | unico nel progetto |
| `provider` | `github` \| `gitlab` \| `bitbucket` \| `local` | |
| `owner`, `repo_name`, `clone_url` | string | obbligatori se `provider != local` |
| `local_path` | string assoluta | obbligatorio se `provider = local` |
| `default_branch` | string | |
| `credential_ref` | string \| null | nome opaco di un segreto custodito altrove |
| `status` | `active` \| `archived` | |
| `version` | intero | |

**Identificativo.** `id` UUIDv7. La coppia `(provider, owner, repo_name)` è una chiave naturale, non la chiave
primaria: due progetti possono collegare lo stesso repository con credenziali diverse.

**Relazioni.** Appartiene a un `Project`. Ha molti `Task` e molti `Run` e `Workspace`.

**Vincoli.** `name` unico nel progetto. Campi coerenti con il provider. `clone_url` deve essere un URI.
`credential_ref` non contiene mai il valore del segreto: è un nome, e il valore sta nell'Agent Server.

**Stati.** `active` → `archived`. Archiviare un repository non archivia i run già conclusi.

**Immutabili.** `id`, `project_id`, `created_at`. `provider` è immutabile: cambiare provider significa collegare un
repository nuovo.

**Autorizzazioni.** Come il progetto. Il `credential_ref` non è mai restituito in chiaro: l'API restituisce il nome.

**Errori.** Nome duplicato: `409 repository.name_conflict`. Campi mancanti per il provider: `422
repository.provider_incomplete`.

### 1.3 Task

**Responsabilità.** Una unità di lavoro verificabile. È l'oggetto che l'utente guarda e su cui l'agente lavora.

| Campo | Tipo | Note |
| --- | --- | --- |
| `id` | UUIDv7 | |
| `project_id` | UUIDv7 | |
| `title` | string, 1..200 | |
| `body` | string \| null, ≤ 20000 | |
| `status` | 7 stati | vedi sotto |
| `priority` | `low` \| `normal` \| `high` \| `urgent` | |
| `assignee_agent_id` | UUIDv7 \| null | obbligatorio in `running` |
| `requires_evidence` | boolean | ereditato dal progetto se non specificato |
| `closed_at` | timestamp \| null | coerente con gli stati terminali |
| `version` | intero | |

**Relazioni.** Appartiene a un `Project`, può puntare a un `Repository` dello stesso progetto, ha dipendenze
`TaskDependency`, ha `Run`, `Evidence` e `Approval`.

**Vincoli.**

- Il repository, se indicato, deve essere dello stesso progetto (foreign key composta su `(id, project_id)`).
- `status = running` richiede un assegnatario.
- `done` e `cancelled` richiedono `closed_at`.
- Una dipendenza non può puntare a se stessa e non può creare un ciclo: il ciclo lo rifiuta il database con una
  funzione ricorsiva, non solo il servizio.
- Le dipendenze stanno tutte nello stesso progetto.

**Stati e transizioni.** Vedi `RUN_LIFECYCLE.md`, sezione 2. In sintesi: `todo → ready → running → review → done`,
con `blocked` e `cancelled` raggiungibili e `reopen` dagli stati terminali.

**Immutabili.** `id`, `project_id`, `created_at`.

**Archiviazione.** Il task non si archivia: si chiude con `done` o `cancelled`. La cancellazione non è prevista,
perché gli eventi lo citano.

**Autorizzazioni.** Lettura `eros:read`. Transizioni `eros:write`. `approve` richiede `eros:approve` e un attore
diverso da chi ha eseguito il lavoro.

**Errori.** Transizione non ammessa: `409 task.invalid_transition`. Dipendenza circolare: `422
task.dependency_cycle`. Task non pronto: `409 task.not_ready`.

### 1.4 Run

**Responsabilità.** Una esecuzione concreta di un agente su un workspace. È il punto in cui EROS parla con
l'Agent Server.

| Campo | Tipo | Note |
| --- | --- | --- |
| `id` | UUIDv7 | |
| `project_id`, `repository_id`, `agent_id` | UUIDv7 | |
| `task_id` | UUIDv7 \| null | un run può esistere senza task (esplorazione) |
| `workspace_id` | UUIDv7 \| null | assegnato in `preparing` |
| `status` | 8 stati | vedi `RUN_LIFECYCLE.md` |
| `system` | `system1` \| `system2` | quale sistema di agenti ha eseguito |
| `attempt` | intero ≥ 1 | |
| `cost_usd`, `tokens_in`, `tokens_out` | money, bigint | aggiornati durante il run |
| `error_code`, `error_message`, `error_retryable` | | obbligatori in `failed` |
| `started_at`, `ended_at` | timestamp \| null | coerenti con lo stato |
| `version` | intero | |

**Vincoli.**

- Al massimo un run attivo per task (indice unico parziale sugli stati non terminali).
- `failed` richiede un codice di errore e il flag `retryable`.
- `completed`, `failed`, `cancelled` richiedono `ended_at`.
- Il repository e il task devono essere dello stesso progetto.

**Stati.** `queued`, `preparing`, `running`, `waiting_approval`, `reviewing`, `completed`, `failed`, `cancelled`.
Sono stati EROS: non coincidono con `ConversationExecutionStatus` di OpenHands (ADR 0010).

**Immutabili.** `id`, `project_id`, `repository_id`, `agent_id`, `system`, `created_at`.

**Archiviazione.** Nessuna cancellazione. I costi servono allo storico e ai budget.

**Autorizzazioni.** Lettura `eros:read`. Creazione e annullamento `eros:write`.

**Errori.** Run già attivo sul task: `409 run.already_active`. Annullamento su run concluso: `409
run.not_cancellable`. Agent Server irraggiungibile: `503 adapter.unavailable`.

### 1.5 Approval

**Responsabilità.** Registra che una persona ha autorizzato un'azione sensibile. È un fatto, non una preferenza.

| Campo | Tipo | Note |
| --- | --- | --- |
| `id` | UUIDv7 | |
| `project_id` | UUIDv7 | |
| `subject_type` | `run` \| `task` \| `repository_access` \| `spend` | |
| `subject_id` | UUIDv7 | puntatore polimorfico, senza foreign key |
| `kind` | `deploy` \| `destructive_action` \| `spend` \| `access` \| `policy_override` | |
| `status` | `pending` \| `approved` \| `rejected` \| `expired` \| `cancelled` | |
| `requested_by` | attore `{type, id}` | |
| `decided_by` | attore \| null | obbligatorio se decisa |
| `request_payload` | oggetto JSON | cosa è stato chiesto, congelato |
| `expires_at`, `decided_at`, `version` | | |

**Vincoli.**

- Chi ha chiesto non può decidere: vincolo `approvals_no_self_decision` nel database.
- `approved` e `rejected` richiedono `decided_by` e `decided_at`.
- `expires_at` successivo a `created_at`.
- Il soggetto non ha foreign key: il tipo è parte della chiave logica e il controllo di esistenza lo fa il
  servizio nella stessa transazione.

**Stati.** `pending` → `approved` \| `rejected` \| `expired` \| `cancelled`. Da uno stato deciso non si torna
indietro.

**Immutabili.** `id`, `project_id`, `subject_type`, `subject_id`, `kind`, `requested_by`, `request_payload`,
`created_at`, `expires_at`.

**Autorizzazioni.** Creazione `eros:write`. Decisione `eros:approve` su un attore diverso dal richiedente.

**Errori.** Ripetere la decisione: `409 approval.already_decided`. Autodecisione: `403
approval.self_decision_forbidden`. Richiesta scaduta: resta `expired`, la decisione arriva `409`.

### 1.6 Event

**Responsabilità.** Registro append-only di ciò che è successo. È la fonte della storia, non una cache.

| Campo | Tipo | Note |
| --- | --- | --- |
| `seq` | bigint | assegnato dal database, ordine totale |
| `event_id` | UUIDv7 | identità dell'evento |
| `project_id` | UUIDv7 \| null | null per eventi di sistema |
| `event_type` | string con almeno un punto | es. `task.transitioned` |
| `schema_version` | intero ≥ 1 | |
| `occurred_at`, `recorded_at` | timestamp | il primo lo decide chi emette, il secondo il database |
| `actor` | `{type, id, display?}` | |
| `subject_type`, `subject_id` | | |
| `correlation_id`, `causation_id` | UUIDv7 \| null | |
| `payload` | oggetto JSON canonico | niente numeri frazionari |
| `prev_hash`, `hash` | `sha256:...` | catena |

**Vincoli.**

- `seq` assegnato sotto lock consultivo: due scrittori concorrenti non leggono la stessa testa.
- `prev_hash` deve coincidere con l'hash dell'ultimo evento.
- Il payload non può contenere numeri frazionari: `eros.jsonb_is_canonical` lo verifica nel database.
- Nessun `UPDATE`, nessun `DELETE`: trigger che solleva eccezione e revoca dei permessi al ruolo applicativo.
- Il primo evento ha `prev_hash` nullo.

**Immutabili.** Tutto. Un evento non si corregge: se ne emette un altro che lo contraddice, e resta traccia di
entrambi.

**Retention.** Nessuna cancellazione. La crescita è governata dalla partizione mensile descritta in
`DATA_MODEL.md`, non dalla potatura.

**Autorizzazioni.** Lettura `eros:read`. Verifica della catena `eros:admin`. La scrittura non è esposta via API:
gli eventi li produce il servizio.

## 2. Entità di supporto

### 2.1 Workspace

Descrive il posto fisico in cui l'agente lavora: un worktree, un clone, un container.

| Campo | Note |
| --- | --- |
| `id` | UUIDv7 |
| `project_id`, `repository_id`, `run_id` | |
| `kind` | `worktree` \| `clone` \| `container` |
| `path` | percorso assoluto |
| `branch`, `base_ref` | |
| `status` | `allocated` \| `ready` \| `released` |
| `released_at` | coerente con `status` |

Due workspace attivi non possono avere lo stesso percorso: indice unico parziale su `path` dove `status <>
'released'`. Un run ha al massimo un workspace.

Il workspace è la sola entità che EROS può eliminare, e solo logicamente (`released`). La rimozione fisica del
worktree la fa l'Agent Server.

### 2.2 AgentProfile

Descrive un agente eseguibile: provider, modello, riferimento al profilo dell'Agent Server, capacità dichiarate,
tetti di costo e iterazioni.

`agent_server_profile_id` è un riferimento esterno, non un id EROS. Se l'Agent Server cambia, cambia quel campo e
nient'altro.

### 2.3 Policy

Regola applicata a un ambito: globale, di progetto, di agente.

| `kind` | Contenuto di `rules` |
| --- | --- |
| `allowed_tools` | elenco di strumenti ammessi |
| `forbidden_paths` | glob di percorsi vietati |
| `max_spend` | tetto economico per periodo |
| `require_approval` | azioni che richiedono approvazione |
| `evidence_required` | prove minime per chiudere un task |

Una sola policy per `(scope, scope_id, kind)`: due regole sullo stesso argomento sono un errore di configurazione,
non una somma.

### 2.4 Evidence

Prova allegata a un run: test, build, diff, schermata, log, revisione.

`checksum` è lo sha256 del contenuto puntato da `uri` ed è obbligatorio. Senza impronta non è una prova, è una
dichiarazione. La coppia `(run_id, checksum)` è unica: la stessa prova non si registra due volte.

Immutabile come gli eventi.

### 2.5 TaskDependency

Arco fra due task dello stesso progetto. `kind = blocks` significa che il secondo non può partire prima che il
primo sia `done`; `relates` è un legame informativo. Il ciclo è vietato dal database.

### 2.6 Decision

Una decisione architetturale registrata nel progetto: titolo, corpo, stato, percorso dell'ADR. Serve a collegare
il grafo dei task alla storia delle scelte.

### 2.7 Budget

Tetto di spesa per progetto o agente, su un periodo (giorno, settimana, mese, totale). `spent_usd` è un
contatore aggiornato dai run conclusi. Al superamento il Control Plane emette `budget.exceeded` e rifiuta nuovi
run (`409`), non li interrompe a metà.

## 3. Perché il progetto EROS non è il progetto OpenHands

Il progetto di OpenHands è un gruppo di conversazioni con un coordinatore. Il progetto EROS è un insieme di
repository con task, policy e prove. Sono due cose diverse con lo stesso nome.

Decisione (ADR 0004): restano entità separate, collegate da `openhands_links`. Il campo `eros.openhands_links.kind
= 'project'` registra l'eventuale progetto OpenHands usato per una conversazione coordinata. Nessuna migrazione
dei dati OpenHands dentro EROS.
