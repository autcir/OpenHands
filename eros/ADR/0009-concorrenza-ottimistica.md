# ADR 0009: Concorrenza ottimistica con `version` ed ETag

Data: 2026-12-01
Stato: accettata

## Contesto

Una persona guarda un task, un agente lo modifica, la persona salva. Senza controllo di versione l'ultima
scrittura vince e la modifica dell'agente sparisce. Con un lock pessimistico la connessione resta occupata mentre
la persona legge, e con un editor aperto per minuti il pool si esaurisce.

## Decisione

Ogni tabella modificabile ha `version bigint`, incrementata da un trigger. L'aggiornamento è

```sql
UPDATE ... WHERE id = $1 AND version = $2;
```

Zero righe significa conflitto: `412 concurrency.version_mismatch`. L'ETag esposto è `"v{version}"`, richiesto in
`If-Match` su ogni `PATCH` e su ogni transizione.

## Alternative scartate

| Alternativa | Perché no |
| --- | --- |
| Last-write-wins | perde modifiche in silenzio, il difetto peggiore per un sistema di lavoro |
| `SELECT ... FOR UPDATE` | tiene la connessione mentre l'utente pensa |
| Colonne di audit e merge automatico | richiede una logica di merge per ogni campo: complessità senza bisogno |

## Conseguenze

- Il client deve gestire `412`: rileggere, mostrare la differenza, riapplicare. È un obbligo del contratto, non un
  caso raro.
- `If-Match` mancante è `428`, non un aggiornamento silenzioso.
- Il trigger aggiorna anche `updated_at`: due campi in un colpo solo, nessuna possibilità che divergano.

## Verifica

`db-tests.sh`: "versione incrementata dall'aggiornamento" e i controlli di stato che usano `AND status =
'pending'`. `transitions.test.mjs` verifica le transizioni ammesse; il vincolo di versione è nel contratto
OpenAPI (`components/parameters/IfMatch`).
