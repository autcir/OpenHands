# Registro del debito tecnico

Solo debito misurato. Ogni voce ha un numero preso da `eros/evidence/` o da un comando riportato. Le priorità sono:
P1 = blocca la messa in produzione, P2 = costa tempo ogni settimana, P3 = da fare quando si tocca quella zona.

## Debito del codice upstream

| ID | Area | Debito | Misura | Costo | Priorità | Azione | Fase |
| --- | --- | --- | --- | --- | --- | --- | --- |
| D01 | i18n | un solo file con tutte le lingue | `src/i18n/translation.json`, 47.522 righe, 2.3 MB, 2.640 chiavi | conflitti a ogni modifica di testo, peso nel bundle | P2 | tenere it/en per EROS, spezzare per lingua | 3 |
| D02 | UI | pannello automazioni monolitico | `automation-setup-panel.tsx`, 4.328 righe | modifiche rischiose in quell'area | P3 | non tocchiamo: è upstream | nessuna |
| D03 | UI | 38 file oltre 600 righe | `conversation-panel.tsx` 1.984, `agent-settings.tsx` 1.915, `backend-form-modal.tsx` 1.805 | lettura lenta, merge difficili | P3 | solo dove mettiamo mano | 2+ |
| D04 | test | suite enorme per un gate locale | 998 file, 280.584 righe, 44% del TypeScript | gate lungo, vedi `eros/evidence/baseline-run.txt` | P2 | in locale test mirati, completo in CI | 1 |
| D05 | qualità | soppressioni sparse | 127 `eslint-disable`, 13 `@ts-ignore`, 11 `any` | rischio basso: pochi `any` | P3 | non aggiungerne di nuovi | 2+ |
| D06 | toolchain | due compilatori TypeScript | `@typescript/typescript6` 6.0.2 + `@typescript/native` 7.0.2 | migrazione upstream in corso | P3 | non interferire | nessuna |
| D07 | sicurezza | vulnerabilità nelle dipendenze | 21 totali, 3 in runtime (1 alta) | rischio reale se esposto | P1 | aggiornare al primo tag compatibile | 1 |
| D08 | privacy | telemetria PostHog attiva | chiave in `config/defaults.json`, 12 file | dati di clienti a un terzo | P1 | rimuovere e bloccare l'uscita | 3 |
| D09 | prodotto | MARS / DigitalOcean | 5.871 righe | superficie e lock-in inutili | P2 | rimuovere | 3 |
| D10 | documentazione | deriva fra scheda e pin | la scheda F32 cita Agent Server 1.64.1, `config/defaults.json` dice 1.65.0 | fiducia nelle prove | P3 | allineare quando tocchiamo F32 | 2 |
| D11 | prodotto | Progetti dietro interruttore sperimentale | `projects` in Settings → Experimental | funzione centrale per EROS ma instabile | P2 | incapsulare, non dipendere dall'interruttore | 2 |
| D12 | architettura | nessun audit log delle azioni | assente nel codice | impossibile ricostruire chi ha fatto cosa | P1 | event stream nel Control Plane | 4 |
| D13 | architettura | nessuna persistenza relazionale di prodotto | SQLite locale + file | niente query su progetti, task, costi | P1 | PostgreSQL nel Control Plane | 4 |
| D14 | avvio | primo avvio dipende dalla rete | `uvx` scarica agent-server e automation a runtime | installazione fragile e lenta | P2 | immagine preconfezionata EROS | 4 |
| D15 | supply chain | immagine Docker senza SBOM | ~2 GB, non scansionata | vulnerabilità invisibili | P2 | `docker scout` appena la rete lo consente | 1 |
| D16 | repository | clone superficiale | `.git` 13 MB, nessuna storia | merge con upstream impossibile finché non si allinea | P2 | `git fetch --unshallow` in background | 1 |
| D17 | repository | evidenze upstream nel repo | `.agents/.../backfills/*.json`, 28.700 righe | peso e rumore nei diff | P3 | valutare esclusione nel fork | 3 |
| D18 | piattaforme | codice Windows | `README.windows.md`, test di installazione Windows | manutenzione inutile per EROS | P3 | ignorare, non rimuovere | nessuna |
| D19 | sicurezza | nessun limite di frequenza | nessun rate limit sull'ingress | se esposto, è la prima cosa che salta | P1 | nginx + limiti | 7 |

## Debito che creiamo noi, da evitare dall'inizio

| ID | Rischio | Regola |
| --- | --- | --- |
| E01 | patch sparse dentro file upstream | ogni modifica elencata in `eros/UPSTREAM_DIVERGENCES.md` |
| E02 | seconda verità sullo stato del progetto | il Control Plane è l'unica fonte; la UI non salva stato di prodotto |
| E03 | orchestrazione duplicata con automation | automation esegue, EROS decide; nessun secondo scheduler |
| E04 | memoria duplicata | `MEMORY.md` upstream è la memoria; EROS aggiunge solo decisioni |
| E05 | test che toccano servizi veri | test del Control Plane su database effimero, mai su quello di produzione |

## Come si aggiorna questo registro

Si aggiunge una riga quando un fatto misurato cambia idea sul lavoro. Si toglie quando la correzione è provata da
un'evidenza. Il registro non si "pulisce": si chiude.
