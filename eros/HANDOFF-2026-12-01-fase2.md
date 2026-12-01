# Passaggio di consegne, fase 2 (2026-12-01)

## Cosa è stato fatto

1. Modello di dominio EROS: sei risorse principali, sette di supporto, con stati, immutabilità, autorizzazioni e
   comportamento in errore.
2. Schema PostgreSQL 17 in quattro migrazioni, applicato e collaudato su un cluster reale (51 assertion).
3. Contratto OpenAPI 3.1 di `/api/eros/v1`: 34 operazioni, errori RFC 9457, cursore, idempotenza, `If-Match`.
4. Schemi JSON delle risorse come unica definizione, riferiti dal documento OpenAPI.
5. Contratto eventi con forma canonica, catena di hash applicata dal database, outbox transazionale.
6. Ciclo di vita di task e run, con mappatura esplicita dagli stati OpenHands.
7. Modello di minaccia per otto aree, con le cinque verifiche della fase 1.5 come condizioni.
8. Contratto dell'adapter OpenHands: sei operazioni, sette tipi di riferimento esterno.
9. Sei ADR nuove (0006-0011).
10. Test di contratto: 45 test, 0 falliti. Collaudo database: 51 assertion, 0 fallite.

Nessun file upstream toccato. Zero dipendenze aggiunte.

## Dove sono le cose

| Cosa | Percorso |
| --- | --- |
| Dominio | `eros/DOMAIN_MODEL.md` |
| Database | `eros/DATA_MODEL.md`, `eros/migrations/` |
| API | `eros/API_CONTRACT.md`, `eros/openapi/eros-v1.yaml` |
| Eventi | `eros/EVENT_CONTRACT.md` |
| Ciclo di vita | `eros/RUN_LIFECYCLE.md` |
| Sicurezza | `eros/SECURITY_MODEL.md` |
| Adapter | `eros/OPENHANDS_ADAPTER_CONTRACT.md` |
| Schemi | `eros/schemas/` |
| Test | `eros/tests/contract/` |
| Esito misurato | `eros/evidence/phase2-contracts.txt` |
| Decisioni | `eros/ADR/0006`-`0011` |

## Come si rifà la verifica

```sh
node --test eros/tests/contract/*.test.mjs
eros/tests/contract/db-tests.sh
```

La seconda crea un cluster PostgreSQL usa e getta sotto `/tmp/opencode/eros-pg`, applica le migrazioni, esegue le
assertion e lo rimuove. Non tocca database esistenti.

## Cosa resta aperto

| Voce | Perché conta | Dove è tracciata |
| --- | --- | --- |
| SBOM e CVE dell'immagine Docker | una vulnerabilità nota in esecuzione | fase 1.5 |
| Isolamento della sandbox | senza, nessun run su codice di clienti | fase 1.5, `SECURITY_MODEL.md` B1-B4 |
| Cifratura dei segreti a riposo | rischio residuo sui segreti | fase 1.5, S3 |
| Permessi dei file di stato | lettura dei workspace da altri utenti | fase 1.5 |
| Checkpoint esterno degli eventi | la catena da sola non prova l'assenza di manomissioni | fase 4, `EVENT_CONTRACT.md` §7 |
| Endpoint di stop della conversazione | il nome esatto nella 1.65.0 va verificato sul codice | fase 3, `OPENHANDS_ADAPTER_CONTRACT.md` §3.4 |
| Rate limiting | dichiarato nel contratto, non implementato | fase 4 |
| Deviazione sul meta-schema OpenAPI | `$dynamicRef` sostituito, copertura recuperata altrove | `API_CONTRACT.md` §12 |

## Prossimo passo

Fase 3 (pulizia del fork) oppure fase 4 (Control Plane). La raccomandazione resta quella scritta nel roadmap:
chiudere prima le cinque verifiche della fase 1.5, perché i contratti di sicurezza sono provvisori finché sono
aperte. La pulizia del fork può partire in parallelo: non tocca i contratti.

## Rischi

- `events` cresce senza limite. La partizione mensile è prevista ma non implementata: si aggiunge oltre i 10
  milioni di righe.
- La validazione OpenAPI ha una deviazione dichiarata. Se serve la conformità piena, va approvata una dipendenza di
  sviluppo (`@hyperjump/json-schema`).
