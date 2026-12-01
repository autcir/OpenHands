# Modello dati PostgreSQL

Fonte normativa dello schema: `eros/migrations/*.sql`. Questo documento spiega le scelte e come si verificano.

## 1. Versione del database

Bersaglio dichiarato: **PostgreSQL 17**.

Provato su **PostgreSQL 18.6** (l'unico installato sulla macchina di sviluppo). Le istruzioni usate esistono tutte
in 17; l'unica differenza rilevante è che PostgreSQL 18 ha `uuidv7()` nativo e 17 no. Per questo gli
identificativi li genera l'applicazione (ADR 0007) e il database si limita a verificarli.

Comando che lo prova (output in `eros/evidence/phase2-contracts.txt`):

```sh
eros/tests/contract/db-tests.sh
```

## 2. Identificativi

Tutti gli id EROS sono UUIDv7, generati dal Control Plane. Il database li controlla con un dominio:

```sql
CREATE DOMAIN eros.eros_id AS uuid
  CHECK (substring(lower(value::text) from 15 for 1) = '7')
  CHECK (substring(lower(value::text) from 20 for 1) IN ('8','9','a','b'));
```

Perché UUIDv7 e non UUIDv4: l'ordine temporale sta nei primi 48 bit, quindi gli inserimenti restano locali
nell'indice e le pagine non si frammentano. Un UUIDv4 casuale su una tabella di eventi con milioni di righe
costa I/O.

Perché non un `bigserial`: gli id devono poter essere generati prima della scrittura, e un contatore condiviso
crea un punto di contesa su ogni inserimento.

Perché un dominio e non solo una convenzione: un id upstream che finisse in una colonna EROS per errore ha
versione 4 e viene rifiutato dall'inserimento. La prova è il test "id UUIDv4 rifiutato".

## 3. Tipi

| Tipo | Definizione | Motivo |
| --- | --- | --- |
| `eros.ts` | `timestamptz(3)` | stessa precisione dell'API (millisecondi), nessuna ambiguità di fuso |
| `eros.money` | `numeric(20,6)`, ≥ 0 | mai `float`: 0,1 + 0,2 non fa 0,3 in virgola mobile |
| `jsonb` | payload, regole, impostazioni | interrogabile, indicizzabile |
| `text` con `CHECK` | stati, tipi, provider | un `enum` PostgreSQL si migra male e non si può rimuovere un valore |

## 4. Tabelle

| Tabella | Ruolo | Righe attese in un anno |
| --- | --- | --- |
| `projects` | progetti | 10² |
| `repositories` | repository collegati | 10² |
| `agent_profiles` | agenti eseguibili | 10¹ |
| `tasks` | task | 10⁴ |
| `task_dependencies` | archi fra task | 10⁴ |
| `runs` | esecuzioni | 10⁵ |
| `workspaces` | posti di lavoro | 10⁵ |
| `approvals` | richieste e decisioni | 10⁴ |
| `evidence` | prove | 10⁵ |
| `events` | registro append-only | 10⁶ |
| `outbox` | consegna eventi | 10⁶ |
| `policies` | regole | 10² |
| `budgets` | tetti di spesa | 10² |
| `decisions` | decisioni | 10³ |
| `openhands_links` | mappatura id esterni | 10⁵ |
| `idempotency_keys` | chiavi di idempotenza | 10⁵ |
| `schema_migrations` | migrazioni applicate | 10¹ |

## 5. Foreign key e integrità

Tutte le relazioni interne usano foreign key. Regola: `ON DELETE RESTRICT` ovunque tranne dove il figlio non ha
senso senza il padre.

| Relazione | Regola | Perché |
| --- | --- | --- |
| `repositories.project_id` | RESTRICT | un progetto con repository non si cancella |
| `tasks.project_id` | RESTRICT | idem |
| `tasks.(repository_id, project_id)` | FK composta | un task non può puntare al repository di un altro progetto |
| `runs.(repository_id, project_id)`, `runs.(task_id, project_id)` | FK composta | stessa ragione |
| `task_dependencies.(task_id, project_id)`, `(depends_on_task_id, project_id)` | FK composta | le dipendenze restano nello stesso progetto |
| `workspaces.run_id` | CASCADE | il workspace non esiste senza il run |
| `evidence.run_id` | RESTRICT | una prova non sparisce con il run |
| `outbox.event_id` | RESTRICT | un evento non pubblicato non si cancella |
| `openhands_links.run_id` | CASCADE | il legame muore col run |

Le foreign key composte richiedono `UNIQUE (id, project_id)` su `repositories` e `tasks`. È un indice in più che
compra una garanzia che il servizio, da solo, potrebbe dimenticare sotto concorrenza.

## 6. Indici

Oltre alle chiavi primarie e ai vincoli unici:

| Indice | Serve a |
| --- | --- |
| `projects (status, created_at DESC, id DESC)` | elenco progetti con cursore |
| `repositories (project_id, created_at DESC)` | elenco repository |
| `tasks (project_id, status, created_at DESC)` | bacheca per stato |
| `tasks (assignee_agent_id) WHERE NOT NULL` | carico per agente |
| `runs (project_id, status, created_at DESC)` | elenco run |
| `runs_one_active_per_task` (unico parziale) | un solo run attivo per task |
| `events (project_id, seq)` | flusso eventi del progetto |
| `events (subject_type, subject_id, seq)` | storia di una risorsa |
| `events (event_type, seq)` | filtro per tipo |
| `outbox (created_at) WHERE published_at IS NULL` | dispatcher |
| `workspaces_active_path_key` (unico parziale) | due run sullo stesso percorso |
| `openhands_links_one_conversation_per_run` (unico parziale) | una conversazione per run |

Il cursore della paginazione è `(ordinamento, id)`, non `OFFSET`: con `OFFSET` una riga inserita durante lo
scorrimento fa saltare o ripetere elementi.

## 7. Concorrenza e locking ottimistico

Ogni tabella modificabile ha `version bigint NOT NULL DEFAULT 1`. Un trigger `BEFORE UPDATE` la incrementa e
aggiorna `updated_at`:

```sql
CREATE TRIGGER projects_touch BEFORE UPDATE ON eros.projects
  FOR EACH ROW EXECUTE FUNCTION eros.touch_version();
```

L'aggiornamento corretto è:

```sql
UPDATE eros.tasks SET status = $1 WHERE id = $2 AND version = $3;
```

Zero righe aggiornate significa che qualcuno è arrivato prima: il servizio risponde `412` con
`concurrency.version_mismatch`. L'ETag esposto è `"v{version}"`.

Perché non `SELECT ... FOR UPDATE`: il lock pessimistico tiene una connessione occupata mentre l'utente legge e
decide, e con un editor aperto per minuti il pool si esaurisce. Il locking ottimistico costa un retry raro.

Dove serve serializzazione vera, si usa un lock consultivo dentro la transazione. L'unico punto è la catena
degli eventi: `pg_advisory_xact_lock(hashtext('eros.events.chain'))`.

## 8. Transazioni

Confini delle operazioni che scrivono:

| Operazione | Dentro la stessa transazione |
| --- | --- |
| Creazione progetto | insert progetto, evento `project.created`, riga di outbox |
| Transizione task | lock del task, verifica guardia, update, evento `task.transitioned`, outbox |
| Avvio run | verifica unico run attivo, insert run, evento `run.queued`, outbox; la conversazione si crea dopo |
| Decisione approvazione | verifica stato `pending`, update, evento `approval.decided`, outbox |
| Registrazione prova | insert prova, evento `evidence.recorded`, outbox |

L'evento e l'outbox stanno nella stessa transazione del fatto: è il pattern transactional outbox. Se la consegna
esterna fallisce, il fatto non si perde e non si duplica.

## 9. Archiviazione e retention

| Dato | Politica |
| --- | --- |
| Progetti, repository | archiviazione logica (`archived_at`), mai cancellazione |
| Task | chiusura (`done`, `cancelled`), mai cancellazione |
| Run | nessuna cancellazione |
| Workspace | `released`, poi rimozione fisica del worktree da parte dell'Agent Server dopo `worktree_retention_hours` |
| Prove | nessuna cancellazione |
| Eventi | nessuna cancellazione; partizione mensile per data di `recorded_at` |
| Chiavi di idempotenza | cancellazione dopo 24 ore di validità (job periodico) |
| Outbox | cancellazione delle righe pubblicate dopo 7 giorni |

La partizione mensile di `events` non è nella migrazione iniziale: si aggiunge quando la tabella supera i 10
milioni di righe, con una migrazione che dichiara `PARTITION BY RANGE (recorded_at)`. Aggiungerla adesso
significherebbe pagare un costo senza beneficio.

## 10. Coerenza degli eventi

Tre livelli, dal più debole al più forte:

1. **Vincolo di catena nel database.** `prev_hash` deve coincidere con l'hash dell'ultimo evento, sotto lock
   consultivo. Impedisce l'inserimento di un evento fuori catena.
2. **Append-only.** Trigger che rifiuta `UPDATE` e `DELETE`, più revoca dei permessi al ruolo applicativo.
3. **Ancoraggio esterno.** Un checkpoint periodico `(seq, hash)` firmato e conservato fuori dal database. Senza
   questo, chi ha accesso al database può riscrivere la storia dall'inizio e ricalcolare tutti gli hash.

Il terzo livello non è nella migrazione: è nella fase 4 del roadmap. Nel frattempo `GET /events/verify` ricalcola
la catena e dice dove non torna, e il limite è scritto in `EVENT_CONTRACT.md`.

## 11. Cosa è stato verificato

`eros/tests/contract/db-tests.sh` crea un cluster temporaneo, applica le quattro migrazioni e esegue 51
assertion: vincoli di dominio, foreign key composte, cicli di dipendenza, unicità parziali, append-only, catena di
hash, payload canonico, idempotenza.

Esito del 2026-12-01: **51 passati, 0 falliti**. Output in `eros/evidence/phase2-contracts.txt`.
