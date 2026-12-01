# Modello di sicurezza

Stato: **provvisorio**. I contratti di sicurezza diventano definitivi solo dopo le cinque verifiche della fase
1.5. Dove un controllo dipende da una verifica non ancora fatta, la riga lo dice.

## 1. Confini di fiducia

```
  browser  ──TLS──►  Canvas UI (statico)  ──cookie/token──►  eros-control
                                                                  │
                                                    ┌─────────────┼──────────────┐
                                                    ▼             ▼              ▼
                                              PostgreSQL    Agent Server    segreti
                                                              │
                                                              ▼
                                                     sandbox / worktree
```

| Zona | Fiducia | Chi ci parla |
| --- | --- | --- |
| Browser | non fidato | eros-control via HTTPS, stesso origin |
| Canvas UI | non fidata | è codice nel browser: nessun segreto, nessuna decisione |
| `eros-control` | fidata | database, Agent Server, servizio dei segreti |
| PostgreSQL | fidata (dati), non fidata (contenuto) | solo `eros-control` |
| Agent Server | semi-fidata | esegue codice generato da un modello |
| Sandbox | non fidata | nessuna credenziale di lunga durata |
| Segreti | fidata | solo `eros-control` e l'Agent Server |

Regola: la UI non tocca il database e non decide permessi. Il Control Plane non esegue codice di agente.

## 2. Responsabilità

| Servizio | Fa | Non fa |
| --- | --- | --- |
| Canvas UI | mostra, raccoglie input, chiama `/api/eros/v1` | non verifica permessi, non conserva segreti |
| `eros-control` | dominio, autorizzazioni, eventi, idempotenza | non esegue comandi nella sandbox |
| Agent Server | esegue l'agente, gestisce workspace e conversazione | non decide chi può fare cosa in EROS |
| PostgreSQL | integrità, append-only, catena eventi | non conosce utenti |
| Segreti | custodia e rotazione | non li espone all'API EROS |

## 3. Minacce per area

### 3.1 Accesso ai repository

| ID | Minaccia | Controllo | Stato |
| --- | --- | --- | --- |
| R1 | Token git di un progetto usato da un altro | `credential_ref` per repository, risolto dal Control Plane con il progetto del run | progetto |
| R2 | Credenziale scritta nel database o nei log | l'API accetta solo `credential_ref`; il valore non entra in EROS | implementato nei contratti |
| R3 | Clone di un repository privato dentro la sandbox e copia fuori | sandbox senza rete in uscita se non verso il proxy dei pacchetti | **verifica aperta** (fase 1.5) |
| R4 | Repository archiviato ancora clonabile | il servizio rifiuta run su repository archiviati | implementato |

### 3.2 Workspace e worktree

| ID | Minaccia | Controllo | Stato |
| --- | --- | --- | --- |
| W1 | Due run sullo stesso percorso e modifiche incrociate | indice unico parziale su `workspaces.path` dove non `released` | implementato |
| W2 | Worktree che sopravvive e tiene dati | `worktree_retention_hours`, stato `released`, rimozione fisica dall'Agent Server | progetto |
| W3 | Percorso arbitrario scelto dal client | `local_path` validato (`/` iniziale), `path` del workspace deciso dal servizio | implementato |
| W4 | Un worktree dentro la directory di un altro | il servizio alloca un percorso per run; l'unicità è nel database | implementato |

### 3.3 Segreti

| ID | Minaccia | Controllo | Stato |
| --- | --- | --- | --- |
| S1 | Segreti in chiaro nel database EROS | nessuna colonna contiene valori, solo nomi | implementato |
| S2 | Segreti nei log o negli eventi | il payload degli eventi non contiene segreti per schema; redazione nei log | progetto |
| S3 | Segreti a riposo non cifrati nell'Agent Server | dipende dall'Agent Server | **verifica aperta** |
| S4 | Segreto di un progetto letto da un agente di un altro | l'adapter inietta solo i segreti del progetto del run | progetto |

### 3.4 Agent Server

| ID | Minaccia | Controllo | Stato |
| --- | --- | --- | --- |
| A1 | Chiamate all'Agent Server senza autenticazione | chiave per conversazione, mai esposta al browser | progetto |
| A2 | Versione incompatibile che cambia il significato degli stati | `GET /meta` dichiara l'intervallo; l'adapter rifiuta di partire | implementato nel contratto |
| A3 | Agent Server compromesso che dichiara stati falsi | gli stati upstream non chiudono un run: serve una prova | implementato (mappatura) |
| A4 | Raggiungimento diretto dell'Agent Server dal browser | rete interna, solo `eros-control` | **verifica aperta** (superficie di rete) |

### 3.5 Sandbox

