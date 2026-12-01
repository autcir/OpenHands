# ADR 0001: Il fork copre un repository solo

Stato: accettata
Data: 2026-12-01

## Contesto

OpenHands nel 2026 non è più un monorepo. Il prodotto vivo è distribuito su cinque repository:

| Repository | Ruolo | Licenza | Stato |
| --- | --- | --- | --- |
| `OpenHands/OpenHands` | Agent Canvas, la UI e il lancio dello stack locale | MIT | vivo, v1.47.0 |
| `OpenHands/software-agent-sdk` | SDK Python, Agent Server, tools, workspace, client TypeScript | MIT | vivo, 1.65.0 |
| `OpenHands/automation` | scheduler, webhook, storico esecuzioni | MIT | vivo, 1.37.0 |
| `OpenHands/extensions` | skills, plugin, integrazioni | MIT | vivo, 0.44.0 |
| `OpenHands/legacy`, `OpenHands/agent-canvas`, `OpenHands/typescript-client` | vecchie case del codice | varie | archiviati |

Canvas consuma gli altri tre solo attraverso contratti versionati: API REST/WebSocket dell'Agent Server, pacchetto npm
`@openhands/typescript-client`, pacchetto npm `@openhands/extensions`, pacchetto Python `openhands-automation`. I pin
stanno in `config/defaults.json` e in `package.json`, ed esiste già un controllo di compatibilità
(`compatibility.minimumAgentServer`).

## Decisione

Forkiamo un repository solo: `OpenHands/OpenHands`. Gli altri si consumano alle versioni fissate, come fa l'upstream.

Il fork vive su `github.com/autcir/OpenHands`, con `upstream` puntato a `OpenHands/OpenHands`.

## Conseguenze

- Un solo albero da mantenere allineato: i conflitti di merge restano gestibili.
- Se serve una modifica nel backend (Agent Server, automation), la strada è prima una PR upstream, poi un pin a una
  versione che la contiene. Il fork del backend si apre solo se l'upstream rifiuta e la funzione è bloccante.
- Il control plane EROS (vedi ADR 0002) è un servizio nostro: lì non c'è conflitto con upstream.
- Aggiornare Canvas significa aggiornare anche i pin dei fratelli: la matrice di compatibilità è già scritta upstream e
  va rispettata.

## Alternative scartate

**Fork di tutti e cinque i repository.** Costo di merge moltiplicato per cinque, senza vantaggio finché non dobbiamo
cambiare davvero il comportamento del backend. Rimandato a quando servirà.

**Riscrittura del backend in TypeScript.** Perdita di due anni di lavoro su agenti, workspace e sandbox. Scartata.

**Uso di Canvas come dipendenza npm, senza fork.** Impedisce di cambiare navigazione, branding e modello di dati della
UI, che è esattamente il lavoro EROS.

## Prove

- `package.json` dichiara `@openhands/typescript-client` e `@openhands/extensions` a versione esatta.
- `config/defaults.json` fissa agent server 1.65.0 e automation 1.37.0.
- `docs/DEVELOPMENT.md` upstream descrive i confini fra i repository e la direzione delle dipendenze.
- `eros/evidence/baseline-metrics-v1.47.0.json` registra commit e versioni del fork.
