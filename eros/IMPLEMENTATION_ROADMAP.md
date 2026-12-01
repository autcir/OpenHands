# Roadmap di implementazione

Regola: ogni fase si chiude con un gate verificabile. Una fase non inizia prima che il gate precedente sia verde. Le
stime sono giornate di lavoro effettivo di un agente con revisione, non giornate di calendario.

## Riepilogo

| Fase | Obiettivo | Stato | Stima | Gate |
| --- | --- | --- | --- | --- |
| 0 | Fork e baseline congelata | fatto | 1 | build, test e pin riprodotti |
| 1 | Audit forense | fatto (primo giro) | 3 | ogni componente con decisione scritta |
| 1.5 | Chiudere le verifiche aperte | da fare | 2-3 | SBOM, storia git, isolamento, permessi |
| 2 | Architettura e contratti | da fare | 3-5 | schema, API, eventi approvati con test di contratto |
| 3 | Pulizia del fork | da fare | 3-5 | test verdi, righe rimosse contate, nessuna regressione |
| 4 | Control Plane | da fare | 15-25 | flusso completo su un repository vero |
| 5 | IDE e strumenti | da fare | 10-15 | un developer lavora senza uscire dall'ambiente |
| 6 | UX project-first | da fare | 15-25 | test su attività reali, non giudizio estetico |
| 7 | Hardening e produzione | da fare | 10-20 | zero P0/P1 aperti, release verificata |

## Fase 0, fork e baseline (fatta)

Consegnato:

- fork `autcir/OpenHands`, `upstream` puntato a `OpenHands/OpenHands`;
- pin `v1.47.0`, commit `02f5e03`;
- `npm ci` verde, `npm run lint` verde;
- metriche, licenze e audit in `eros/evidence/`.

Nota operativa: il clone iniziale è superficiale per la rete lenta. La storia completa va scaricata prima del primo
merge con upstream (fase 1.5).

## Fase 1, audit forense (primo giro fatto)

Consegnato: mappa architetturale, inventario con decisioni, grafo delle dipendenze, audit sicurezza e licenze, registro
del debito.

Cosa resta:

| Attività | Perché | Come |
| --- | --- | --- |
| SBOM Python dell'immagine | dipendenze non visibili | `docker scout cves ghcr.io/openhands/agent-canvas:1.47.0` |
| Verifica cifratura segreti | rischio dati | lettura `settings_router.py` e storage dell'Agent Server |
| Test di isolamento sandbox | rischio fuga | container con mount e rete limitati, tentativo di accesso |
| Permessi dei file di stato | rischio locale | `ls -la ~/.openhands` su stack avviato |
| Storia git completa | merge futuro | `git fetch --unshallow` in background |

## Fase 1.5, chiusura verifiche (2-3 giorni)

Gate: le cinque attività sopra hanno un esito scritto in `eros/evidence/`, anche quando l'esito è "non verificabile
offline" con il motivo.

## Fase 2, architettura e contratti (3-5 giorni)

1. Schema PostgreSQL definitivo, migrazioni con Alembic, test su database effimero.
2. OpenAPI di `/api/eros/v1` scritta prima del codice.
3. Contratto eventi: envelope, tipi, catena di hash, retention.
4. Test di contratto: ogni endpoint ha un test che fallisce se lo schema cambia.
5. ADR per: autenticazione del Control Plane, politica di idempotenza, formato delle evidenze.

Gate: `openapi.json` committato, test di contratto verdi, nessuna entità senza tabella e senza endpoint.

## Fase 3, pulizia del fork (3-5 giorni)

Ordine, dal meno rischioso:

1. Telemetria PostHog: rimozione, verifica che nessun test dipenda dagli eventi.
2. MARS / Managed Agents: 5.871 righe, rimozione con grep di controllo su import e test.
3. Preset Vercel.
4. Factories.
5. i18n: da 2.640 chiavi a it/en, con `make-i18n` e controllo di completezza.

Per ogni blocco: conteggio righe prima e dopo, `npm run lint`, `npm test`, `npm run build`. Se un test cade, si ripristina
il blocco e si documenta il motivo.

