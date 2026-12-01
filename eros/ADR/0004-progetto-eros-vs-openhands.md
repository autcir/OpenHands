# ADR 0004: Il progetto EROS non è il progetto OpenHands

Stato: accettata
Data: 2026-12-01

## Contesto

La parola "progetto" esiste già in OpenHands e significa un'altra cosa. Nel codice:

```
A project is a named group of conversations led by an optional coordinator
conversation. Membership is the conversation's ``project`` tag.
```

Un progetto upstream non ha repository, non ha branch, non ha board con dipendenze. È un contenitore di conversazioni con
un agente coordinatore che avvia lavoratori, più file e memoria condivisa. Sta dietro la feature sperimentale `projects`.

EROS invece intende per progetto la cosa a cui si riferisce un developer: un insieme di repository, il loro stato, i
task, le regole e le evidenze.

## Decisione

Due entità distinte, con nomi distinti nell'interfaccia:

| Entità | Dove vive | Cosa possiede |
| --- | --- | --- |
| **EROS Project** | Control Plane | repository, branch base, policy, task, budget, memoria di progetto, approvazioni |
| **OpenHands Project** | Agent Server | gruppo di conversazioni, coordinatore, file, memoria |

La UI EROS mostra l'EROS Project come oggetto principale. Dentro un progetto EROS possono esistere uno o più OpenHands
Projects (uno per iniziativa), collegati per id. Nel codice il collegamento è esplicito, mai implicito per nome.

Non rinominiamo l'entità upstream nel codice per non rompere il client tipizzato. Cambiamo solo le etichette visibili
nella UI EROS, dove "Project" da solo significa sempre EROS Project.

## Conseguenze

- Nessuna modifica al contratto dell'Agent Server in fase 1.
- La memoria di progetto upstream (`MEMORY.md`) è riusabile: EROS la legge e la mostra, non la duplica.
- Serve una tabella di collegamento `eros_project ↔ openhands_project` nel Control Plane.
- Un giorno, se upstream allarga il concetto di progetto, la migrazione è già isolata.

## Alternative scartate

**Estendere il progetto upstream con il campo `repositories`.** Richiede una PR nel SDK, un nuovo endpoint e una
versione minima dell'Agent Server. Costo alto in fase 1, beneficio rimandabile.

**Ignorare il progetto upstream e usare solo tag.** Si perde il coordinatore, che è già un orchestratore multi-agente
funzionante.

## Prove

- `src/api/projects-service/projects-service.api.ts` (commento di testa e tipi `Project`).
- `.agents/skills/verify-openhands/references/feature-map/F32-projects.md`: descrive il comportamento atteso.
- `software-agent-sdk/openhands-agent-server/openhands/agent_server/` contiene `projects_router.py`, `project_service.py`,
  `project_board.py`, `project_memory.py`, `project_turns.py`.
