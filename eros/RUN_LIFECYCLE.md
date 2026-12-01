# Ciclo di vita dei run

Fonte normativa: `eros/schemas/state-machines.json`. Test: `eros/tests/contract/transitions.test.mjs`.
Le stesse transizioni sono vincolate dal database dove possibile (`runs_status`, indici parziali, `closed_at`).

## 1. Perché uno stato EROS non è uno stato OpenHands

OpenHands descrive una conversazione: `idle`, `running`, `paused`, `waiting_for_confirmation`, `finished`,
`error`, `stuck`, `deleting` (`ConversationExecutionStatus`, client 1.65.0). EROS descrive un lavoro con un esito
e delle prove.

Le due cose non coincidono in tre punti:

| Stato OpenHands | Stato EROS | Perché non è lo stesso |
| --- | --- | --- |
| `finished` | `reviewing` | il turno è finito, il run no: mancano le prove e la decisione |
| `paused` | `running` | una pausa dell'agente non è un esito |
| `idle` | `running` | una conversazione viva in attesa non è un run concluso |

Gli stati `queued` e `preparing` non esistono upstream: sono EROS, e nascono prima che una conversazione esista.

Se l'Agent Server aggiunge uno stato che non conosciamo, il run **non cambia stato**: si emette
`integration.unmapped_status` e l'adapter lo segnala. Meglio un run fermo e visibile di un run in uno stato
inventato.

## 2. Stati del task

```
            promote(system)          start
  todo ───────────────────► ready ─────────► running
    │                         │                 │
    │ block                   │ block           │ block
    ▼                         ▼                 ▼
  blocked ◄───────────────────┴─────────────────┘
    │ unblock (system, user)
    ▼
  todo

  running ──submit_review──► review ──approve(user)──► done
  qualunque stato non terminale ──cancel(user, system)──► cancelled
  done | cancelled ──reopen(user)──► todo
```

| Azione | Da | A | Attori | Guardia |
| --- | --- | --- | --- | --- |
| `promote` | `todo` | `ready` | system | tutte le dipendenze `blocks` sono `done` |
| `start` | `ready` | `running` | user, agent | task assegnato a un agente abilitato |
| `submit_review` | `running` | `review` | user, agent, system | almeno una prova se `requires_evidence` |
| `approve` | `review` | `done` | user | chi approva non è chi ha eseguito |
| `block` | `todo`, `ready`, `running` | `blocked` | user, agent, system | motivo obbligatorio |
| `unblock` | `blocked` | `todo` | user, system | nessuna |
| `cancel` | `todo`, `ready`, `running`, `review`, `blocked` | `cancelled` | user, system | nessun run attivo |
| `reopen` | `done`, `cancelled` | `todo` | user | motivo obbligatorio |

Transizioni vietate, per esempio: `todo → running` (manca `promote`), `running → done` (manca la revisione),
`review → running` (si riapre con `reopen` dopo la chiusura), `done → cancelled` (un task chiuso non si annulla,
si riapre). Il test `task: transizioni ammesse e vietate` le elenca.

`ready` non è un dettaglio: un task senza dipendenze entra in `ready` con `promote` alla creazione. Un task con
dipendenze resta `todo` finché l'ultima non è `done`, e il passaggio è del sistema, non dell'utente.

## 3. Stati del run

```
  queued ──prepare──► preparing ──start──► running ──submit_review──► reviewing ──complete──► completed
    │                   │                    │  ▲                        │
    │                   │      wait_approval │  │ resume                 │
    │                   │                    ▼  │                        │
    │                   │            waiting_approval                   │
    │                   │                    │                          │
    │                   └──────── fail ──────┴──────────────────────────┘
    │                                        ▼
    │                                     failed ──requeue──► queued
    └──────────────── cancel ─────────────► cancelled
```

