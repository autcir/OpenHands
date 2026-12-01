# Architettura obiettivo EROS

Decisioni già prese: `ADR/0001` (fork limitato), `ADR/0002` (control plane separato), `ADR/0004` (progetto EROS distinto),
`ADR/0005` (editor OpenVSCode).

## 1. Principi

1. **Il progetto è il centro.** Si entra in un progetto e si trova tutto ciò che gli appartiene. Le conversazioni sono
   strumenti, non la home.
2. **Chi decide sta sopra, chi esegue sta sotto.** Il Control Plane decide cosa fare e se è fatto bene. L'Agent Server
   esegue. Nessuno dei due invade l'altro.
3. **Contratti prima del codice.** Ogni entità ha schema, endpoint e test di contratto prima di avere una schermata.
4. **Tutto lascia una traccia.** Ogni azione che cambia qualcosa produce un evento immutabile.
5. **Niente è concluso senza prova.** Un task passa a "fatto" solo con le evidenze che la policy del progetto richiede.

## 2. Livelli e responsabilità

| Livello | Componente | Possiede | Non fa |
| --- | --- | --- | --- |
| UI | fork Canvas in `src/` + `src/eros/` | viste, navigazione, stato di presentazione | nessuna verità di prodotto, nessun accesso al database |
| Control Plane | `eros-control` (nuovo servizio) | progetti, repository, task, run, approvazioni, policy, budget, eventi, decisioni | nessuna esecuzione di codice, nessun accesso al filesystem dei progetti |
| Esecuzione | Agent Server 1.65.0 + automation 1.37.0 | conversazioni, workspace, worktree, terminale, browser, MCP, skills, editor | nessuna entità di prodotto |
| Infrastruttura | Docker, PostgreSQL, git, filesystem | isolamento, persistenza, rete | logica di prodotto |

La freccia delle chiamate è sempre discendente: UI → Control Plane → Agent Server. Eccezione ammessa: la UI legge lo
stream eventi dell'Agent Server per la parte conversazionale, come fa oggi.

## 3. Modello dati del Control Plane

PostgreSQL 17, sedici tabelle, tutte le chiavi primarie UUIDv7 generate dal servizio. Schema normativo:
`eros/migrations/*.sql`. Spiegazione e motivazioni: `DATA_MODEL.md`. Dominio: `DOMAIN_MODEL.md`.

| Gruppo | Tabelle |
| --- | --- |
| Lavoro | `projects`, `repositories`, `tasks`, `task_dependencies` |
| Esecuzione | `runs`, `workspaces`, `agent_profiles`, `evidence` |
| Controllo | `approvals`, `policies`, `budgets`, `decisions` |
| Storia | `events`, `outbox` |
| Servizio | `openhands_links`, `idempotency_keys`, `schema_migrations` |

Tre regole che valgono ovunque:

1. Nessun identificativo OpenHands è chiave primaria. I riferimenti esterni stanno solo in `openhands_links`.
2. Ogni tabella modificabile ha `version` e un trigger che la incrementa: la concorrenza è ottimistica (ADR 0009).
3. `runs` non contiene `conversation_id`: il legame con l'Agent Server è in `openhands_links`, con un solo
   `conversation` per run garantito da un indice unico parziale.

La versione precedente di questo documento parlava di `agents` e `openhands_projects`. Sono diventati
`agent_profiles` e `openhands_links`: il secondo non è un ponte verso un solo tipo di entità, ma la mappatura di
sette tipi di riferimento esterno (`OPENHANDS_ADAPTER_CONTRACT.md` §2).

## 4. Contratti API (v1)

Base: `/api/eros/v1`, 34 operazioni su 24 percorsi. Fonte normativa: `eros/openapi/eros-v1.yaml`. Spiegazione:
`API_CONTRACT.md`.

| Gruppo | Percorsi |
| --- | --- |
| Progetti | `GET/POST /projects`, `GET/PATCH /projects/{id}`, `POST /projects/{id}/archive` |
| Repository | `GET/POST /projects/{id}/repositories`, `GET/PATCH /repositories/{id}`, `POST /repositories/{id}/archive` |
| Task | `GET/POST /projects/{id}/tasks`, `GET/PATCH /tasks/{id}`, `POST /tasks/{id}/transitions`, `GET/POST /tasks/{id}/dependencies`, `DELETE /tasks/{id}/dependencies/{dependsOnTaskId}` |
| Run | `GET/POST /projects/{id}/runs`, `GET /runs/{id}`, `POST /runs/{id}/cancel`, `GET/POST /runs/{id}/evidence` |
| Approvazioni | `GET/POST /projects/{id}/approvals`, `GET /approvals/{id}`, `POST /approvals/{id}/decision` |
| Eventi | `GET /projects/{id}/events`, `GET /projects/{id}/events/stream`, `GET /events/{eventId}`, `GET /events/verify` |
| Sistema | `GET /health`, `GET /meta` |

Convenzioni: errori `application/problem+json` (RFC 9457) con `code` e `trace_id`, paginazione a cursore, `POST`
con `Idempotency-Key`, `PATCH` con `If-Match`, importi come stringa decimale.

Le tre rotte previste prima e non confermate: `GET /projects/{id}/overview`, `GET /projects/{id}/board`, `GET
/projects/{id}/costs`. Sono viste, non risorse: si compongono dalle risorse esistenti e non entrano in `v1` finché
non c'è una UI che le chiede. `GET /projects/{id}/memory` resta un inoltro all'Agent Server e va nella fase 5.

