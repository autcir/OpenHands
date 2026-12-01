# Audit di sicurezza e licenze

Data: 2026-12-01. Baseline: `OpenHands/OpenHands` v1.47.0, commit `02f5e03`.

## 1. Cosa è stato eseguito

| Controllo | Comando | Esito |
| --- | --- | --- |
| Segreti nel codice | `gitleaks detect --no-git --source . --redact` | 16 segnalazioni, tutte non reali (dettaglio sotto) |
| Vulnerabilità npm, albero completo | `npm audit --json` | 21 (1 critica, 5 alte, 15 moderate) |
| Vulnerabilità npm, solo runtime | `npm audit --omit=dev --json` | 3 (1 alta, 2 moderate) |
| Licenze npm | `eros/scripts/license-inventory.mjs` | 1.453 pacchetti, 33 non permissivi ma compatibili, 9 senza campo licenza |
| Licenze repository | API GitHub | Canvas, SDK, automation, extensions tutti MIT |
| Postura di rete | lettura di `docs/SELF_HOSTING.md`, `docker/entrypoint.sh`, `config/defaults.json` | vedi sezione 4 |

## 2. Segreti

Sedici segnalazioni, zero reali:

| Tipo | File | Cosa è |
| --- | --- | --- |
| `curl-auth-header` | schede F26 (3 righe) | esempi di comandi `control-openhands` con token fittizi |
| `generic-api-key` | schede F05, F25, F26, `config/defaults.json` | chiave PostHog pubblica, by design nel bundle |
| `generic-api-key` | test dei profili LLM (5 righe) | chiavi finte `sk-…` nei fixture |
| `generic-api-key` | test di ingress e static server (3 righe) | nonce RFC 6455 `dGhlIHNhbXBsZSBub25jZQ==` e simili |

La chiave PostHog (`phc_…`) è una chiave di progetto pubblica, pensata per finire nel bundle: non è un segreto, ma è
comunque un flusso di dati verso un terzo. Decisione: si rimuove dal fork (vedi `FEATURE_INVENTORY`).

Nessuna chiave privata, nessun token, nessuna password vera nel repository.

## 3. Vulnerabilità note

### Runtime (3)

| Gravità | Pacchetto | Problema | Correzione |
| --- | --- | --- | --- |
| alta | `zod` 4.4.3 | consumo di memoria su collezioni vincolate molto grandi | disponibile |
| moderata | `fflate` | ciclo infinito su archivi ZIP64 malformati | disponibile |
| moderata | `moment` | path traversal con nome locale non stringa | disponibile |

