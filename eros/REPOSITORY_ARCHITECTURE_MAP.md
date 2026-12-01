# Mappa architetturale del fork

Misurata sul codice, non sulla documentazione. Numeri da `eros/evidence/baseline-metrics-v1.47.0.json`,
`eros/evidence/license-inventory.json` e dalle letture indicate in fondo.

## 1. Identità della baseline

| Voce | Valore |
| --- | --- |
| Repository fork | `github.com/autcir/OpenHands` |
| Upstream | `github.com/OpenHands/OpenHands` (il vecchio `All-Hands-AI/OpenHands` reindirizza qui) |
| Tag | `v1.47.0` |
| Commit | `02f5e035cdcb08eb4df5bdc430a3553dfd07a720` (2026-11-29) |
| Pacchetto | `@openhands/agent-canvas` 1.47.0, `private: false`, pubblicato su npm |
| Licenza | MIT |
| File tracciati | 3.047 |
| Righe di testo | 640.286 |
| TypeScript | 1.303 file `.ts` (206.212 righe) + 1.224 file `.tsx` (269.881 righe) |
| Test unitari | 998 file (280.584 righe) |
| Test end-to-end | 39 specifiche Playwright (5.638 righe) |
| Dipendenze npm | 57 runtime + 50 sviluppo, 1.453 pacchetti nel lockfile |

Proporzione da tenere a mente: i test occupano il 44% delle righe TypeScript. Una modifica alla UI che rompe il
contratto dei test si paga subito.

## 2. I quattro livelli

```
+--------------------------------------------------------------+
| EROS Dev Studio UI (questo fork)                             |
| React 19 + React Router 8 + HeroUI 3 + Tailwind 4            |
| rotte, componenti, stato Zustand, client API                 |
+-------------------------------+------------------------------+
                                | HTTP/WebSocket, JSON tipizzato
+-------------------------------v------------------------------+
| Agent Execution Layer (upstream, versioni fissate)           |
|   openhands-agent-server 1.65.0  (FastAPI, :18000)           |
|   openhands-automation   1.37.0  (FastAPI, :18001)           |
|   openhands-sdk / tools / workspace 1.65.0                   |
|   openvscode-server (:8001), terminale tmux, browser         |
+-------------------------------+------------------------------+
                                |
+-------------------------------v------------------------------+
| Runtime e infrastruttura                                     |
| Docker / locale / Electron, filesystem, git, SQLite,         |
| conversazioni su file, worktree, sandbox                     |
+--------------------------------------------------------------+
```

Il Control Plane EROS non esiste ancora: è il livello che costruiamo noi (vedi `ADR/0002`). Nella figura si inserisce fra
UI ed esecuzione.

## 3. Processi a runtime

| Processo | Porta | Tecnologia | Cosa possiede | Persistenza |
| --- | --- | --- | --- | --- |
| Ingress / static server | 8000 | Node, `scripts/static-server.mjs`, `httpxy` | serve la SPA, instrada `/api/*`, `/sockets`, `/vscode` | nessuna |
| Agent Server | 18000 | Python, FastAPI, uvicorn | conversazioni, eventi, workspace, git, MCP, skills, profili, progetti, editor | file JSON delle conversazioni, SQLite, cartelle di lavoro |
| Automation | 18001 | Python, FastAPI, Alembic | automazioni, scheduler, webhook, storico | SQLite `automations.db`, opzionalmente PostgreSQL (`asyncpg`) |
| VSCode | 8001 | openvscode-server | editor del workspace | cartella di lavoro |

L'immagine Docker `ghcr.io/openhands/agent-canvas:1.47.0` mette insieme i tre servizi Python/Node in un solo container e
avvia tutto da `docker/entrypoint.sh`. La porta 8001 non viene mai pubblicata: l'editor passa dall'ingress.

## 4. Modalità di esecuzione

| Modalità | Comando | Note |
| --- | --- | --- |
| Stack locale | `npm run dev` | agent-server e automation via `uvx`, Vite, ingress. L'agente ha accesso al filesystem reale |
| Minimo | `npm run dev:minimal` | solo agent-server e Vite |
| Build statica | `npm run dev:static` | utile su rete lenta e accesso remoto |
| Mock | `npm run dev:mock` | MSW, nessun backend |
| Docker | `docker run ghcr.io/openhands/agent-canvas:1.47.0` | isolamento del workspace, volume `/projects` |
| npm globale | `npm i -g @openhands/agent-canvas && agent-canvas` | stesso stack, senza Docker |
| Desktop | `npm run build:desktop` | Electron, Node e uv inclusi |
| Libreria | `npm run build:lib` | Canvas come componente dentro un'altra app |

