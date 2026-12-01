# Contratto degli eventi

Fonte normativa: `eros/schemas/event.json` (envelope) e `eros/schemas/event-payloads.json` (un payload per tipo).
Implementazione di riferimento della forma canonica: `eros/tests/contract/lib/canonical-event.mjs`.

## 1. Envelope

```json
{
  "event_id": "0192f000-0000-7000-8000-000000000061",
  "seq": 42,
  "event_type": "task.transitioned",
  "schema_version": 1,
  "occurred_at": "2026-12-01T10:00:00.000Z",
  "recorded_at": "2026-12-01T10:00:00.123Z",
  "actor": { "type": "user", "id": "ciro", "display": "Ciro" },
  "project_id": "0192f000-0000-7000-8000-000000000001",
  "subject_type": "task",
  "subject_id": "0192f000-0000-7000-8000-000000000031",
  "correlation_id": "0192f000-0000-7000-8000-0000000000a1",
  "causation_id": "0192f000-0000-7000-8000-0000000000a2",
  "payload": { "action": "start", "from": "ready", "to": "running" },
  "prev_hash": "sha256:...",
  "hash": "sha256:..."
}
```

| Campo | Chi lo assegna | Note |
| --- | --- | --- |
| `event_id` | chi emette | UUIDv7, identità stabile dell'evento |
| `seq` | database | ordine totale, crescente, senza buchi |
| `occurred_at` | chi emette | quando è successo il fatto |
| `recorded_at` | database | quando è stato scritto: può essere successivo |
| `actor` | chi emette | `user`, `agent`, `system` |
| `correlation_id` | chi emette | lega gli eventi della stessa operazione |
| `causation_id` | chi emette | l'evento che ha causato questo |
| `prev_hash`, `hash` | chi emette, verificati dal database | catena |

`occurred_at` e `recorded_at` sono distinti di proposito: un evento può essere emesso dentro una transazione e
registrato qualche millisecondo dopo. Confonderli rende impossibile ricostruire l'ordine dei fatti.

`subject_id` è polimorfico e non ha foreign key. L'integrità la garantisce la transazione che scrive il fatto e
l'evento insieme.

## 2. Catalogo dei tipi

Un tipo senza schema in `event-payloads.json` non può essere emesso. Elenco al 2026-12-01:

| Famiglia | Tipi |
| --- | --- |
| Progetto | `project.created`, `project.updated`, `project.archived` |
| Repository | `repository.added`, `repository.updated`, `repository.archived` |
| Task | `task.created`, `task.transitioned`, `task.dependency_added`, `task.dependency_removed` |
| Run | `run.queued`, `run.preparing`, `run.started`, `run.status_changed`, `run.completed`, `run.failed`, `run.cancelled` |
| Approvazioni | `approval.requested`, `approval.decided`, `approval.expired` |
| Prove | `evidence.recorded` |
| Policy e budget | `policy.updated`, `budget.exceeded` |
| Adapter | `integration.unmapped_status` |

Il payload contiene solo ciò che serve a ricostruire il fatto: identificativi, stato prima e dopo, motivo. Non
contiene il testo completo di un task né il contenuto di una prova: quelli stanno nella riga, e l'evento dice che
è cambiata.

## 3. Append-only

Tre difese sovrapposte:

1. Trigger `events_no_update` e `events_no_delete` che sollevano eccezione.
2. Revoca di `UPDATE`, `DELETE`, `TRUNCATE` sul ruolo applicativo.
3. Nessun endpoint API che modifichi un evento.

La cancellazione di una tabella intera (`DROP TABLE`) non è fermata da un trigger. La ferma il permesso: il ruolo
applicativo non è proprietario dello schema.

## 4. Forma canonica e hash

L'hash copre l'evento senza `seq`, `recorded_at` e `hash`. Il calcolo è:

```
hash = "sha256:" + sha256( "eros.event.v1\n" + JCS({
  event_id, event_type, schema_version, occurred_at,
  actor: { type, id, display? },
  project_id, subject_type, subject_id,
  correlation_id, causation_id,
  payload, prev_hash
}) )
```