Gate: suite verde, nessuna regressione funzionale, `UPSTREAM_DIVERGENCES.md` aggiornato.

## Fase 4, Control Plane (15-25 giorni)

Ordine di costruzione:

1. Scheletro del servizio: FastAPI, PostgreSQL, migrazioni, health, log strutturato.
2. Entità `projects`, `repositories`, `tasks`, `events` con CRUD e test.
3. Adattatore Agent Server: crea conversazione, worktree, si iscrive agli eventi, registra il run.
4. Board con dipendenze e stato derivato.
5. Evidenze e gate di qualità.
6. Approvazioni e policy minime.
7. Budget e aggregazione costi.
8. Stream eventi verso la UI.

Gate: su un repository vero, un task viene creato, eseguito da un agente, verificato con evidenze, approvato e chiuso.
Tutto ricostruibile dallo stream eventi.

## Fase 5, IDE e strumenti (10-15 giorni)

1. Apertura dell'editor sul worktree del run.
2. Gestione worktree: elenco, pulizia, branch.
3. Test runner e build dal pannello Development, con output registrato come evidenza.
4. Diff e revisione dentro la UI.
5. MCP e skills legati al progetto, non al singolo utente.

Gate: una giornata di lavoro su un repository reale senza uscire da EROS, con editor, terminale, test e diff.

## Fase 6, UX project-first (15-25 giorni)

1. Navigazione a otto aree, progetto come contesto.
2. Dashboard con stato agenti in tempo reale e coda di approvazione.
3. Board con dipendenze visibili.
4. Timeline del progetto: decisioni, run, evidenze.
5. Accessibilità e responsive, con verifica a 390 e 1440.

Gate: la skill `human-browser-stress-test` applicata a sessioni reali, desktop e mobile, con zero errori in console.

## Fase 7, hardening e produzione (10-20 giorni)

1. Rate limit e reverse proxy con TLS.
2. Backup del database e ripristino provato.
3. Audit log esportabile e verifica della catena di hash.
4. Test di isolamento, test di carico, test di ripristino.
5. CI che esegue i gate di ogni fase.

Gate: nessun P0/P1 aperto, release ripetibile da zero, ripristino provato su macchina pulita.

## Le prossime dieci attività, pronte da assegnare

| # | Attività | Criterio di accettazione |
| --- | --- | --- |
| 1 | `git fetch --unshallow` e verifica dei tag | `git tag --list 'v1.4*'` mostra i tag, `.git` coerente |
| 2 | Raccogliere l'esito di `run-baseline.sh` in `eros/evidence/baseline-run.txt` | file con exit code e tempi delle quattro verifiche |
| 3 | Scrivere l'OpenAPI di `projects`, `repositories`, `tasks` | file valido, lint con `spectral` se disponibile |
| 4 | Creare lo scheletro `eros-control` con health e migrazione iniziale | `curl /health` risponde, migrazione applicata su database effimero |
| 5 | Test di contratto per le tre entità | test che fallisce se un campo obbligatorio sparisce |
| 6 | Adattatore Agent Server: creazione conversazione con worktree | conversazione reale creata su Agent Server locale, id registrato |
| 7 | Ingestione eventi: dal WebSocket dell'Agent Server agli eventi EROS | un evento di fine turno produce una riga `events` con hash |
| 8 | Rimozione PostHog | `grep -ri posthog src` vuoto, test verdi |
| 9 | Rimozione MARS | `grep -ri mars src scripts` vuoto, test verdi |
| 10 | Prima bozza della dashboard Workspace | rotta `/` con progetti e run attivi, dati dal Control Plane |

## Decisioni che servono da Ciro

| Decisione | Raccomandazione | Perché |
| --- | --- | --- |
| Il fork resta privato o diventa pubblico | privato fino alla fine della fase 3 | evita che una UI a metà venga scambiata per un prodotto |
| Nome del repository del Control Plane | `eros-control` | coerente con il resto, niente sorprese |
| Dove gira la produzione | stessa macchina di sviluppo, poi valutare | costo zero finché il carico è di una persona |

Nessuna di queste blocca la fase 2.