| ID | Minaccia | Controllo | Stato |
| --- | --- | --- | --- |
| B1 | Codice dell'agente che legge file fuori dal workspace | isolamento del container, montaggi minimi | **verifica aperta** |
| B2 | Fuga di rete verso Internet | proxy in uscita con elenco, oppure nessuna rete | **verifica aperta** |
| B3 | Escalation di privilegi dentro il container | utente non root, nessun `--privileged`, nessun socket Docker | **verifica aperta** |
| B4 | Consumo di risorse fino a fermare l'host | limiti CPU, memoria, disco per run | **verifica aperta** |

### 3.6 Eventi

| ID | Minaccia | Controllo | Stato |
| --- | --- | --- | --- |
| E1 | Modifica di un evento | trigger, revoca permessi, nessun endpoint di scrittura | implementato |
| E2 | Inserimento fuori catena | `prev_hash` verificato sotto lock consultivo | implementato |
| E3 | Riscrittura completa del registro | checkpoint firmato esterno | progetto (fase 4) |
| E4 | Troncamento della coda | checkpoint esterno | progetto (fase 4) |
| E5 | Payload con forma non canonica | `jsonb_is_canonical` nel database | implementato |
| E6 | Evento con dati personali non cancellabili | evento di cancellazione con svuotamento del payload, ruolo separato | progetto |

### 3.7 API

| ID | Minaccia | Controllo | Stato |
| --- | --- | --- | --- |
| P1 | Accesso a un progetto non proprio | `project_ids` nel token; `404` invece di `403` | implementato nel contratto |
| P2 | Ripetizione di una richiesta di scrittura | `Idempotency-Key` legata a metodo, percorso e corpo | implementato |
| P3 | Perdita di aggiornamenti concorrenti | `If-Match` e `version` | implementato |
| P4 | Enumerazione di risorse | `404` uniforme, nessun elenco senza scope | implementato nel contratto |
| P5 | Corpo enorme o profondamente annidato | limite di dimensione e di profondità al bordo | progetto |
| P6 | Iniezione SQL | query parametrizzate, nessun SQL costruito da stringhe | progetto |

### 3.8 Approvazioni

| ID | Minaccia | Controllo | Stato |
| --- | --- | --- | --- |
| V1 | Chi esegue approva se stesso | vincolo `approvals_no_self_decision`, `403` | implementato |
| V2 | Approvazione riusata per un'altra azione | `request_payload` immutabile e legato al soggetto | implementato |
| V3 | Approvazione che scade e viene comunque usata | stato `expired` verificato nella transazione | implementato |
| V4 | Approvazione data da un agente | `eras:approve` richiede token umano | progetto |
| V5 | Pressione sull'approvatore (tanti task in attesa) | limite di approvazioni pendenti per progetto, avviso | progetto |

## 4. Input obbligatori dalla fase 1.5

Le cinque verifiche aperte non sono un rinvio: sono condizioni di validità di questo modello.

| Verifica | Cosa decide | Se fallisce |
| --- | --- | --- |
| Isolamento della sandbox | se B1, B2, B3 sono mitigati o solo dichiarati | nessun run su codice di clienti |
| Cifratura dei segreti a riposo | se S3 è un rischio residuo accettabile | custodia dei segreti fuori dall'Agent Server |
| Permessi dei file di stato | se un altro utente dell'host legge workspace o segreti | nodo dedicato, utente separato |
| Superficie di rete | se A4 e P5 reggono davanti a un browser ostile | rete chiusa con proxy esplicito |
| SBOM e CVE dell'immagine | se una vulnerabilità nota è in esecuzione | aggiornamento o sostituzione dell'immagine |

Finché queste righe sono aperte, il modello si dichiara provvisorio e la fase 3 non parte.

## 5. Decisioni già prese

1. Il browser non riceve mai un token dell'Agent Server, solo l'URL della conversazione mediato dal Control Plane.
2. `credential_ref` è un nome: il valore non entra in EROS, nemmeno cifrato.
3. Un agente non può approvare. Solo un attore `user` con `eros:approve`.
4. Un run non si chiude senza prove quando il progetto le richiede.
5. Gli errori non rivelano l'esistenza di risorse di altri progetti.

## 6. Cosa manca

- Rate limiting per token e per IP: dichiarato nel contratto (`429`), non implementato.
- Rotazione delle chiavi di firma dei token.
- Registro degli accessi amministrativi.
- Penetration test sull'API.
- Verifica che l'Agent Server non accetti richieste da host diversi da `eros-control`.

Queste voci stanno nella fase 4 e 5 del roadmap. Nessuna è un requisito per la fase 2, tutte lo sono per andare in
produzione con dati di clienti.
