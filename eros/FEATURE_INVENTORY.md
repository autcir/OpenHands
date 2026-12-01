# Inventario delle funzioni e decisioni

Ogni componente di OpenHands 1.47.0 ha una decisione: **KEEP**, **MODIFY**, **REPLACE**, **REMOVE**. Nessuna rimozione
in fase 1: le decisioni REMOVE indicano cosa togliere in fase 3, dopo la verifica degli import.

Metodo: le 32 schede di funzione che upstream mantiene in `.agents/skills/verify-openhands/references/feature-map/`,
più i sottosistemi di codice misurati con `eros/evidence/baseline-metrics-v1.47.0.json`.

## 1. Funzioni utente (32)

| ID | Funzione upstream | Area EROS | Decisione | Perché |
| --- | --- | --- | --- | --- |
| F01 | Primo avvio, onboarding, accesso | Workspace | MODIFY | serve onboarding EROS, via il marketing Cloud |
| F02 | Guscio app, sidebar, command menu | Workspace | MODIFY | navigazione project-first a otto aree |
| F03 | Home e avvio lavoro | Workspace | REPLACE | dashboard: progetti, agenti attivi, attività, costi |
| F04 | Elenco conversazioni e cartelle | Projects | MODIFY | secondarie, mostrate dentro il progetto |
| F05 | Composer, slash command, plan mode | Projects | KEEP | maturo e testato |
| F06 | Attività agente, messaggi, eventi | Agents | KEEP | è il cuore della trasparenza |
| F07 | Pagina conversazione e menu | Agents | MODIFY | intestazione con progetto, task, gate |
| F08 | Cassetto workspace, file e modifiche | Development | KEEP | diff e file funzionano |
| F09 | Guscio impostazioni e navigazione | Workspace | KEEP | riusabile così |
| F10 | Profili LLM | Integrations | KEEP | base per il routing modello |
| F11 | Connessioni ai provider | Integrations | KEEP | credenziali fuori dal codice |
| F12 | Model router (meta-LLM) | Intelligence | MODIFY | agganciare System1/System2 e tracciare la scelta |
| F13 | Profili agente | Agents | KEEP | diventa l'agent registry EROS |
| F14 | Segreti | Governance | KEEP | cifratura e scope già fatti |
| F15 | Condenser, contesto, verifica | Agents | KEEP | qualità del contesto già risolta |
| F16 | Impostazioni applicazione | Governance | MODIFY | telemetria spenta, lingua, tema |
| F17 | Hub personalizzazione e server MCP | Integrations | KEEP | MCP centralizzato |
| F18 | Catalogo skills | Integrations | KEEP | |
| F19 | Plugin e lancio plugin | Integrations | KEEP | |
| F20 | App Canvas (estensioni UI) | Integrations | KEEP | utile per viste EROS, spenta di default, trust da rivedere |
| F21 | Dashboard automazioni | Orchestration | KEEP | |
| F22 | Creazione automazioni | Orchestration | KEEP | |
| F23 | Dettaglio automazione e run | Orchestration | KEEP | storico esecuzioni già pronto |
| F24 | Automation Git Sync | Orchestration | KEEP | sincronizza i repository |
| F25 | Backend, Cloud, condivisione | Agents | MODIFY | un solo backend self-hosted, Cloud nascosto |
| F26 | Modalità di lancio, Docker, desktop | Development | KEEP | tre modalità già mantenute |
| F27 | Terminale, browser, planner, task, consumi | Development | MODIFY | i consumi diventano cost governance |
| F28 | Pagina setup automazione | Orchestration | KEEP | |
| F29 | Sessioni ACP (Claude Code, Codex, …) | Agents | KEEP | agenti terzi sono parte del prodotto |
| F30 | Funzioni sperimentali | Workspace | KEEP | interruttori per progetti e app |
| F31 | Factories | Orchestration | REMOVE | raggruppa automazioni per licenza enterprise, non serve a EROS |
| F32 | Projects | Projects | MODIFY | tenere coordinatore, board, file, memoria; rinominare "Iniziative" |

Riepilogo: KEEP 21, MODIFY 9, REPLACE 1, REMOVE 1.

## 2. Sottosistemi di codice

