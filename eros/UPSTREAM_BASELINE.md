# Baseline upstream congelata

Data del congelamento: 2026-12-01.

## 1. Cosa è congelato

| Voce | Valore | Come si verifica |
| --- | --- | --- |
| Repository | `autcir/OpenHands` (fork) | `git remote -v` |
| Upstream | `OpenHands/OpenHands` | `git remote -v` |
| Tag | `v1.47.0` | `git describe --tags` |
| Commit | `02f5e035cdcb08eb4df5bdc430a3553dfd07a720` | `git rev-parse HEAD` |
| Data del commit | 2026-11-29 16:30:49 -0500 | `git log -1` |
| Pacchetto npm | `@openhands/agent-canvas` 1.47.0 | `package.json` |
| Licenza | MIT | `LICENSE` |
| `package.json` | sha256 `e47acc94c826f406257c602adf7cd053e0d2639b776897874d1a854e8c362d56` | `sha256sum package.json` |
| `package-lock.json` | sha256 `ebd0422a52b67ee3bb8744aa40c02327972a4316370df46d0cf3f27895044d89` | `sha256sum package-lock.json` |

## 2. Versioni dei componenti

| Componente | Versione | Fonte |
| --- | --- | --- |
| Agent Canvas | 1.47.0 | tag |
| Agent Server | 1.65.0 | `config/defaults.json` |
| Versione minima Agent Server accettata | 1.63.1 | `config/defaults.json` |
| `openhands-automation` | 1.37.0 | `config/defaults.json` |
| `@openhands/typescript-client` | 1.65.0 | `package.json` |
| `@openhands/extensions` | 0.44.0 | `package.json` |
| Node | `>=24` | `package.json` |
| npm | 11.12.1 | `packageManager` |
| Python (per i servizi via uvx) | `>=3.12,<3.15` | `config/defaults.json` |

## 3. Immagini container

`ghcr.io/openhands/agent-canvas:1.47.0`, indice multi-architettura. Digest per piattaforma al 2026-12-01:

| Piattaforma | Digest |
| --- | --- |
| `linux/amd64` | `sha256:009610bb2b6da280adf4007aa8ea9d2b97baf6737e2f873627913b195ee5f303` |
| `linux/arm64` | `sha256:389e7e7fe1808d89baeefe5b7bd0ee5952cdcfe3b50c87ca1b006e480af916de` |

Comando: `docker manifest inspect ghcr.io/openhands/agent-canvas:1.47.0`.

## 4. Verifiche eseguite

Riepilogo di `eros/evidence/baseline-run.txt`:

| Verifica | Comando | Esito | Tempo |
| --- | --- | --- | --- |
| Installazione | `npm ci --no-audit --no-fund` | exit 0 | non misurato |
| Lint | `npm run lint` | exit 0, 0 errori, 125 avvisi | 94 s |
| Test | `npm test -- --maxWorkers=4` | exit 0, 959 file, 11.399 test passati | 305 s |
| Build app | `npm run build` | exit 0, `build/` 19 MB | 8 s |
| Build libreria | `npm run build:lib` | exit 0, `dist/` | 8 s |

Il tempo dei test con 4 worker su questa macchina è di circa 5 minuti. Il gate completo (lint, test, build, build lib)
sta in circa 7 minuti. È la base di confronto per ogni futura modifica.

## 5. Cosa rende questa baseline riproducibile

- Dipendenze a versione esatta e lockfile committato: `npm ci` installa la stessa albero.
- Pin dei servizi Python in un solo file (`config/defaults.json`), letto da Docker e dai launcher.
- Digest dell'immagine registrati.
- Comandi e tempi scritti in `eros/evidence/baseline-run.txt`.

## 6. Limiti noti di questa baseline

| Limite | Effetto | Quando si chiude |
| --- | --- | --- |
| Clone superficiale (`--depth 1`) | niente storia, merge impossibile | `git fetch --unshallow` in corso |
| Nessun test end-to-end eseguito | 39 specifiche Playwright non provate | fase 1.5, richiede stack e browser |
| Immagine Docker non scaricata | niente SBOM né scansione CVE | fase 1.5, rete permettendo |
| Test su una sola macchina | niente confronto con CI | quando esiste la CI del fork |
| Nessun test di isolamento | sandbox non verificata | fase 1.5 |

Questi limiti non bloccano la fase 2 (architettura), bloccano la dichiarazione "pronto per produzione".

## 7. Politica di aggiornamento

1. Si aggiorna per tag, mai per `main`.
2. Prima si legge il changelog upstream e i pin cambiati.
3. Poi `npm ci` e `eros/scripts/run-baseline.sh`.
4. Se una verifica peggiora, non si aggiorna: si annota il motivo in questo file.
5. I conflitti nei file nostri si risolvono con `eros/UPSTREAM_DIVERGENCES.md` alla mano.
