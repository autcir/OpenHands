# ADR 0005: L'editor è OpenVSCode, non un IDE scritto da noi

Stato: accettata
Data: 2026-12-01

## Contesto

La presenza di Monaco e xterm nelle dipendenze non dimostra che esista un IDE. Verificato sul codice:

- Monaco serve a mostrare diff e file (`@monaco-editor/react`, `src/components/features/diff-viewer`).
- xterm serve al terminale web (`@xterm/xterm`, `src/components/features/terminal`).
- L'editor completo esiste già: l'Agent Server avvia `openvscode-server` e lo serve sotto `/vscode` sulla stessa origine,
  tramite `OH_VSCODE_BASE_PATH`. Il percorso è configurabile (`config/defaults.json` → `paths.vscodeBasePath`), la porta
  interna è 8001 e non viene mai pubblicata.

Quindi il punto della roadmap "integriamo OpenVSCode Server" è già risolto a monte.

## Decisione

Non costruiamo un editor. Usiamo OpenVSCode Server come editor del progetto, aperto dall'icona già presente nel
pannello destro della conversazione (nuova scheda del browser, URL fornito dall'Agent Server), e aggiungiamo solo ciò che
manca al contorno:

- gestione repository e worktree nel Control Plane;
- apertura dell'editor sul percorso di un worktree specifico;
- diff, commit e pull request nella UI EROS, con il linguaggio già presente in Canvas.

Theia non si valuta: aggiunge un secondo ecosistema per un problema già risolto.

## Conseguenze

- Nessun language server da mantenere, nessuna estensione da riscrivere.
- L'isolamento dell'editor è quello dell'Agent Server: stesso token, stessa origine. È un limite noto upstream (un path
  prefix non isola il localStorage), da gestire con policy di rete nella fase 7.
- Se il percorso `/vscode` non fosse raggiungibile in un deployment, il diagnostico va cercato nella configurazione
  dell'ingress, non nel codice dell'editor.

## Prove

- `config/defaults.json`, chiavi `ports.vscode`, `paths.vscodeBasePath` e relativi commenti.
- `src/api/vscode` e `src/components/features/terminal` per l'uso lato UI.
- `software-agent-sdk/openhands-agent-server/openhands/agent_server/vscode_service.py` e `vscode_router.py`.
- `docs/SELF_HOSTING.md` upstream sul compromesso del path prefix.

## Alternative scartate

**Costruire un IDE sopra Monaco.** Mesi di lavoro per replicare qualcosa che c'è già e funziona.

**Theia.** Ecosistema diverso, peso maggiore, integrazione con l'Agent Server tutta da scrivere.