| Sottosistema | Dove | Dimensione misurata | Decisione | Nota |
| --- | --- | --- | --- | --- |
| Client Agent Server | `src/api/agent-server-*` | incluso nei 24.314 righe di `src/api` | KEEP | contratto tipizzato, non riscrivere |
| Automazioni | `src/api/automation-service` (2 file), `src/components/features/automations` (84 file) | 86 file, 19.541 righe | KEEP | |
| MARS / DigitalOcean Managed Agents | `src/api/mars` (821 righe), `src/components/features/backends/managed-agents` (2.015), `scripts/mars-*.mjs` + `scripts/tunnel-*.mjs` (3.035) | 5.871 righe | REMOVE | vendor-specifico, tunnel verso api.digitalocean.com, non serve a EROS |
| Cloud API | `src/api/cloud` | 24 file, 2.614 righe | MODIFY | codice condiviso: nascondere, non cancellare |
| Telemetria PostHog | 12 file in `src` + chiave pubblica in `config/defaults.json` | 12 file | REMOVE | dati di clienti verso terzi, si spegne nel fork |
| Preset Vercel | `react-router.config.ts` | 1 import | REMOVE | deploy non previsto |
| Electron | `electron/` (6 file), `electron-builder.config.mjs` | 1.163 righe | KEEP | app desktop in fase 7 |
| i18n | `src/i18n/translation.json` | 47.522 righe, 2.640 chiavi | MODIFY | tenere it/en, il resto si valuta |
| Editor OpenVSCode | lato Agent Server, `/vscode` | fuori dal fork | KEEP | vedi ADR 0005 |
| Mondo contributori upstream | `.agents/skills/` | 11 file di guida + backfill | KEEP | è la nostra procedura di verifica |

## 3. Duplicati e sovrapposizioni trovate

| Sovrapposizione | Dettaglio | Decisione |
| --- | --- | --- |
| Due significati di "progetto" | progetto OpenHands = gruppo di conversazioni; progetto EROS = repository e lavoro | ADR 0004: entità distinte, etichette distinte |
| Project board vs task board | la board upstream raggruppa per attenzione (needs you, working, idle, resolved), non per dipendenza | la board upstream resta, EROS aggiunge il grafo dei task |
| Consumi (usage tab) vs cost governance | upstream conta token e costo per conversazione | EROS aggrega per progetto, agente, task |
| Canvas apps vs skills/plugin | le app sono moduli UI, i plugin sono strumenti dell'agente | entrambi restano, confini documentati |
| Memoria di progetto vs memoria EROS | upstream scrive `MEMORY.md` per progetto | EROS legge, non duplica |
| Automazioni vs orchestrazione | automation esegue su cron e webhook | EROS aggiunge dipendenze e approvazioni, non un secondo scheduler |

## 4. Le otto aree EROS contro lo stato attuale

| Area | Cosa esiste già | Cosa costruire |
| --- | --- | --- |
| Workspace | home conversazioni, sidebar, command menu | dashboard con progetti, agenti attivi, code in attesa di approvazione |
| Projects | gruppi di conversazioni con coordinatore | progetto con più repository, branch base, worktree per run |
| Agents | profili agente, sessioni ACP, backend multipli | registro unico con stato, capacità, limiti e costo |
| Orchestration | automazioni, coordinatore, board per attenzione | task con dipendenze, assegnazioni, approvazioni, ripresa dopo errore |
| Development | file, diff, terminale, browser, planner, task, editor | gestione worktree, test runner, anteprima, diagnostica |
| Intelligence | memoria di progetto, model router | decisioni, contesto per progetto, feed release/CVE/benchmark |
| Integrations | MCP, skills, plugin, app, provider | catalogo unico con permessi e versioni |
| Governance | segreti, ruoli Cloud, audit implicito | policy, approvazioni, budget, audit log, registro delle modifiche |

## 5. Candidati alla rimozione, con precondizioni

| Candidato | Righe | Precondizione prima di togliere |
| --- | --- | --- |
| MARS / Managed Agents | 5.871 | nessun import da `src/api/mars`; test Playwright che non lo usano; rimozione della sezione backend |
| Telemetria PostHog | 12 file | `npm test` verde senza gli eventi; verifica che nessuna funzione di prodotto dipenda dal tracking |
| Factories | 628 + rotte | nessun riferimento in sidebar, automazioni, Cloud |
| Preset Vercel | 1 import | build locale verde |

La rimozione si fa in fase 3, un blocco per volta, con il conteggio delle righe prima e dopo.

## 6. Regola di igiene

Una funzione si dichiara EROS solo quando ha: una prova registrata in `eros/evidence/`, un test che la copre, una voce
in questo inventario con la decisione aggiornata.
