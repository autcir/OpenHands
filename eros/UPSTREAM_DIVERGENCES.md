# Divergenze da upstream

Una riga per ogni file upstream toccato da EROS. Se una patch viene risolta upstream, si toglie. Il controllo si fa a
ogni aggiornamento di pin (vedi `ADR/0003`).

Formato: `file | motivo | righe cambiate | data | stato`

| File | Motivo | Righe | Data | Stato |
| --- | --- | --- | --- | --- |
| `eros/` (cartella nuova) | documenti, contratti, migrazioni e test EROS | nuova | 2026-12-01 | attiva |

Nessun file upstream è stato modificato nella fase 0, 1 e 2.

## Fase 2: cosa è stato aggiunto e dove

Tutto dentro `eros/`. Nessuna riga di `src/`, `config/`, `scripts/` o `package.json` è cambiata.

| Percorso | Contenuto |
| --- | --- |
| `eros/DOMAIN_MODEL.md` | sei risorse e sette entità di supporto |
| `eros/DATA_MODEL.md` | schema PostgreSQL, indici, transazioni, retention |
| `eros/API_CONTRACT.md` | convenzioni HTTP, endpoint, errori, idempotenza, retry |
| `eros/EVENT_CONTRACT.md` | envelope, catalogo tipi, forma canonica, catena, outbox |
| `eros/RUN_LIFECYCLE.md` | transizioni di task e run, mappatura da OpenHands |
| `eros/SECURITY_MODEL.md` | modello di minaccia per otto aree |
| `eros/OPENHANDS_ADAPTER_CONTRACT.md` | sei operazioni dell'adapter, sette tipi di riferimento |
| `eros/openapi/eros-v1.yaml` | 34 operazioni su 24 percorsi |
| `eros/schemas/` | schemi JSON, macchine a stati, mappatura adapter, meta-schema OpenAPI |
| `eros/migrations/` | quattro migrazioni SQL |
| `eros/tests/contract/` | 45 test di contratto e 51 assertion sul database |
| `eros/ADR/0006`-`0011` | sei decisioni |

## Perché questa separazione conta

Al primo aggiornamento di upstream (`git merge v1.48.0`) i file in `eros/` non hanno corrispondenza upstream,
quindi non generano conflitti. I conflitti possono nascere solo se EROS tocca `src/`, e in quel caso la riga va
aggiunta a questa tabella.

## Cosa NON è stato toccato

- `package.json` e `package-lock.json`: nessuna dipendenza aggiunta.
- `config/defaults.json`: i pin restano quelli di upstream.
- `src/`: nessuna modifica.
- CI upstream: invariata.
