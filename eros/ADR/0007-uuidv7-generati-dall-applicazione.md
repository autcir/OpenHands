# ADR 0007: UUIDv7 generati dall'applicazione

Data: 2026-12-01
Stato: accettata

## Contesto

Servono identificativi che non collidano fra installazioni, che restino ordinabili nel tempo e che non creino
contesa in scrittura. PostgreSQL 18 ha `uuidv7()`, PostgreSQL 17 no. Il bersaglio dichiarato è 17.

## Decisione

Gli id EROS sono UUIDv7 generati dal Control Plane. Il database li verifica con un dominio `eros.eros_id` che
controlla versione (7) e variante (RFC 4122).

## Alternative scartate

| Alternativa | Perché no |
| --- | --- |
| `bigserial` | decide il database, quindi l'oggetto non esiste prima dell'inserimento; un contatore condiviso crea contesa |
| UUIDv4 | casuale: indici frammentati e pagine sparse su una tabella di eventi |
| `uuidv7()` di PostgreSQL 18 | lega lo schema alla 18 e impedisce di girare sulla 17 |

## Conseguenze

- Un id si può generare prima della scrittura: serve alla chiave di idempotenza e alla correlazione degli eventi.
- Un id upstream che finisse per errore in una colonna EROS viene rifiutato: ha versione 4.
- Il controllo del dominio costa una funzione su ogni inserimento. Misurato: irrilevante rispetto al resto.

## Verifica

`db-tests.sh`: "id UUIDv4 rifiutato" e "progetto valido" passano. Funzione `eros.is_uuidv7` usata dalle fixture.
