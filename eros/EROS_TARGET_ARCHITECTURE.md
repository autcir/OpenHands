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

PostgreSQL 17. Chiavi primarie UUID v7 (ordinate nel tempo). Tutte le tabelle hanno `created_at`, `updated_at`, e le
entità cancellabili hanno `archived_at` invece di `deleted_at`.

| Tabella | Campi principali | Relazioni |
| --- | --- | --- |
| `projects` | id, slug, name, goal, status, default_branch, policy_id | 1-n repositories, tasks, runs |
| `repositories` | id, project_id, provider, owner, name, default_branch, local_path, credential_ref | n-1 project |
| `workspaces` | id, project_id, repository_id, kind (`worktree`/`clone`/`container`), path, branch, base_ref, cleaned_at | n-1 project, repository |
| `tasks` | id, project_id, title, body, status (`todo`/`ready`/`running`/`review`/`blocked`/`done`), priority, assignee_agent_id, gate_state | n-1 project |
| `task_dependencies` | task_id, depends_on_task_id, kind (`blocks`/`relates`) | n-n tasks |
| `agents` | id, name, provider, model, agent_server_profile_id, capabilities, limits, enabled | n-1 policy |
| `runs` | id, task_id, project_id, conversation_id, agent_id, workspace_id, status, system (`system1`/`system2`), started_at, ended_at, cost_usd, tokens_in, tokens_out, trace_id | n-1 task, agent, workspace |
| `approvals` | id, subject_type (`run`/`task`/`deploy`), subject_id, kind, status, requested_by, decided_by, reason, expires_at | n-1 policy |
| `policies` | id, scope (`global`/`project`/`agent`), kind, condition (jsonb), enabled | applicata a projects, agents |
| `budgets` | id, scope_type, scope_id, period, limit_usd, spent_usd | calcolata dai runs |
| `events` | id, at, type, actor, project_id, subject_type, subject_id, payload, prev_hash, hash | append-only, catena di hash |
| `decisions` | id, project_id, title, body, status (`proposed`/`accepted`/`superseded`), adr_path, decided_at | n-1 project |
| `evidence` | id, run_id, kind (`test`/`build`/`diff`/`screenshot`/`log`/`review`), uri, checksum, summary, created_at | n-1 run |
| `openhands_projects` | eros_project_id, agent_server_host, openhands_project_id | ponte verso l'entità upstream |

Regola di integrità: `runs.conversation_id` è l'unico legame con l'Agent Server. Se il backend cambia, cambia solo quel
campo.

## 4. Contratti API (v1)

Base: `/api/eros/v1`. JSON, errori con `{code, message, details}`, paginazione a cursore, idempotenza su `POST` con
`Idempotency-Key`.

| Metodo | Percorso | Scopo |
| --- | --- | --- |
| GET/POST | `/projects` | elenco e creazione |
| GET/PATCH | `/projects/{id}` | dettaglio, rinomina, archiviazione |
| GET/POST | `/projects/{id}/repositories` | repository del progetto |
| GET | `/projects/{id}/overview` | dashboard: task attivi, run, costo, approvazioni in attesa |
| GET/POST | `/projects/{id}/tasks` | elenco con filtri `status`, `assignee`, `ready` |
| PATCH | `/tasks/{id}` | stato, assegnazione, priorità |
| POST | `/tasks/{id}/runs` | avvio esecuzione, crea conversazione e workspace |
| POST | `/runs/{id}/cancel` | annullamento, chiude la conversazione |
| GET | `/runs/{id}` | stato, costo, eventi, evidenze |
| POST | `/runs/{id}/evidence` | registra una prova |
| GET | `/projects/{id}/board` | vista kanban con dipendenze |
| GET | `/approvals` | coda delle approvazioni |
| POST | `/approvals/{id}/decide` | approva o rifiuta, con motivo |
| GET | `/events` | stream con `?since=` e `?project=` |
| GET | `/projects/{id}/costs` | aggregato per agente, task, giorno |
| GET | `/projects/{id}/memory` | inoltro alla memoria di progetto dell'Agent Server |
| GET | `/intelligence` | feed release, CVE, benchmark filtrato sullo stack |

La UI ottiene lo stream in tempo reale con Server-Sent Events su `/events/stream`; il Control Plane a sua volta si
iscrive ai WebSocket dell'Agent Server.

## 5. Ciclo di vita di un task

```
todo -> ready -> running -> review -> done
         ^          |          |
         |          v          |
      blocked <-- failed ------+
```

1. `ready` significa: dipendenze soddisfatte, agente assegnato, budget disponibile, policy soddisfatta.
2. L'avvio di un run sceglie il workspace: worktree nuovo dal branch base, salvo policy diverse.
3. Il Control Plane crea la conversazione sull'Agent Server con `worktree_options`, tagga il progetto, registra il run.
4. Gli eventi della conversazione arrivano al Control Plane, che aggiorna stato, consumo e artefatti.
5. A fine esecuzione, il task va in `review` solo se le evidenze richieste sono presenti.
6. L'approvazione umana serve per deploy, azioni distruttive, spese oltre soglia, accessi sensibili.
7. `done` chiude il run e libera il worktree secondo la policy di conservazione.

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
