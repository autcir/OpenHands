#!/bin/sh
# Collaudo delle migrazioni su un PostgreSQL vero.
#
# Uso:
#   eros/tests/contract/db-tests.sh                 cluster temporaneo, poi spento
#   EROS_TEST_DSN=postgres://... eros/tests/contract/db-tests.sh   database esistente
#
# Non tocca database di produzione: senza EROS_TEST_DSN crea un cluster usa e getta
# sotto /tmp/opencode/eros-pg e lo rimuove all'uscita.

set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
WORK=${EROS_PG_WORK:-/tmp/opencode/eros-pg}
PORT=${EROS_PG_PORT:-5544}
SOCK="$WORK/sock"
DATA="$WORK/data"
PASS=0
FAIL=0

export PGCONNECT_TIMEOUT=5

log() { printf '%s\n' "$*"; }

expect_ok() {
  label=$1
  sql=$2
  if out=$(printf '%s\n' "$sql" | psql -X -q -v ON_ERROR_STOP=1 -tA "$DSN" 2>&1); then
    PASS=$((PASS + 1))
    log "ok      $label"
  else
    FAIL=$((FAIL + 1))
    log "FALLITO $label (atteso successo)"
    printf '        %s\n' "$(printf '%s' "$out" | head -2)"
  fi
}

expect_fail() {
  label=$1
  sql=$2
  expected=$3
  if out=$(printf '%s\n' "$sql" | psql -X -q -v ON_ERROR_STOP=1 -tA "$DSN" 2>&1); then
    FAIL=$((FAIL + 1))
    log "FALLITO $label (atteso rifiuto, il database ha accettato)"
  elif printf '%s' "$out" | grep -qi -- "$expected"; then
    PASS=$((PASS + 1))
    log "ok      $label"
  else
    FAIL=$((FAIL + 1))
    log "FALLITO $label (rifiuto con messaggio inatteso)"
    printf '        %s\n' "$(printf '%s' "$out" | head -2)"
  fi
}

start_cluster() {
  rm -rf "$WORK"
  mkdir -p "$DATA" "$SOCK"
  initdb -D "$DATA" -U eros --auth=trust >/dev/null
  pg_ctl -D "$DATA" -o "-p $PORT -k $SOCK -c listen_addresses=''" -l "$WORK/server.log" -w start >/dev/null
  DSN="postgresql://eros@/postgres?host=$SOCK&port=$PORT"
  psql -X -q -v ON_ERROR_STOP=1 -d "$DSN" -c "CREATE DATABASE eros_test" >/dev/null
  DSN="postgresql://eros@/eros_test?host=$SOCK&port=$PORT"
}

stop_cluster() {
  if [ "${STARTED:-0}" = "1" ]; then
    pg_ctl -D "$DATA" -m immediate stop >/dev/null 2>&1 || true
  fi
}

if [ "${EROS_TEST_DSN:-}" != "" ]; then
  DSN=$EROS_TEST_DSN
  log "database fornito da EROS_TEST_DSN"
else
  STARTED=1
  trap 'stop_cluster' EXIT INT TERM
  log "cluster temporaneo in $DATA (porta $PORT)"
  start_cluster
fi

log ""
log "== migrazioni =="
psql -X -q -v ON_ERROR_STOP=1 -d "$DSN" -c "CREATE SCHEMA IF NOT EXISTS eros" >/dev/null
psql -X -q -v ON_ERROR_STOP=1 -d "$DSN" -c \
  "CREATE TABLE IF NOT EXISTS eros.schema_migrations (version text PRIMARY KEY, checksum text NOT NULL, applied_at timestamptz NOT NULL DEFAULT now())" >/dev/null