`JCS` è la canonicalizzazione JSON di RFC 8785. Il payload ammette solo interi, stringhe, booleani, null, oggetti
e array: niente numeri frazionari, perché `1.0` e `1` si scrivono in modi diversi e `1e3` non ha una forma unica.
Il database rifiuta un payload con un numero frazionario (`events_payload_canonical`).

`seq` e `recorded_at` restano fuori dall'hash perché li assegna il database dopo il calcolo. La loro coerenza è
garantita dal vincolo di catena, non dall'impronta.

Perché `prev_hash` entra nell'hash: legare l'evento al precedente. Senza, si potrebbe riordinare la catena e
ricalcolare ogni riga indipendentemente.

## 5. Ordinamento e deduplicazione

- L'unico ordinamento valido è `seq`. `occurred_at` non è monotono: due richieste concorrenti possono produrre
  eventi con timestamp invertiti rispetto all'ordine di registrazione.
- Un client che si riconnette usa `Last-Event-ID` (il `seq` dell'ultimo evento visto) e riceve solo il seguito.
- La deduplicazione dei consumatori usa `event_id`, non `seq`: una consegna ripetuta ha lo stesso `event_id`.
- L'outbox ha chiave unica `(event_id, topic)`: lo stesso evento non viene pubblicato due volte sullo stesso
  argomento.

## 6. Transactional outbox

```sql
BEGIN;
  INSERT INTO eros.tasks (...) VALUES (...);
  INSERT INTO eros.events (...) VALUES (...);   -- prev_hash e seq assegnati qui
  INSERT INTO eros.outbox (event_id, topic, payload) VALUES (...);
COMMIT;
```

Un dispatcher legge `outbox WHERE published_at IS NULL ORDER BY id LIMIT 100`, consegna, segna
`published_at`. Se il processo muore dopo la consegna e prima dell'aggiornamento, l'evento viene consegnato due
volte: il consumatore lo riconosce da `event_id`.

Perché non pubblicare dentro la transazione: un broker lento tiene aperta la transazione e con essa i lock. Il
prezzo è la consegna almeno una volta, che è il compromesso corretto per un registro.

## 7. Integrità: cosa la catena prova e cosa no

La catena prova che **gli eventi presenti** sono nell'ordine dichiarato e non sono stati modificati uno per uno.

Non prova:

- che non manchino eventi in coda (troncamento del registro);
- che la testa sia quella vera, se chi controlla ha accesso in scrittura al database e può ricalcolare tutti gli
  hash dall'inizio;
- che `occurred_at` sia veritiero: lo dichiara chi emette.

Il test `catena: togliere l'ultimo evento non è rilevabile dal registro interno` lo dimostra e resta nel repo
come promemoria.

Per chiudere il buco serve un **checkpoint esterno**: ogni N eventi (proposta: 1000) il servizio calcola
`sha256(seq || hash)` e lo firma con una chiave che non sta nel database. Il checkpoint si conserva fuori (file su
un altro host, deposito oggetti in sola scrittura, o pubblicazione su un log trasparente). Il verificatore
confronta la testa con l'ultimo checkpoint: se il registro è stato troncato o riscritto, non torna.

Questo è nella fase 4 del roadmap. Fino ad allora `GET /events/verify` serve a scoprire una modifica locale, non
a dimostrare l'assenza di manomissioni.

## 8. Versionamento degli schemi

- `schema_version` è per tipo di evento, non globale.
- Aggiungere un campo opzionale al payload: compatibile, stessa versione.
- Aggiungere un campo obbligatorio o cambiare il significato di uno esistente: nuova versione, e il consumatore
  deve saper leggere entrambe per il periodo di transizione.
- Un tipo di evento non si rinomina: se ne aggiunge uno nuovo e il vecchio resta leggibile.
- `GET /meta` dichiara `event_schema_version`, la versione massima che il servizio produce.

## 9. Retention

Nessuna cancellazione. La crescita si governa con la partizione mensile su `recorded_at`, che permette di
archiviare una partizione su uno storage più lento senza toccare il resto.

Un evento non "scade": se un dato personale deve sparire, si emette un evento di cancellazione e si svuota il
payload originale nella riga, mantenendo `hash` e `prev_hash`. Questa operazione è l'unica eccezione ammessa
all'append-only e richiede un ruolo diverso da quello applicativo. Non è implementata in questa fase.
