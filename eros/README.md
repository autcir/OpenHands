# EROS Dev Studio

Fork controllato di [OpenHands Agent Canvas](https://github.com/OpenHands/OpenHands) per costruire l'ambiente di
sviluppo di EROS: progetti, repository, agenti, orchestrazione, governance.

## Regola di base

Il codice upstream resta riconoscibile. Tutto ciò che è EROS vive in cartelle proprie:

| Percorso | Contenuto | Chi lo tocca |
| --- | --- | --- |
| `eros/` | documenti, contratti, migrazioni, test, evidenze | solo EROS |
| `src/eros/` | codice frontend EROS (dalla fase 5) | solo EROS |
| tutto il resto | codice OpenHands | upstream, con patch nostre minime e tracciate |

Un aggiornamento upstream si fa con `git fetch upstream --tags` e merge del tag scelto. Le divergenze si contano, non si
scoprono a merge fatto: vedi `ADR/0003-isolamento-e-allineamento-upstream.md`.

## Stato

Fase 0, Fase 1 e Fase 2 della roadmap: baseline congelata, audit forense, contratti del Control Plane.
Nessuna funzione applicativa è stata modificata: `src/`, `config/`, `scripts/` e `package.json` sono quelli di
upstream.

## Contratti del Control Plane (fase 2)

| Documento | Cosa contiene |
| --- | --- |
| `DOMAIN_MODEL.md` | le sei risorse principali e le sette entità di supporto |
| `DATA_MODEL.md` | schema PostgreSQL, indici, transazioni, concorrenza, retention |
| `API_CONTRACT.md` | convenzioni, endpoint, errori, idempotenza, autorizzazioni, retry |
| `EVENT_CONTRACT.md` | envelope, catalogo dei tipi, forma canonica, catena di hash, outbox |
| `RUN_LIFECYCLE.md` | transizioni di task e run, mappatura dagli stati OpenHands |
| `SECURITY_MODEL.md` | minacce per area, confini di fiducia, verifiche aperte |
| `OPENHANDS_ADAPTER_CONTRACT.md` | le sei operazioni dell'adapter e la mappatura degli id |
| `openapi/eros-v1.yaml` | contratto OpenAPI 3.1, fonte normativa degli endpoint |
| `schemas/` | schemi JSON delle risorse, macchine a stati, mappatura adapter |
| `migrations/` | quattro migrazioni SQL applicabili su PostgreSQL 17 |
| `tests/contract/` | test di contratto e collaudo del database |

| Documento | Cosa contiene |
| --- | --- |
| `UPSTREAM_BASELINE.md` | cosa è stato congelato e come si riproduce |
| `REPOSITORY_ARCHITECTURE_MAP.md` | confini del sistema misurati sul codice |
| `FEATURE_INVENTORY.md` | le 32 aree funzionali upstream con decisione KEEP/MODIFY/REPLACE/REMOVE |
| `DEPENDENCY_GRAPH.md` | dipendenze reali fra pacchetti, servizi e repository |
| `SECURITY_AND_LICENSE_AUDIT.md` | licenze, segreti, vulnerabilità note, superficie di rete |
| `TECHNICAL_DEBT_REGISTER.md` | debito misurato, con costo e priorità |
| `EROS_TARGET_ARCHITECTURE.md` | architettura obiettivo a quattro livelli |
| `IMPLEMENTATION_ROADMAP.md` | fasi, gate, cosa serve prima di toccare il codice |
| `ADR/` | decisioni, una per file, con alternative scartate |
| `evidence/` | output grezzi e riproducibili degli audit |

## Come si riproduce l'audit

```sh
node eros/scripts/baseline-metrics.mjs . > eros/evidence/baseline-metrics-v1.47.0.json
node --test eros/tests/contract/*.test.mjs
eros/tests/contract/db-tests.sh
```

Ogni numero citato nei documenti viene da un file in `evidence/`. Se un documento e un'evidenza non coincidono, vince
l'evidenza.

## Cosa non facciamo

- Nessuna riscrittura totale: il fork resta un fork.
- Nessuna funzione dichiarata "pronta" senza una prova registrata.
- Nessuna modifica ai contratti dell'Agent Server senza test e piano di migrazione.
- Nessun segreto nel repository, nemmeno nei test.

## Licenza

Il codice upstream è MIT. Il fork mantiene la licenza MIT su tutto il codice derivato. I documenti EROS sono interni.
Vedi `SECURITY_AND_LICENSE_AUDIT.md` per l'elenco completo.