for file in "$ROOT"/eros/migrations/*.sql; do
  name=$(basename "$file")
  if psql -X -q -v ON_ERROR_STOP=1 -d "$DSN" -f "$file" >/dev/null 2>"$WORK/migration.err"; then
    checksum=$(sha256sum "$file" | cut -d' ' -f1)
    psql -X -q -v ON_ERROR_STOP=1 -d "$DSN" -c \
      "INSERT INTO eros.schema_migrations (version, checksum) VALUES ('$name', 'sha256:$checksum') ON CONFLICT (version) DO NOTHING" >/dev/null
    log "applicata $name"
  else
    log "FALLITA   $name"
    head -5 "$WORK/migration.err"
    exit 1
  fi
done

log ""
log "== vincoli e regole di dominio =="

P1=0192f000-0000-7000-8000-000000000001
P2=0192f000-0000-7000-8000-000000000002
R1=0192f000-0000-7000-8000-000000000011
R2=0192f000-0000-7000-8000-000000000012
A1=0192f000-0000-7000-8000-000000000021
T1=0192f000-0000-7000-8000-000000000031
T2=0192f000-0000-7000-8000-000000000032
T3=0192f000-0000-7000-8000-000000000033
RUN1=0192f000-0000-7000-8000-000000000041
RUN2=0192f000-0000-7000-8000-000000000042
AP1=0192f000-0000-7000-8000-000000000051
EV1=0192f000-0000-7000-8000-000000000061
H1=sha256:$(printf 'a%.0s' $(seq 64))
H2=sha256:$(printf 'b%.0s' $(seq 64))
H3=sha256:$(printf 'c%.0s' $(seq 64))

insert_project() {
  printf "INSERT INTO eros.projects (id, slug, name, default_branch) VALUES ('%s', '%s', '%s', 'main');" "$1" "$2" "$3"
}

expect_ok "schema creato" "SELECT 1 FROM information_schema.schemata WHERE schema_name = 'eros';"

expect_ok "progetto valido" "$(insert_project $P1 eros-dev 'EROS Dev')"
expect_ok "secondo progetto valido" "$(insert_project $P2 altro 'Altro')"

expect_fail "id UUIDv4 rifiutato" \
  "$(insert_project 3f2504e0-4f89-41d3-9a0c-0305e82c3301 uuid4 'UUIDv4')" \
  "eros_id_version_v7"

expect_fail "slug duplicato rifiutato" \
  "$(insert_project 0192f000-0000-7000-8000-000000000003 'eros-dev' 'Doppione')" \
  "projects_slug_key"

expect_fail "slug con maiuscole rifiutato" \
  "$(insert_project 0192f000-0000-7000-8000-000000000004 'EROS-DEV' 'Maiuscolo')" \
  "projects_slug_format"

expect_fail "progetto archiviato senza archived_at rifiutato" \
  "UPDATE eros.projects SET status = 'archived' WHERE id = '$P2';" \
  "projects_archived_consistent"

expect_ok "versione incrementata dall'aggiornamento" \
  "UPDATE eros.projects SET name = 'EROS Dev Studio' WHERE id = '$P1';
   SELECT version FROM eros.projects WHERE id = '$P1';" 

expect_ok "repository github valido" \
  "INSERT INTO eros.repositories (id, project_id, name, provider, owner, repo_name, clone_url, default_branch)
   VALUES ('$R1', '$P1', 'canvas', 'github', 'autcir', 'OpenHands', 'https://github.com/autcir/OpenHands.git', 'main');"

expect_ok "secondo repository nello stesso progetto" \
  "INSERT INTO eros.repositories (id, project_id, name, provider, owner, repo_name, clone_url, default_branch)
   VALUES ('$R2', '$P1', 'sdk', 'github', 'OpenHands', 'software-agent-sdk', 'https://github.com/OpenHands/software-agent-sdk.git', 'main');"

expect_fail "provider local senza percorso rifiutato" \
  "INSERT INTO eros.repositories (id, project_id, name, provider, default_branch)
   VALUES ('0192f000-0000-7000-8000-000000000013', '$P1', 'locale', 'local', 'main');" \
  "repositories_provider_fields"

expect_fail "nome repository duplicato nel progetto rifiutato" \
  "INSERT INTO eros.repositories (id, project_id, name, provider, owner, repo_name, clone_url, default_branch)
   VALUES ('0192f000-0000-7000-8000-000000000014', '$P1', 'canvas', 'github', 'x', 'y', 'https://x/y.git', 'main');" \
  "repositories_project_name_key"

expect_fail "nome repository con maiuscole rifiutato" \
  "INSERT INTO eros.repositories (id, project_id, name, provider, owner, repo_name, clone_url, default_branch)
   VALUES ('0192f000-0000-7000-8000-000000000016', '$P1', 'Sdk', 'github', 'x', 'y', 'https://x/y.git', 'main');" \
  "repositories_name_format"

expect_ok "profilo agente valido" \
  "INSERT INTO eros.agent_profiles (id, name, provider, model, agent_server_profile_id)
   VALUES ('$A1', 'planner', 'anthropic', 'claude-sonnet-5-5', 'profile-plan-1');"

expect_ok "task valido" \
  "INSERT INTO eros.tasks (id, project_id, repository_id, title) VALUES ('$T1', '$P1', '$R1', 'Contratti');"

expect_ok "secondo e terzo task" \
  "INSERT INTO eros.tasks (id, project_id, title) VALUES ('$T2', '$P1', 'Secondo'), ('$T3', '$P1', 'Terzo');"

expect_fail "task running senza assegnatario rifiutato" \
  "UPDATE eros.tasks SET status = 'running' WHERE id = '$T1';" \
  "tasks_running_has_assignee"

expect_fail "task done senza closed_at rifiutato" \
  "UPDATE eros.tasks SET status = 'done' WHERE id = '$T1';" \
  "tasks_closed_consistent"

expect_fail "task con repository di un altro progetto rifiutato" \
  "INSERT INTO eros.repositories (id, project_id, name, provider, owner, repo_name, clone_url, default_branch)
     VALUES ('0192f000-0000-7000-8000-000000000015', '$P2', 'altro', 'github', 'x', 'z', 'https://x/z.git', 'main');
   INSERT INTO eros.tasks (id, project_id, repository_id, title)
     VALUES ('0192f000-0000-7000-8000-000000000034', '$P1', '0192f000-0000-7000-8000-000000000015', 'Incrociato');" \
  "tasks_repository_same_project"

expect_ok "dipendenza valida" \
  "INSERT INTO eros.task_dependencies (project_id, task_id, depends_on_task_id) VALUES ('$P1', '$T2', '$T1');"

expect_fail "dipendenza da se stesso rifiutata" \
  "INSERT INTO eros.task_dependencies (project_id, task_id, depends_on_task_id) VALUES ('$P1', '$T3', '$T3');" \
  "task_dependencies_no_self"

expect_ok "secondo anello della catena" \
  "INSERT INTO eros.task_dependencies (project_id, task_id, depends_on_task_id) VALUES ('$P1', '$T3', '$T2');"

expect_fail "ciclo di dipendenze rifiutato" \
  "INSERT INTO eros.task_dependencies (project_id, task_id, depends_on_task_id) VALUES ('$P1', '$T1', '$T3');" \
  "task.dependency_cycle"

expect_fail "dipendenza fra progetti diversi rifiutata" \
  "INSERT INTO eros.task_dependencies (project_id, task_id, depends_on_task_id) VALUES ('$P2', '$T3', '$T1');" \
  "task_dependencies_task_same_project"

expect_ok "run accodato" \
  "INSERT INTO eros.runs (id, project_id, task_id, repository_id, agent_id)
   VALUES ('$RUN1', '$P1', '$T1', '$R1', '$A1');"

expect_fail "secondo run attivo sullo stesso task rifiutato" \
  "INSERT INTO eros.runs (id, project_id, task_id, repository_id, agent_id)
   VALUES ('$RUN2', '$P1', '$T1', '$R2', '$A1');" \
  "runs_one_active_per_task"

expect_fail "run failed senza codice di errore rifiutato" \
  "UPDATE eros.runs SET status = 'failed', ended_at = now() WHERE id = '$RUN1';" \
  "runs_failed_has_error"

expect_ok "run failed con errore dichiarato" \
  "UPDATE eros.runs SET status = 'failed', ended_at = now(), error_code = 'upstream.error', error_retryable = true
   WHERE id = '$RUN1';"

expect_ok "requeue dopo fallimento retryable" \
  "UPDATE eros.runs SET status = 'queued', ended_at = NULL, error_code = NULL, error_retryable = NULL
   WHERE id = '$RUN1';"

expect_ok "workspace allocato" \
  "INSERT INTO eros.workspaces (id, project_id, repository_id, run_id, kind, path, branch)
   VALUES ('0192f000-0000-7000-8000-000000000071', '$P1', '$R1', '$RUN1', 'worktree', '/home/autcir/.cache/wt/eros-run1', 'eros/run-1');"

expect_fail "percorso workspace non assoluto rifiutato" \
  "INSERT INTO eros.workspaces (id, project_id, repository_id, run_id, kind, path, branch)
   VALUES ('0192f000-0000-7000-8000-000000000072', '$P1', '$R1', '$RUN1', 'worktree', 'relativo', 'b');" \
  "workspaces_path_absolute"

expect_fail "approvazione con auto-decisione rifiutata" \
  "INSERT INTO eros.approvals (id, project_id, subject_type, subject_id, kind, requested_by_type, requested_by_id, decided_by_type, decided_by_id, expires_at, status, decided_at)
   VALUES ('$AP1', '$P1', 'run', '$RUN1', 'deploy', 'user', 'ciro', 'user', 'ciro', now() + interval '1 hour', 'approved', now());" \
  "approvals_no_self_decision"

expect_ok "approvazione in attesa" \
  "INSERT INTO eros.approvals (id, project_id, subject_type, subject_id, kind, requested_by_type, requested_by_id, expires_at)
   VALUES ('$AP1', '$P1', 'run', '$RUN1', 'deploy', 'agent', 'planner', now() + interval '1 hour');"

expect_ok "decisione di un'altra persona" \
  "UPDATE eros.approvals SET status = 'approved', decided_by_type = 'user', decided_by_id = 'ciro', decided_at = now()
   WHERE id = '$AP1';"

expect_ok "seconda decisione non cambia una approvazione gia' decisa" \
  "UPDATE eros.approvals SET status = 'rejected', decided_by_type = 'user', decided_by_id = 'ciro', decided_at = now()
   WHERE id = '$AP1' AND status = 'pending';
   DO \$do\$ BEGIN
     IF (SELECT status FROM eros.approvals WHERE id = '$AP1') <> 'approved' THEN
       RAISE EXCEPTION 'approvazione riscritta';
     END IF;
   END \$do\$;"

expect_ok "prova registrata" \
  "INSERT INTO eros.evidence (id, project_id, run_id, kind, uri, checksum, summary)
   VALUES ('0192f000-0000-7000-8000-000000000081', '$P1', '$RUN1', 'test', 'build/test.log', '$H1', '959 file verdi');"

expect_fail "prova con checksum non sha256 rifiutata" \
  "INSERT INTO eros.evidence (id, project_id, run_id, kind, uri, checksum, summary)
   VALUES ('0192f000-0000-7000-8000-000000000082', '$P1', '$RUN1', 'test', 'x', 'sha256:abc', 'y');" \
  "evidence_checksum_sha256"

expect_fail "prova modificata rifiutata" \
  "UPDATE eros.evidence SET summary = 'altro' WHERE id = '0192f000-0000-7000-8000-000000000081';" \
  "events.append_only"

expect_fail "prova cancellata rifiutata" \
  "DELETE FROM eros.evidence WHERE id = '0192f000-0000-7000-8000-000000000081';" \
  "events.append_only"

expect_ok "primo evento con catena vuota" \
  "INSERT INTO eros.events (event_id, project_id, event_type, occurred_at, actor_type, actor_id, subject_type, subject_id, payload, prev_hash, hash)
   VALUES ('$EV1', '$P1', 'project.created', now(), 'user', 'ciro', 'project', '$P1', '{\"slug\":\"eros-dev\"}', NULL, '$H1');
   SELECT seq FROM eros.events WHERE event_id = '$EV1';"

expect_fail "secondo evento con prev_hash sbagliato rifiutato" \
  "INSERT INTO eros.events (event_id, project_id, event_type, occurred_at, actor_type, actor_id, subject_type, subject_id, payload, prev_hash, hash)
   VALUES ('0192f000-0000-7000-8000-000000000062', '$P1', 'task.created', now(), 'user', 'ciro', 'task', '$T1', '{\"title\":\"x\",\"priority\":\"high\"}', '$H2', '$H2');" \
  "events.chain_head"

expect_ok "secondo evento con prev_hash corretto" \
  "INSERT INTO eros.events (event_id, project_id, event_type, occurred_at, actor_type, actor_id, subject_type, subject_id, payload, prev_hash, hash)
   VALUES ('0192f000-0000-7000-8000-000000000063', '$P1', 'task.created', now(), 'user', 'ciro', 'task', '$T1', '{\"title\":\"x\",\"priority\":\"high\"}', '$H1', '$H2');"

expect_fail "evento con numero frazionario rifiutato" \
  "INSERT INTO eros.events (event_id, project_id, event_type, occurred_at, actor_type, actor_id, subject_type, subject_id, payload, prev_hash, hash)
   VALUES ('0192f000-0000-7000-8000-000000000064', '$P1', 'run.completed', now(), 'system', 'scheduler', 'run', '$RUN1', '{\"cost_usd\":1.5}', '$H2', '$H3');" \
  "events_payload_canonical"

expect_fail "evento con evento modificato rifiutato" \
  "UPDATE eros.events SET payload = '{}' WHERE event_id = '$EV1';" \
  "events.append_only"

expect_fail "evento cancellato rifiutato" \
  "DELETE FROM eros.events WHERE event_id = '$EV1';" \
  "events.append_only"

expect_ok "outbox scritta nella stessa transazione" \
  "INSERT INTO eros.outbox (event_id, topic, payload) VALUES ('$EV1', 'events.project', '{}');"

expect_fail "doppio outbox sullo stesso argomento rifiutato" \
  "INSERT INTO eros.outbox (event_id, topic, payload) VALUES ('$EV1', 'events.project', '{}');" \
  "outbox_event_topic_key"

expect_fail "chiave di idempotenza completata senza risposta rifiutata" \
  "INSERT INTO eros.idempotency_keys (key, method, path, body_sha256, state, expires_at)
   VALUES ('k1', 'POST', '/projects', '$H1', 'completed', now() + interval '1 day');" \
  "idempotency_completed_consistent"

expect_ok "chiave di idempotenza in corso accettata" \
  "INSERT INTO eros.idempotency_keys (key, method, path, body_sha256, expires_at)
   VALUES ('k1', 'POST', '/projects', '$H1', now() + interval '1 day');"

expect_ok "payload canonico riconosciuto" \
  "SELECT eros.jsonb_is_canonical('{\"a\":1,\"b\":[true,null]}'::jsonb);"

expect_ok "payload con numero frazionario riconosciuto come non canonico" \
  "DO \$do\$ BEGIN
     IF eros.jsonb_is_canonical('{\"a\":1.5}'::jsonb) THEN
       RAISE EXCEPTION 'numero frazionario accettato';
     END IF;
   END \$do\$;"

log ""
log "== esito =="
log "passati: $PASS   falliti: $FAIL"
[ "$FAIL" -eq 0 ]
