# ADR 0010: gli stati del run sono EROS, non di OpenHands

Data: 2026-12-01
Stato: accettata

## Contesto

L'Agent Server espone `ConversationExecutionStatus` con otto valori: `idle`, `running`, `paused`,
`waiting_for_confirmation`, `finished`, `error`, `stuck`, `deleting`. Il dominio EROS deve dire se un lavoro è
stato fatto e provato, non se una conversazione è viva.

## Decisione

Gli stati del run sono otto stati EROS: `queued`, `preparing`, `running`, `waiting_approval`, `reviewing`,
`completed`, `failed`, `cancelled`. La mappatura è esplicita in `eros/schemas/adapter-mapping.json` e verificata
contro l'enum installato.

In particolare `finished` mappa su `reviewing`, non su `completed`: il turno dell'agente è finito, la chiusura del
run richiede le prove e il gate del progetto.

## Alternative scartate

| Alternativa | Perché no |
| --- | --- |
| Riusare gli stati upstream | lega il dominio alla versione dell'Agent Server e rende impossibile sostituirlo |
| Aggiungere `completed` quando arriva `finished` | dichiara fatto un lavoro senza prove |
| Un solo stato `done` | perde la differenza fra "concluso bene", "fallito" e "annullato" |

## Conseguenze

- Due tabelle di stati da tenere allineate: la macchina a stati e la mappatura. Il test `transitions.test.mjs`
  fallisce se divergono.
- Un valore upstream sconosciuto non cambia il run: si emette `integration.unmapped_status`. Preferiamo un run
  fermo e visibile a un run in uno stato inventato.
- `paused` non esiste in EROS: una pausa dell'agente non è un esito del lavoro.

## Verifica

`adapter.test.mjs`: legge l'enum dal `.d.ts` del client 1.65.0, verifica che la mappatura copra tutti e soli gli
stati, che `finished` non chiuda il run e che `waiting_for_confirmation` diventi `waiting_approval`.
