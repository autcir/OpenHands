# Grafo delle dipendenze

Costruito leggendo `package.json`, `package-lock.json`, `config/defaults.json` e i `pyproject.toml` dei repository
upstream. Aggiornato al 2026-12-01.

## 1. Livello repository

```
                       +---------------------------+
                       |  OpenHands/OpenHands      |
                       |  Agent Canvas 1.47.0      |
                       +-----+----------+----------+
                             |          |
        npm @openhands/      |          |  npm @openhands/
        typescript-client    |          |  extensions 0.44.0
        1.65.0               |          |  (skills e plugin statici)
                             v          v
              +------------------------------------+
              |  Agent Server API (REST + WS)      |
              |  openhands-agent-server 1.65.0     |
              +-----+------------------------------+
                    |
     +--------------+----------------+
     |                               |
     v                               v
openhands-sdk 1.65.0          openhands-automation 1.37.0
openhands-tools 1.65.0        (pin esatto a sdk==1.65.0
openhands-workspace 1.65.0     e workspace==1.65.0)
```

Regola upstream scritta in `docs/DEVELOPMENT.md`: il contratto nasce nell'Agent Server, passa dal client TypeScript, e
solo dopo arriva in Canvas. Chi salta un passaggio crea un bug che sembra di prodotto.

## 2. Accoppiamento di versione

| Componente | Versione | Chi la fissa | Vincolo |
| --- | --- | --- | --- |
| Agent Canvas | 1.47.0 | tag git | nessuno a monte |
| Agent Server | 1.65.0 | `config/defaults.json` | minimo accettato dal Canvas: 1.63.1 |
| `@openhands/typescript-client` | 1.65.0 | `package.json` | uguale alla versione SDK |
| `@openhands/extensions` | 0.44.0 | `package.json` | versionato a parte |
| `openhands-automation` | 1.37.0 | `config/defaults.json` | pin esatto a `openhands-sdk==1.65.0` |
| Python | `>=3.12,<3.15` | `config/defaults.json` | tetto per le wheel native |
| Node | `>=24` | `package.json` | npm `11.12.1` fissato in `packageManager` |

Conseguenza pratica: lo stack si muove come un blocco unico. Aggiornare Canvas senza aggiornare i pin significa girare
su una combinazione che upstream non prova, ed è dichiarata non supportata.

## 3. Dipendenze npm del frontend

57 dipendenze runtime, tutte a versione esatta. Le famiglie che contano:

| Famiglia | Pacchetti | Versione | Ruolo |
| --- | --- | --- | --- |
| Framework | `react`, `react-dom` | 19.3.1 | UI |
| Routing | `react-router`, `@react-router/node` | 8.5.2 | SPA con rotte file-based |
| UI system | `@heroui/react`, `@heroui/styles`, `react-aria`, `react-aria-components` | 3.2.7 / 3.53.1 | componenti accessibili |
| Stile | `tailwindcss`, `@tailwindcss/vite` | 4.3.3 | CSS |
| Stato | `zustand` | 5.1.0 | 27 store |
| Dati | `@tanstack/react-query`, `axios` | 5.108.2 / 1.21.1 | cache e trasporto |
| Editor | `monaco-editor`, `@monaco-editor/react` | 0.57.0 / 4.7.0 | diff e file |
| Terminale | `@xterm/xterm`, `@xterm/addon-fit` | 6.0.0 / 0.11.0 | terminale web |
| Testo | `react-markdown`, `remark-gfm`, `rehype-sanitize`, `mermaid` | varie | messaggi e diagrammi |
| i18n | `i18next`, `react-i18next` | 27.2.3 / 18.0.3 | 2.640 chiavi |
| Telemetria | `posthog-js` | 1.453.2 | da rimuovere |
| Server locale | `sirv`, `httpxy`, `ws`, `winston` | varie | static server e ingress |

50 dipendenze di sviluppo. Le importanti: `vitest` 5.1.1, `@playwright/test` 1.65.1, `typescript` (alias
`@typescript/typescript6` 6.0.2 + `@typescript/native` 7.0.2), `eslint` 10.15.0, `electron` 45.4.1, `msw` 3.0.7,
`@stryker-mutator/core` 10.1.1.

Nota: due pacchetti TypeScript coesistono, uno JS e uno nativo. Non è un errore, è la migrazione in corso upstream.

## 4. Dipendenze Python

**Agent Server** (da `openhands-agent-server/pyproject.toml`): `fastapi`, `uvicorn`, `sqlalchemy>=2.1.9`, `alembic`,
`aiosqlite`, `docker>=7.2,<8`, `openai>=2.33,<3`, `pydantic>=2.14.4`, `websockets`, `wsproto`, `openhands-sdk`,
`openhands-tools`.

**Automation** (da `pyproject.toml`): `fastapi`, `aiosqlite`, `asyncpg`, `pg8000`, `alembic`, `croniter`, `litellm`
(`>=1.108.3,<1.112`), `openhands-sdk==1.65.0`, `openhands-workspace==1.65.0`, `boto3`, `google-cloud-storage`,
`prometheus-client`.

I commenti nel `pyproject.toml` di automation registrano tre CVE già chiuse a mano (`certifi` per eMudhra CA,
`filelock` CVE-2026-112940, `litellm` per `gpt_5_transformation`). Sono punti da ricontrollare a ogni aggiornamento.

## 5. Punti di rottura da sorvegliare

| Se cambia | Si rompe | Come accorgersene |
| --- | --- | --- |
| Endpoint o schema dell'Agent Server | adattatori in `src/api` | `compatibility.minimumAgentServer`, test del client |
| Versione del client TypeScript | ogni chiamata tipizzata | `npm run typecheck` |
| Pin SDK dentro automation | avvio automation | `scripts/check-sdk-version-sync.mjs` (upstream) |
| Percorso `/vscode` | editor | test di ingress, `docs/SELF_HOSTING.md` |
| Porte in `config/defaults.json` | ingress, Docker | test di `scripts/ingress` |
| Chiave PostHog pubblica | telemetria | irrilevante per EROS: si spegne |

## 6. Come si aggiorna

1. `git fetch upstream --tags`, scelta del tag.
2. Merge sul ramo `eros/*`; risoluzione dei conflitti solo nei file elencati in `eros/UPSTREAM_DIVERGENCES.md`.
3. `npm ci`, poi `eros/scripts/run-baseline.sh` (lint, test, build, build:lib).
4. Se il tag cambia i pin dei fratelli, si aggiornano insieme e si annota in `UPSTREAM_BASELINE.md`.
5. Se una nostra patch è stata risolta upstream, si toglie dall'elenco delle divergenze.

## 7. Licenze

Il dettaglio sta in `SECURITY_AND_LICENSE_AUDIT.md`. Sintesi: 1.453 pacchetti npm, 1.444 con licenza dichiarata, 33 non
permissive ma compatibili (MPL-2.0 a livello di file, CC-BY-4.0 per dati, una doppia licenza EPL/GPL su `elkjs` dove si
sceglie EPL).
