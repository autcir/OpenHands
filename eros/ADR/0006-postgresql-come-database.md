# ADR 0006: PostgreSQL è il database del Control Plane

Data: 2026-12-01
Stato: accettata

## Contesto

Il Control Plane deve conservare progetti, repository, task, run, approvazioni ed eventi. Il volume atteso è
modesto (10⁶ eventi l'anno), ma servono transazioni, vincoli di integrità e una catena di eventi verificabile.

## Decisione

PostgreSQL 17 come unico database del Control Plane.

## Alternative scartate

| Alternativa | Perché no |
| --- | --- |
| SQLite nel servizio | un solo scrittore, nessuna concorrenza reale fra il dispatcher degli eventi e le richieste |
| File JSON e git | nessun vincolo, nessuna transazione, la catena di eventi diventa un esercizio di stile |
| Documentale (MongoDB) | le relazioni fra task, run e prove sono relazioni; senza foreign key l'integrità è tutta nel codice |

## Conseguenze

- Si possono usare foreign key composte, indici parziali e vincoli `CHECK`: metà delle regole del dominio le
  impone il database (vedi `DATA_MODEL.md`).
- Serve un'operazione in più: migrazioni versionate. Sono `eros/migrations/*.sql`, applicate in ordine.
- La ricerca full-text sul Brain resta di er0s, non di questo servizio.

## Verifica

`eros/tests/contract/db-tests.sh`: 51 assertion su un cluster reale, 0 falliti.