## 5. Ciclo di vita di un task e di un run

Due macchine a stati distinte, dichiarate in `eros/schemas/state-machines.json` e spiegate in `RUN_LIFECYCLE.md`.

- **Task**: `todo -> ready -> running -> review -> done`, con `blocked` e `cancelled` raggiungibili e `reopen`
  dagli stati terminali. Il passaggio `todo -> ready` è del sistema e richiede che le dipendenze siano chiuse.
- **Run**: `queued -> preparing -> running -> (waiting_approval) -> reviewing -> completed`, con `failed` e
  `cancelled`. Gli stati EROS non sono quelli di OpenHands: `finished` upstream diventa `reviewing`, non
  `completed` (ADR 0010).

Il gate delle prove: un run non passa a `completed` e un task non passa a `done` se il progetto richiede prove e
non ce ne sono. La prova è un record `evidence` con checksum sha256, non una frase dell'agente.

## 6. System 1 e System 2

| | System 1 | System 2 |
| --- | --- | --- |
| Quando | task piccoli, diff limitati, fix noti | task ambigui, più file, decisioni architetturali |
| Come | un agente, modello veloce, pochi passi | piano esplicito, revisione a freddo, più agenti |
| Traccia | `runs.system = system1` | `runs.system = system2`, con piano e revisione registrati |

La scelta non è una preferenza dell'utente: è una classificazione del task, registrata. Un report settimanale confronta
esito, costo e tempo fra i due. Se System 1 sbaglia oltre la soglia su una classe di task, quella classe passa a
System 2.

## 7. Multi-repository e worktree

- Un progetto EROS dichiara da 1 a n repository. Ogni run lavora su un repository alla volta: il multi-repository è a
  livello di progetto, non di singola conversazione.
- Il worktree è la modalità predefinita. `workspaces` tiene traccia del percorso, del branch e del momento di pulizia.
- La sandbox Docker è la modalità per codice non fidato o dipendenze pericolose.
- Un worktree non si riusa fra run. Se un run fallisce, si conserva fino alla chiusura del task, poi si pulisce.

## 8. Gate di qualità

Un task non passa a `done` se mancano le evidenze richieste dalla policy del progetto:

| Tipo di task | Evidenze minime |
| --- | --- |
| codice | test del crate o package toccato, build, diff rivisto |
| fix | test che riproduce il bug prima e passa dopo |
| infrastruttura | comando eseguito, output, stato atteso verificato |
| documentazione | link al file, revisione del testo |

Le evidenze sono file o riferimenti con checksum. "Ho finito" non è un'evidenza.

## 9. Governance

| Strumento | Comportamento |
| --- | --- |
| Policy | regole dichiarative: strumenti ammessi, percorsi vietati, spesa massima, approvazioni obbligatorie |
| Approvazioni | coda unica con scadenza; senza decisione il run resta bloccato, non procede |
| Budget | tetto per progetto e per agente; superata la soglia, il run si ferma prima di spendere altro |
| Audit | eventi append-only con catena di hash, esportabili |
| Segreti | restano nell'Agent Server; il Control Plane conserva solo riferimenti |

## 10. Come si innesta nella UI

Otto aree, una rotta principale ciascuna:

| Area | Rotta EROS | Cosa mostra |
| --- | --- | --- |
| Workspace | `/` | dashboard: progetti, run attivi, approvazioni, costo del giorno |
| Projects | `/projects` | elenco progetti con stato |
| Progetto | `/projects/:slug` | repository, board, memoria, decisioni, costi |
| Agents | `/agents` | registro agenti, profili, stato, capacità |
| Orchestration | `/orchestration` | coda task, dipendenze, approvazioni |
| Development | `/projects/:slug/dev` | worktree, diff, terminale, editor, test |
| Intelligence | `/intelligence` | feed, decisioni, memoria, contesto |
| Integrations | `/integrations` | MCP, skills, plugin, provider |
| Governance | `/governance` | policy, budget, audit, sicurezza |

Le rotte upstream restano raggiungibili sotto `/openhands/*` per la parte conversazionale, così un aggiornamento
upstream non richiede di riscrivere la chat.

## 11. Distribuzione

```yaml
services:
  postgres:      # dati del Control Plane
  eros-control:  # API, eventi, gate
  canvas:        # fork, serve UI e ingress
  agent-server:  # esecuzione
  automation:    # schedulazioni
volumes:
  eros-db:
  openhands-state:
  projects:
```

Un solo comando avvia tutto. Il Control Plane è l'unico servizio con accesso al database; l'Agent Server resta con la
sua persistenza locale.

## 12. Non-obiettivi (per ora)

- Multi-tenant e ruoli complessi: EROS è single-user finché non serve altro.
- Un IDE nostro: c'è OpenVSCode.
- Un motore di agenti nostro: c'è l'SDK.
- Un secondo scheduler: c'è automation.

## 13. Rischi di progetto

| Rischio | Segnale | Contromisura |
| --- | --- | --- |
| Il Control Plane diventa un secondo prodotto da mantenere | cresce senza test di contratto | schema e API versionati, test obbligatori |
| Divergenza da upstream esplode | più di 20 file upstream toccati | misura a ogni aggiornamento, refactor upstream quando possibile |
| Latenza percepita | due salti per ogni azione | azioni ottimistiche in UI, eventi asincroni |
| Feature sperimentali upstream cambiano | F32 si sposta | incapsulare in un adattatore, non chiamare direttamente |