- L'adapter non è ancora provato contro un Agent Server vivo: i contratti sono verificati sul client installato,
  non su un'esecuzione reale. Prima prova in fase 4.

## Classificazione dei requisiti di fase 2

Ogni requisito della fase, con il verdetto e la prova. Un requisito senza prova riproducibile non è PASS.

| # | Requisito | Verdetto | Prova |
| --- | --- | --- | --- |
| 1 | Sette documenti di contratto richiesti | PASS | i file esistono e sono elencati in `README.md` |
| 2 | Sei risorse principali, con responsabilità, campi, id, relazioni, vincoli, stati, immutabilità, archiviazione, autorizzazioni, errori | PASS | `DOMAIN_MODEL.md` §1 |
| 3 | Sette entità di supporto valutate una per una | PASS | `DOMAIN_MODEL.md` §2 |
| 4 | Nessun id OpenHands come chiave primaria, mappatura esplicita | PASS | `openhands_links` + dominio `eros_id`; test "id UUIDv4 rifiutato" |
| 5 | Schema su PostgreSQL 17 | **NOT VERIFIED** | provato su 18.6, unico installato; l'SQL usato esiste in 17 e `uuidv7()` non è usato |
| 6 | UUIDv7, FK, unici, indici, transazioni, concorrenza, locking ottimistico, archiviazione, retention, coerenza eventi, ognuno motivato | PASS | `DATA_MODEL.md` §2-§10, 51 assertion su cluster reale |
| 7 | OpenAPI normativo: errori, paginazione, filtri, ordinamento, idempotenza, validazione, autorizzazioni, codici, concorrenza, versioning, retry | PASS | `API_CONTRACT.md` §1-§11, `openapi.test.mjs` |
| 8 | Envelope eventi con i dodici campi | PASS | `event.json`, `events.test.mjs` |
| 9 | Append-only, outbox, ordinamento, dedup, integrità crittografica valutati; catena non sopravvalutata | PASS | `EVENT_CONTRACT.md` §3-§7, ADR 0008, test sul troncamento |
| 10 | Otto stati del run indipendenti da OpenHands, transizioni ammesse e vietate | PASS | `RUN_LIFECYCLE.md`, `state-machines.json`, `transitions.test.mjs` |
| 11 | Modello di minaccia per le otto aree | PASS | `SECURITY_MODEL.md` §3 |
| 12 | Approvazione finale dei contratti di sicurezza dopo le cinque verifiche 1.5 | **BLOCKED** | verifiche aperte; `SECURITY_MODEL.md` si dichiara provvisorio |
| 13 | Un test di contratto prova che una modifica incompatibile fallisce | PASS | `transitions.test.mjs`, test "una modifica incompatibile ... viene rilevata"; caso reale `promote` |
| 14 | Integrazione provata su servizi reali, nessun mock spacciato per reale | PASS per il database, **NOT VERIFIED** per l'Agent Server | cluster PostgreSQL reale; l'adapter non è ancora stato chiamato su un Agent Server vivo (fase 4) |
| 15 | Nessuna riscrittura di upstream | PASS | tabella in `UPSTREAM_DIVERGENCES.md`, `git status` senza file fuori da `eros/` |
| 16 | Nessuna migrazione di database di produzione | PASS | `db-tests.sh` crea e distrugge il proprio cluster |
| 17 | Nessun servizio di produzione avviato | PASS | solo `initdb`/`pg_ctl` su `/tmp/opencode/eros-pg` |
| 18 | Nessuna dipendenza aggiunta senza motivazione | PASS | 0 dipendenze; `ajv` 8 e `js-yaml` erano già nel lockfile (ADR 0011) |
| 19 | Nessuna decisione senza ADR o prova | PASS | ADR 0006-0011 |
| 20 | Nessun controllo dichiarato superato senza output | PASS | `eros/evidence/phase2-contracts.txt` |
| 21 | Fase 3 non iniziata | PASS | nessuna riga di `src/` toccata |

Due voci restano aperte di proposito: il punto 5 dipende da una macchina con PostgreSQL 17, il punto 12 dalle
verifiche della fase 1.5. Nessuna delle due blocca la fase 3, ma la seconda blocca l'uso con dati di clienti.
