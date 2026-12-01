# ADR 0003: Isolamento e allineamento con upstream

Stato: accettata
Data: 2026-12-01

## Contesto

Il fork deve poter prendere i miglioramenti di OpenHands senza diventare un progetto parallelo. Ogni riga di codice
nostro dentro file upstream è un conflitto futuro. La rete lenta e i repository grandi rendono anche costoso tenere la
storia completa in locale.

## Decisione

**Spazio separato per EROS.**

- `eros/` contiene documenti, script di audit, evidenze, ADR.
- `src/eros/` conterrà componenti, rotte e client API EROS (fase 2 in poi).
- I file upstream si toccano solo con patch piccole, ognuna elencata in `eros/UPSTREAM_DIVERGENCES.md` con file, motivo
  e righe cambiate.

**Tracciamento delle divergenze.**

Ogni aggiornamento upstream produce un report:

```sh
git fetch upstream --tags
git diff --stat v<vecchio> v<nuovo> -- $(git diff --name-only v<vecchio> HEAD)
```

Il risultato va in `eros/UPSTREAM_DIVERGENCES.md`. Se una nostra patch è stata risolta upstream, si toglie. Se upstream
ha toccato gli stessi file, si risolve prima di aggiornare il pin.

**Storia del repository.**

Clone superficiale (`--depth 1`) per l'audit, poi `git fetch --unshallow` in background per avere la storia completa
necessaria ai merge. Il fork su GitHub è la copia principale: nessun lavoro vive solo sul PC.

**Niente rebase riscrittura.**

Il ramo `eros/*` si aggiorna con merge dei tag upstream, mai con rebase. La storia del fork è la prova di cosa è nostro.

## Conseguenze

- I conflitti si vedono prima, non durante il rilascio.
- Il costo di un aggiornamento è misurabile: numero di file divergenti, numero di conflitti.
- Nessuna patch può vivere "nascosta" dentro un file upstream senza essere elencata.

## Alternative scartate

**Vendorizzare Canvas e modificarlo liberamente.** Diventa impossibile aggiornare.

**Riscrivere solo la UI EROS da zero sopra l'API dell'Agent Server.** Si butta via una UI matura di 270k righe di
TypeScript con 998 file di test. Scartata.

**Seguire `main` upstream invece dei tag.** Rischio di rompere il fork ogni settimana; upstream stesso dichiara che il
supporto è per i pin, non per una matrice aperta.

## Prove

- `docs/DEVELOPMENT.md` upstream: "The default local stack for this checkout is the pins recorded below, not an
  open-ended matrix of sibling main branches".
- `AGENTS.md` upstream: dipendenze pinnate esatte, `package-lock.json` committato, `npm ci` come installazione.
