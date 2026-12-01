# ADR 0011: OpenAPI 3.1 e JSON Schema come fonte normativa

Data: 2026-12-01
Stato: accettata

## Contesto

I contratti HTTP devono impedire modifiche incompatibili non intenzionali. Un documento scritto a mano in
Markdown non lo fa, e un tipo TypeScript genera il client ma non dice cosa è ammesso sul filo.

## Decisione

1. `eros/openapi/eros-v1.yaml` è la fonte normativa dei contratti HTTP.
2. Gli schemi delle risorse stanno in `eros/schemas/*.json` e sono riferiti dal documento: una sola definizione,
   usata dall'API e dai test.
3. Le macchine a stati stanno in `eros/schemas/state-machines.json`: API, eventi e test leggono lo stesso file.
4. I test di contratto girano con il runner integrato di Node 26 (`node --test`), senza framework aggiunti.
5. La validazione usa `ajv` 8, già presente nel lockfile come dipendenza transitiva di electron-builder, e il
   meta-schema ufficiale OpenAPI 3.1 copiato in `eros/schemas/`.

## Alternative scartate

| Alternativa | Perché no |
| --- | --- |
| Markdown come fonte | non verificabile in automatico |
| Tipi TypeScript come fonte | descrivono il client, non il filo; e il client si genera dopo |
| Aggiungere Redocly o Spectral | dipendenza nuova non approvata; `npm ci` non le ha |
| Validare a mano | nessuna garanzia che una modifica rompa qualcosa |

## Conseguenze

- Nessuna dipendenza npm aggiunta. `ajv` e `js-yaml` sono già nell'albero; se spariscono, i test falliscono con un
  messaggio esplicito invece di saltare.
- Il meta-schema ufficiale è copiato: 34 KB con la sua nota di provenienza in `eros/schemas/README.md`.
- Una deviazione dichiarata: il nodo `$dynamicRef: "#meta"` viene sostituito con `true` perché ajv 8 non lo
  risolve sul documento completo. Gli Schema Object inline sono compilati separatamente, quindi un schema
  malformato fallisce comunque. Dettagli in `API_CONTRACT.md` §12.

## Verifica

`node --test eros/tests/contract/*.test.mjs`: 45 test, 45 passati. Fra questi, la validazione del documento
contro il meta-schema, la risoluzione di tutti i `$ref`, la coerenza fra azioni dell'API e macchina a stati, e il
rifiuto di un documento senza `info.version`.
