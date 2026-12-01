# ADR 0008: Registro eventi append-only con catena e outbox

Data: 2026-12-01
Stato: accettata

## Contesto

Serve la storia di ciò che è successo, non un log applicativo. La storia deve resistere a una modifica locale,
non deve perdere eventi se la consegna fallisce, e non deve far credere di essere più forte di quanto sia.

## Decisione

1. Tabella `eros.events` senza `UPDATE` né `DELETE` (trigger più revoca dei permessi).
2. Catena di hash applicata dal database: il trigger verifica che `prev_hash` coincida con l'ultimo `hash` sotto
   lock consultivo e assegna `seq`.
3. Forma canonica del payload: solo tipi con rappresentazione univoca, niente numeri frazionari.
4. Transactional outbox: l'evento e la sua pubblicazione nascono nella stessa transazione.
5. Checkpoint firmato esterno nella fase 4, perché la catena da sola non prova l'assenza di manomissioni.

## Alternative scartate

| Alternativa | Perché no |
| --- | --- |
| Solo tabella con `created_at` | nessuna prova che l'ordine non sia stato riscritto |
| Catena calcolata solo nell'applicazione | un errore dell'applicazione scrive un evento fuori catena e nessuno se ne accorge |
| Pubblicazione diretta su un broker | un broker lento tiene aperta la transazione e con essa i lock |
| Catena di hash presentata come immutabilità | falso: chi controlla il database può ricalcolare tutto |

## Conseguenze

- Il registro è più lento in scrittura (un lock consultivo per evento). Accettato: gli eventi si scrivono decine
  al secondo, non migliaia.
- `seq` è globale, non per progetto. Il cursore di un progetto è comunque `seq`, filtrato.
- La verifica completa richiede un punto di ancoraggio esterno: fino ad allora `GET /events/verify` trova le
  modifiche locali, non dimostra l'assenza di manomissioni. È scritto in `EVENT_CONTRACT.md` §7.

## Verifica

`db-tests.sh`: catena corretta accettata, `prev_hash` errato rifiutato, evento modificato e cancellato rifiutati,
payload frazionario rifiutato, doppio outbox rifiutato. `events.test.mjs`: catena costruita, manomessa e
troncata, con il limite dimostrato.