| Azione | Da | A | Attori | Guardia |
| --- | --- | --- | --- | --- |
| `prepare` | `queued` | `preparing` | system | workspace in allocazione |
| `start` | `preparing` | `running` | system | conversazione creata sull'Agent Server |
| `wait_approval` | `running` | `waiting_approval` | system | esiste una approval pendente sul run |
| `resume` | `waiting_approval` | `running` | system | approval decisa o annullata |
| `submit_review` | `running` | `reviewing` | system, agent | prove registrate se richieste |
| `complete` | `running`, `reviewing` | `completed` | system | nessun errore aperto |
| `fail` | `preparing`, `running`, `waiting_approval`, `reviewing` | `failed` | system | codice di errore valorizzato |
| `cancel` | `queued`, `preparing`, `running`, `waiting_approval`, `reviewing` | `cancelled` | user, system | nessuna |
| `requeue` | `failed` | `queued` | system | `retryable = true` e tentativi sotto il tetto |

`complete` è ammesso anche da `running` perché un run breve può non passare dalla revisione: la guardia sulle
prove resta obbligatoria nel servizio.

Stati terminali: `completed`, `failed`, `cancelled`. Nessuna uscita, salvo `requeue` da `failed`.

## 4. Regole che il database impone

| Regola | Meccanismo | Prova |
| --- | --- | --- |
| un solo run attivo per task | indice unico parziale | `db-tests.sh`: "secondo run attivo sullo stesso task rifiutato" |
| `failed` ha un codice | `CHECK runs_failed_has_error` | "run failed senza codice di errore rifiutato" |
| gli stati terminali hanno `ended_at` | `CHECK runs_ended_consistent` | schema JSON + vincolo |
| il task in `running` ha un assegnatario | `CHECK tasks_running_has_assignee` | "task running senza assegnatario rifiutato" |
| il task chiuso ha `closed_at` | `CHECK tasks_closed_consistent` | "task done senza closed_at rifiutato" |

Il vincolo sul run attivo è la ragione per cui `run.already_active` risponde `409` e non `500`: il servizio
controlla prima, il database è la rete di sicurezza.

## 5. Passaggio da OpenHands a EROS

Tabella applicata dall'adapter (`eros/schemas/adapter-mapping.json`), verificata contro l'enum installato del
client in `adapter.test.mjs`.

| `ConversationExecutionStatus` | Stato EROS | Note |
| --- | --- | --- |
| `idle` | `running` | conversazione viva, nessun turno |
| `running` | `running` | |
| `paused` | `running` | la pausa non è un esito |
| `waiting_for_confirmation` | `waiting_approval` | diventa una Approval EROS |
| `finished` | `reviewing` | la chiusura passa dal gate delle prove |
| `error` | `failed` | `error_code = upstream.error`, `retryable = true` |
| `stuck` | `failed` | `error_code = upstream.stuck`, `retryable = true` |
| `deleting` | `cancelled` | |

Precedenza delle regole:

1. un run in stato terminale EROS non cambia per un evento upstream;
2. se c'è una approval pendente, `waiting_for_confirmation` ha la precedenza;
3. altrimenti vale la tabella;
4. uno stato sconosciuto non cambia il run.

## 6. Cosa succede quando l'Agent Server non risponde

Il run resta dove è e il servizio registra un errore di adapter, senza inventare uno stato.

| Situazione | Comportamento |
| --- | --- |
| Creazione conversazione fallita | run resta `preparing`, retry con backoff, poi `failed` con `adapter.unavailable` |
| Timeout durante `running` | stato invariato, `last_seen_at` non aggiornato oltre 90 s, allarme |
| Cancellazione non confermata | `504` al client, il run resta attivo finché la cancellazione non è confermata |
| Versione fuori intervallo | l'adapter non parte: `adapter.incompatible` |

La regola è: EROS non dichiara un fatto che non ha osservato. Un run che non sappiamo più seguire è un problema
visibile, non un successo presunto.