Nessuna delle tre è raggiungibile da input remoto non autenticato nel nostro uso previsto (nessun upload ZIP64 pubblico,
locale `moment` non controllato dall'utente). Restano da chiudere prima di esporre il servizio su Internet.

### Sviluppo (18)

La critica è `cross-spawn`, usata dagli strumenti di build, non dal bundle. Le alte: `brace-expansion`, `browserslist`,
`fast-uri`, `undici`. Due gruppi (`minimatch`, `@stryker-mutator/*`) non hanno correzione automatica.

### Politica di aggiornamento

Upstream impone 7 giorni di attesa prima di adottare una versione nuova, con eccezione esplicita per le patch di
sicurezza approvate. EROS aggiunge una regola: le correzioni di sicurezza si applicano subito, con la stessa eccezione
registrata nella PR (pacchetto, versione, avviso, data di pubblicazione).

## 4. Superficie di rete

| Porta | Servizio | Esposizione nella configurazione Docker |
| --- | --- | --- |
| 8000 | ingress: SPA, `/api/*`, `/sockets`, `/vscode` | pubblicata, consigliata solo su `127.0.0.1` |
| 18000 | Agent Server | interna al container |
| 18001 | automation | interna al container |
| 8001 | OpenVSCode | mai pubblicata, raggiunta via `/vscode` |

Fatti che contano:

- **L'agente ha accesso al filesystem reale** nella modalità locale senza Docker. È dichiarato in modo esplicito nel
  README upstream. Per EROS la modalità predefinita deve essere Docker o worktree, non host.
- **L'editor condivide l'origine con la UI**. Un prefisso di percorso non isola il `localStorage`: è un compromesso noto
  e documentato upstream. Da mitigare con una policy di rete e, in prospettiva, con un'origine separata.
- **Chiave di sessione LAN**. Il container accetta `AGENT_CANVAS_ALLOW_LAN_SESSION_KEY=true`: apre la sessione a chi è
  sulla stessa rete. Non va attivata sui server di Ciro.
- **Autenticazione**. Locale: sessione e chiavi API; Cloud: OAuth. Per EROS single-user è sufficiente la modalità locale,
  ma ogni esposizione verso Internet richiede nginx, TLS e allowlist.

## 5. Dati che escono dalla macchina

| Flusso | Dove va | Attivo di default | Decisione EROS |
| --- | --- | --- | --- |
| PostHog | `us.i.posthog.com` | sì | rimuovere |
| MARS / Managed Agents | `api.digitalocean.com` | solo se configurato | rimuovere |
| OpenHands Cloud | `app.all-hands.dev` | solo se backend Cloud aggiunto | non configurare |
| GitHub | api.github.com | per PR, repo, issue | consentito, con token dedicato |
| Modelli LLM | provider scelto | sì, è il prodotto | consentito, con profili separati per cliente |

Regola: nessun dato di cliente esce dalla macchina di Ciro senza una decisione scritta.

## 6. Licenze

| Livello | Licenza | Note |
| --- | --- | --- |
| Canvas | MIT | fork e ridistribuzione consentiti |
| `software-agent-sdk`, `automation`, `extensions` | MIT | idem |
| Dipendenze npm | 1.444 su 1.453 dichiarate | 33 non permissive, tutte compatibili |
| Font `Newsreader` | SIL Open Font License | file `src/themes/color-theme/definitions/paper/newsreader-OFL.txt` |
| Immagine Docker | Debian trixie + pacchetti Python | da scansionare, vedi sezione 8 |

Non permissive ma compatibili:

- **MPL-2.0** (`lightningcss`, e le sue varianti di piattaforma, 24 pacchetti in tutto): copyleft a livello di file. Si
  può distribuire, le modifiche ai file MPL vanno rese disponibili. Non modifichiamo quei file.
- **CC-BY-4.0** (`caniuse-lite`, solo sviluppo): dati, non codice.
- **EPL-2.0 OR GPL-3.0-or-later** (`elkjs`): doppia licenza, si sceglie EPL-2.0.
- **CC-BY-4.0 / WTFPL / ISC** combinazioni varie, tutte permissive nella scelta.

Nove pacchetti non dichiarano la licenza nel lockfile. I principali: `monaco-editor` (MIT, dichiarata nel suo
`package.json`), `agent-base` e `https-proxy-agent` (MIT), `js-yaml` (MIT), `khroma` (MIT), `format` (MIT). Da
verificare uno per uno in fase 3, prima di una distribuzione a terzi.

## 7. Rischi in ordine di priorità

| # | Rischio | Gravità | Mitigazione | Quando |
| --- | --- | --- | --- | --- |
| 1 | Agente con accesso al filesystem host in modalità locale | alta | predefinito Docker o worktree, avviso esplicito | fase 2 |
| 2 | Telemetria verso PostHog con dati di clienti | alta | rimozione, blocco a livello di rete | fase 3 |
| 3 | `zod` alta e altre due runtime | media | aggiornamento al primo tag che le contiene | fase 1, appena disponibile |
| 4 | Editor sulla stessa origine della UI | media | origine separata o policy CSP | fase 7 |
| 5 | MARS con OAuth verso DigitalOcean | media | rimozione | fase 3 |
| 6 | Nessun audit log delle azioni dell'agente | media | event stream del Control Plane | fase 4 |
| 7 | Immagine Docker non scansionata | media | `docker scout` o `trivy` sul tag 1.47.0 | fase 1, appena la rete lo consente |

## 8. Cosa non è stato verificato (e come farlo)

| Verifica | Perché manca | Comando |
| --- | --- | --- |
| SBOM Python dell'immagine | l'immagine pesa ~2 GB, la rete va a ~137 KB/s | `docker scout cves ghcr.io/openhands/agent-canvas:1.47.0` |
| Cifratura dei segreti a riposo | richiede lettura del codice SDK 1.65.0 | `software-agent-sdk/openhands-agent-server/openhands/agent_server/settings_router.py` e storage |
| Isolamento reale della sandbox | richiede Docker attivo e un test di fuga | test di jail: mount, rete, `/proc` |
| Permessi dei file di stato | richiede uno stack avviato | `ls -la ~/.openhands/agent-canvas` |

Queste quattro voci chiudono la fase 1. Nessuna è bloccante per iniziare la fase 2 (architettura), ma la prima e la
quarta lo diventano prima di esporre EROS su una rete.

## 9. Fonti

- `eros/evidence/license-inventory.json`
- `eros/evidence/npm-audit-full.json` e `eros/evidence/npm-audit-production.json`
- `eros/evidence/gitleaks-summary-v1.47.0.json`
- `docs/SELF_HOSTING.md`, `README.md`, `config/defaults.json` upstream.
