# ADR 0002: Il Control Plane EROS è un servizio separato

Stato: accettata
Data: 2026-12-01

## Contesto

Canvas è una UI: rende conversazioni, mandiamo comandi all'Agent Server, mostra file, terminale e browser. Non possiede
entità di prodotto. Le uniche entità persistenti sono conversazioni, progetti (gruppi di conversazioni), automazioni e
impostazioni.

EROS ha bisogno di entità che l'upstream non ha: progetto con più repository, task con dipendenze, run, approvazioni,
policy, budget, evidenze di qualità. Se le mettiamo dentro Canvas come stato del frontend, non sopravvivono a un
aggiornamento upstream e non sono interrogabili da altri strumenti.

## Decisione

Tre livelli con contratti espliciti:

1. **EROS Control Plane** (`eros-control`): servizio nostro, PostgreSQL, possiede Project, Repository, Task, Run,
   Approval, Policy, Event, Budget. Espone una API propria alla UI e orchestra l'Agent Server via REST.
2. **Agent Execution Layer**: Agent Server 1.65.0, intatto, con le sue conversazioni, workspace, worktree, terminale,
   browser, MCP, skills. Nessuna entità EROS vive qui.
3. **EROS UI**: il fork di Canvas. Consuma il Control Plane per tutto ciò che è EROS e l'Agent Server per ciò che è
   esecuzione.

La UI non parla mai al database. Il Control Plane non esegue mai codice dell'agente.

## Conseguenze

- Possiamo rifare la UX senza toccare il motore, e cambiare motore senza rifare la UX.
- Serve un servizio in più da avviare: lo stack locale passa da tre processi a quattro.
- La latenza di un'azione passa da un salto a due (UI → Control Plane → Agent Server). Accettabile: le azioni pesanti
  sono asincrone e viaggiano su eventi.
- Il Control Plane deve essere idempotente: un retry non deve creare due run.

## Perché non dentro l'Agent Server

L'Agent Server è upstream e cambia ogni settimana. Metterci dentro il modello di dati EROS significa un fork del
backend e un merge conflittuale a ogni rilascio. Inoltre l'Agent Server deve restare sostituibile: se domani usiamo un
altro runtime, il Control Plane non se ne accorge.

## Perché non nel frontend

Lo stato nel browser non è condivisibile, non è auditabile e sparisce con la cache. Approvazioni e policy non possono
vivere lì.

## Prove

- `src/api/projects-service/projects-service.api.ts`: il progetto upstream è un gruppo di conversazioni, non un
  repository.
- `docs/architecture.md` upstream dichiara esplicitamente che Canvas non esegue azioni, non fornisce isolamento e non
  ospita credenziali.
- `docs/DEVELOPMENT.md` upstream impone che il contratto nasca nell'Agent Server, passi dal client TypeScript e solo
  dopo arrivi in Canvas.