La modalità npm e la modalità desktop condividono il codice di lancio in `scripts/` e `bin/agent-canvas.mjs`.

## 5. Come è fatto il frontend

| Area | File | Righe TS/TSX | Ruolo |
| --- | --- | --- | --- |
| `src/components` | 755 | 106.606 | componenti, 32 sottocartelle di feature |
| `src/hooks` | 299 | 27.482 | query, mutation, comportamento |
| `src/api` | 118 | 24.314 | adattatori verso agent-server, cloud, automation, MARS || `src/utils` | 168 | 16.562 | funzioni pure, molte con test |
| `src/routes` | 49 | 9.034 | rotte file-based |
| `src/manifests` | 15 | 4.778 | manifesti di estensioni |
| `src/mocks` | 22 | 4.643 | MSW |
| `src/stores` | 27 | 3.035 | Zustand |
| `src/services` | 11 | 2.106 | servizi trasversali |

I conteggi includono i file di test accanto al codice, come da abitudine upstream.

Rotte principali, in ordine di peso nel prodotto:

- Conversazioni: `conversation`, `conversation-panel`, sotto-rotte `files-tab`, `browser-tab`, `planner-tab`,
  `task-list-tab`, `commits-tab`, `usage-tab`.
- Progetti: `projects`, `project`, `project-tab`.
- Automazioni: `automations-list`, `automation-detail`, `automation-events`, `automation-setup-*`, `factories-*`.
- Impostazioni: `settings`, `llm-settings`, `mcp-settings`, `skills-settings`, `agent-profiles-settings`, `secrets-settings`,
  `runtime-settings`, `experimental-settings`.

La rotta `/` mostra la home delle conversazioni; il pin della home è configurabile (`use-pinned-home-route`). Non esiste
una navigazione project-first: i progetti sono una voce fra le altre, e dietro un interruttore sperimentale.

## 6. Superfici che EROS può usare subito

| Superficie | Dove | Cosa offre già |
| --- | --- | --- |
| REST/WebSocket Agent Server | `openhands-agent-server/.../agent_server/*_router.py` | conversazioni, eventi, workspace, git, file, MCP, skills, plugin, profili agente, progetti, editor |
| Worktree | `worktree_options` in `POST /conversations` | un worktree per conversazione, con branch e base ref |
| Sandbox Docker | `conversation_runtime: "docker"` | isolamento del workspace per conversazione |
| Memoria di progetto | `project_memory`, `MEMORY.md` | conoscenza persistente per progetto |
| Coordinatore | `project_turns`, `project_wake` | un agente che avvia e segue lavoratori |
| Automazioni | `automation` 1.37.0 | cron, webhook, storico, dispatching |
| Editor | `/vscode` | OpenVSCode già integrato |
| Profili agente | `agent_profiles_router` | modello, strumenti, contesto riusabili |
| Telemetria di consumo | `usage-tab`, `kv_metrics` | token e costi per conversazione |

Questa tabella è l'elenco delle cose da non riscrivere. Il lavoro EROS parte da qui.

## 7. Cosa manca del tutto

| Funzione EROS | Stato upstream | Dove va costruita |
| --- | --- | --- |
| Progetto con più repository | assente | Control Plane |
| Task con dipendenze e assegnazioni | assente (la board raggruppa per attenzione) | Control Plane |
| Approvazioni con policy | assente (solo conferme per singolo tool) | Control Plane |
| Budget per progetto, agente, task | solo consumo per conversazione | Control Plane |
| Gate di qualità con evidenze | assente | Control Plane |
| Registro delle decisioni | assente | Control Plane |
| Feed di intelligence (release, CVE, benchmark) | assente | Control Plane |
| Navigazione project-first | assente | UI EROS |

## 8. Fonti

- `package.json`, `config/defaults.json`, `react-router.config.ts`, `docker/Dockerfile`.
- `docs/architecture.md` e `docs/DEVELOPMENT.md` upstream.
- `src/api/projects-service/projects-service.api.ts`, `src/api/conversation-workspace.ts`, `src/utils/workspace-mode.ts`.
- `.agents/skills/verify-openhands/references/feature-map/` (32 schede di funzione).
- API GitHub dei repository `OpenHands/*` per licenze e stato di archiviazione.
