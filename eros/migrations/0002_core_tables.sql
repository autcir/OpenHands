-- EROS Control Plane - migrazione 0002
-- Tabelle del dominio. Nessun identificativo OpenHands come chiave primaria.

BEGIN;

-- ---------------------------------------------------------------------------
-- Progetti
-- ---------------------------------------------------------------------------
CREATE TABLE eros.projects (
  id               eros.eros_id PRIMARY KEY,
  slug             text        NOT NULL,
  name             text        NOT NULL,
  goal             text        NOT NULL DEFAULT '',
  status           text        NOT NULL DEFAULT 'active',
  default_branch   text        NOT NULL,
  settings         jsonb       NOT NULL DEFAULT '{}'::jsonb,
  created_at       eros.ts     NOT NULL DEFAULT now(),
  updated_at       eros.ts     NOT NULL DEFAULT now(),
  archived_at      eros.ts,
  version          bigint      NOT NULL DEFAULT 1,

  CONSTRAINT projects_slug_format CHECK (slug ~ '^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$'),
  CONSTRAINT projects_name_len CHECK (char_length(name) BETWEEN 1 AND 120),
  CONSTRAINT projects_status CHECK (status IN ('active', 'archived')),
  CONSTRAINT projects_archived_consistent CHECK (
    (status = 'archived') = (archived_at IS NOT NULL)
  ),
  CONSTRAINT projects_version_positive CHECK (version > 0)
);

CREATE UNIQUE INDEX projects_slug_key ON eros.projects (lower(slug));
CREATE INDEX projects_status_created_idx ON eros.projects (status, created_at DESC, id DESC);

CREATE TRIGGER projects_touch BEFORE UPDATE ON eros.projects
  FOR EACH ROW EXECUTE FUNCTION eros.touch_version();

-- ---------------------------------------------------------------------------
-- Repository
-- ---------------------------------------------------------------------------
CREATE TABLE eros.repositories (
  id               eros.eros_id PRIMARY KEY,
  project_id       eros.eros_id NOT NULL REFERENCES eros.projects (id) ON DELETE RESTRICT,
  name             text        NOT NULL,
  provider         text        NOT NULL,
  owner            text,
  repo_name        text,
  clone_url        text,
  default_branch   text        NOT NULL,
  local_path       text,
  credential_ref   text,
  status           text        NOT NULL DEFAULT 'active',
  created_at       eros.ts     NOT NULL DEFAULT now(),
  updated_at       eros.ts     NOT NULL DEFAULT now(),
  archived_at      eros.ts,
  version          bigint      NOT NULL DEFAULT 1,
  -- Serve alle foreign key composte dei task: un task non puo' puntare a un
  -- repository di un altro progetto.
  CONSTRAINT repositories_id_project_key UNIQUE (id, project_id),

  CONSTRAINT repositories_name_format CHECK (name ~ '^[a-z0-9](?:[a-z0-9._-]{0,62})$'),
  CONSTRAINT repositories_provider CHECK (provider IN ('github', 'gitlab', 'bitbucket', 'local')),
  CONSTRAINT repositories_provider_fields CHECK (
    (provider = 'local' AND local_path IS NOT NULL AND local_path LIKE '/%')
    OR (provider <> 'local' AND owner IS NOT NULL AND repo_name IS NOT NULL AND clone_url IS NOT NULL)
  ),
  CONSTRAINT repositories_status CHECK (status IN ('active', 'archived')),
  CONSTRAINT repositories_archived_consistent CHECK (
    (status = 'archived') = (archived_at IS NOT NULL)
  ),
  CONSTRAINT repositories_version_positive CHECK (version > 0)
);

CREATE UNIQUE INDEX repositories_project_name_key ON eros.repositories (project_id, lower(name));
CREATE INDEX repositories_project_idx ON eros.repositories (project_id, created_at DESC);

CREATE TRIGGER repositories_touch BEFORE UPDATE ON eros.repositories
  FOR EACH ROW EXECUTE FUNCTION eros.touch_version();

-- ---------------------------------------------------------------------------
-- Profili agente (riferimento al profilo dell'Agent Server, non suo id)
-- ---------------------------------------------------------------------------
CREATE TABLE eros.agent_profiles (
  id                      eros.eros_id PRIMARY KEY,
  name                    text    NOT NULL,
  provider                text    NOT NULL,
  model                   text    NOT NULL,
  agent_server_profile_id text    NOT NULL,
  capabilities            text[]  NOT NULL DEFAULT '{}',
  max_cost_usd            eros.money,
  max_iterations          integer NOT NULL DEFAULT 100,
  enabled                 boolean NOT NULL DEFAULT true,
  created_at              eros.ts NOT NULL DEFAULT now(),
  updated_at              eros.ts NOT NULL DEFAULT now(),
  version                 bigint  NOT NULL DEFAULT 1,

  CONSTRAINT agent_profiles_name_len CHECK (char_length(name) BETWEEN 1 AND 120),
  CONSTRAINT agent_profiles_iterations CHECK (max_iterations BETWEEN 1 AND 10000),
  CONSTRAINT agent_profiles_version_positive CHECK (version > 0)
);

CREATE UNIQUE INDEX agent_profiles_name_key ON eros.agent_profiles (lower(name));

CREATE TRIGGER agent_profiles_touch BEFORE UPDATE ON eros.agent_profiles
  FOR EACH ROW EXECUTE FUNCTION eros.touch_version();

-- ---------------------------------------------------------------------------
-- Task
-- ---------------------------------------------------------------------------
CREATE TABLE eros.tasks (
  id                 eros.eros_id PRIMARY KEY,
  project_id         eros.eros_id NOT NULL REFERENCES eros.projects (id) ON DELETE RESTRICT,
  repository_id      eros.eros_id,
  title              text    NOT NULL,
  body               text,
  status             text    NOT NULL DEFAULT 'todo',
  priority           text    NOT NULL DEFAULT 'normal',
  assignee_agent_id  eros.eros_id REFERENCES eros.agent_profiles (id) ON DELETE RESTRICT,
  requires_evidence  boolean NOT NULL DEFAULT true,
  created_at         eros.ts NOT NULL DEFAULT now(),
  updated_at         eros.ts NOT NULL DEFAULT now(),
  closed_at          eros.ts,
  version            bigint  NOT NULL DEFAULT 1,

  CONSTRAINT tasks_id_project_key UNIQUE (id, project_id),
  CONSTRAINT tasks_title_len CHECK (char_length(title) BETWEEN 1 AND 200),
  CONSTRAINT tasks_status CHECK (
    status IN ('todo', 'ready', 'running', 'review', 'blocked', 'done', 'cancelled')
  ),
  CONSTRAINT tasks_priority CHECK (priority IN ('low', 'normal', 'high', 'urgent')),
  CONSTRAINT tasks_closed_consistent CHECK (
    (status IN ('done', 'cancelled')) = (closed_at IS NOT NULL)
  ),
  CONSTRAINT tasks_running_has_assignee CHECK (
    status <> 'running' OR assignee_agent_id IS NOT NULL
  ),
  CONSTRAINT tasks_version_positive CHECK (version > 0),
  CONSTRAINT tasks_repository_same_project
    FOREIGN KEY (repository_id, project_id)
    REFERENCES eros.repositories (id, project_id) ON DELETE RESTRICT
);

CREATE INDEX tasks_project_status_idx ON eros.tasks (project_id, status, created_at DESC);
CREATE INDEX tasks_assignee_idx ON eros.tasks (assignee_agent_id) WHERE assignee_agent_id IS NOT NULL;

CREATE TRIGGER tasks_touch BEFORE UPDATE ON eros.tasks
  FOR EACH ROW EXECUTE FUNCTION eros.touch_version();

-- ---------------------------------------------------------------------------
-- Dipendenze fra task
-- ---------------------------------------------------------------------------
CREATE TABLE eros.task_dependencies (
  project_id          eros.eros_id NOT NULL,
  task_id             eros.eros_id NOT NULL,
  depends_on_task_id  eros.eros_id NOT NULL,
  kind                text        NOT NULL DEFAULT 'blocks',
  created_at          eros.ts     NOT NULL DEFAULT now(),

  PRIMARY KEY (task_id, depends_on_task_id),
  CONSTRAINT task_dependencies_no_self CHECK (task_id <> depends_on_task_id),
  CONSTRAINT task_dependencies_kind CHECK (kind IN ('blocks', 'relates')),
  CONSTRAINT task_dependencies_task_same_project
    FOREIGN KEY (task_id, project_id)
    REFERENCES eros.tasks (id, project_id) ON DELETE CASCADE,
  CONSTRAINT task_dependencies_target_same_project
    FOREIGN KEY (depends_on_task_id, project_id)
    REFERENCES eros.tasks (id, project_id) ON DELETE CASCADE
);

CREATE INDEX task_dependencies_target_idx ON eros.task_dependencies (depends_on_task_id);

-- Un ciclo e' un dato invalido: lo rifiuta il database, non solo il servizio.
CREATE OR REPLACE FUNCTION eros.task_dependency_check_cycle() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  creates_cycle boolean;
BEGIN
  WITH RECURSIVE walk (id) AS (
    SELECT NEW.depends_on_task_id
    UNION
    SELECT d.depends_on_task_id
      FROM eros.task_dependencies d
      JOIN walk w ON d.task_id = w.id
  )
  SELECT EXISTS (SELECT 1 FROM walk WHERE id = NEW.task_id) INTO creates_cycle;

  IF creates_cycle THEN
    RAISE EXCEPTION 'task.dependency_cycle: % -> %', NEW.task_id, NEW.depends_on_task_id
      USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$$;

CREATE CONSTRAINT TRIGGER task_dependencies_no_cycle
  AFTER INSERT OR UPDATE ON eros.task_dependencies
  DEFERRABLE INITIALLY IMMEDIATE
  FOR EACH ROW EXECUTE FUNCTION eros.task_dependency_check_cycle();

-- ---------------------------------------------------------------------------
-- Run
-- ---------------------------------------------------------------------------
CREATE TABLE eros.runs (
  id                eros.eros_id PRIMARY KEY,
  project_id        eros.eros_id NOT NULL REFERENCES eros.projects (id) ON DELETE RESTRICT,
  task_id           eros.eros_id,
  repository_id     eros.eros_id NOT NULL,
  agent_id          eros.eros_id NOT NULL REFERENCES eros.agent_profiles (id) ON DELETE RESTRICT,
  workspace_id      eros.eros_id,
  status            text    NOT NULL DEFAULT 'queued',
  system            text    NOT NULL DEFAULT 'system1',
  attempt           integer NOT NULL DEFAULT 1,
  cost_usd          eros.money NOT NULL DEFAULT 0,
  tokens_in         bigint  NOT NULL DEFAULT 0,
  tokens_out        bigint  NOT NULL DEFAULT 0,
  error_code        text,
  error_message     text,
  error_retryable   boolean,
  created_at        eros.ts NOT NULL DEFAULT now(),
  updated_at        eros.ts NOT NULL DEFAULT now(),
  started_at        eros.ts,
  ended_at          eros.ts,
  version           bigint  NOT NULL DEFAULT 1,

  CONSTRAINT runs_status CHECK (
    status IN ('queued', 'preparing', 'running', 'waiting_approval',
               'reviewing', 'completed', 'failed', 'cancelled')
  ),
  CONSTRAINT runs_system CHECK (system IN ('system1', 'system2')),
  CONSTRAINT runs_attempt_positive CHECK (attempt >= 1),
  CONSTRAINT runs_tokens_non_negative CHECK (tokens_in >= 0 AND tokens_out >= 0),
  CONSTRAINT runs_version_positive CHECK (version > 0),
  CONSTRAINT runs_ended_consistent CHECK (
    (status IN ('completed', 'failed', 'cancelled')) = (ended_at IS NOT NULL)
  ),
  CONSTRAINT runs_failed_has_error CHECK (
    status <> 'failed'
    OR (error_code IS NOT NULL AND error_retryable IS NOT NULL)
  ),
  CONSTRAINT runs_repository_same_project
    FOREIGN KEY (repository_id, project_id)
    REFERENCES eros.repositories (id, project_id) ON DELETE RESTRICT,
  CONSTRAINT runs_task_same_project
    FOREIGN KEY (task_id, project_id)
    REFERENCES eros.tasks (id, project_id) ON DELETE RESTRICT
);

-- Un solo run attivo per task: la regola vale anche sotto concorrenza.
CREATE UNIQUE INDEX runs_one_active_per_task
  ON eros.runs (task_id)
  WHERE task_id IS NOT NULL
    AND status IN ('queued', 'preparing', 'running', 'waiting_approval', 'reviewing');

CREATE INDEX runs_project_status_idx ON eros.runs (project_id, status, created_at DESC);
CREATE INDEX runs_task_idx ON eros.runs (task_id, created_at DESC) WHERE task_id IS NOT NULL;

CREATE TRIGGER runs_touch BEFORE UPDATE ON eros.runs
  FOR EACH ROW EXECUTE FUNCTION eros.touch_version();

-- ---------------------------------------------------------------------------
-- Workspace
-- ---------------------------------------------------------------------------
CREATE TABLE eros.workspaces (
  id             eros.eros_id PRIMARY KEY,
  project_id     eros.eros_id NOT NULL REFERENCES eros.projects (id) ON DELETE RESTRICT,
  repository_id  eros.eros_id NOT NULL REFERENCES eros.repositories (id) ON DELETE RESTRICT,
  run_id         eros.eros_id NOT NULL REFERENCES eros.runs (id) ON DELETE CASCADE,
  kind           text    NOT NULL,
  path           text    NOT NULL,
  branch         text    NOT NULL,
  base_ref       text,
  status         text    NOT NULL DEFAULT 'allocated',
  created_at     eros.ts NOT NULL DEFAULT now(),
  released_at    eros.ts,

  CONSTRAINT workspaces_kind CHECK (kind IN ('worktree', 'clone', 'container')),
  CONSTRAINT workspaces_path_absolute CHECK (path LIKE '/%'),
  CONSTRAINT workspaces_status CHECK (status IN ('allocated', 'ready', 'released')),
  CONSTRAINT workspaces_released_consistent CHECK (
    (status = 'released') = (released_at IS NOT NULL)
  )
);

CREATE INDEX workspaces_run_idx ON eros.workspaces (run_id);
-- Due run non possono avere lo stesso percorso attivo.
CREATE UNIQUE INDEX workspaces_active_path_key
  ON eros.workspaces (path) WHERE status <> 'released';

ALTER TABLE eros.runs
  ADD CONSTRAINT runs_workspace_fk
  FOREIGN KEY (workspace_id) REFERENCES eros.workspaces (id) ON DELETE SET NULL;

-- ---------------------------------------------------------------------------
-- Approvazioni
-- ---------------------------------------------------------------------------
CREATE TABLE eros.approvals (
  id                  eros.eros_id PRIMARY KEY,
  project_id          eros.eros_id NOT NULL REFERENCES eros.projects (id) ON DELETE RESTRICT,
  subject_type        text    NOT NULL,
  subject_id          eros.eros_id NOT NULL,
  kind                text    NOT NULL,
  status              text    NOT NULL DEFAULT 'pending',
  requested_by_type   text    NOT NULL,
  requested_by_id     text    NOT NULL,
  decided_by_type     text,
  decided_by_id       text,
  reason              text,
  request_payload     jsonb   NOT NULL DEFAULT '{}'::jsonb,
  expires_at          eros.ts NOT NULL,
  created_at          eros.ts NOT NULL DEFAULT now(),
  updated_at          eros.ts NOT NULL DEFAULT now(),
  decided_at          eros.ts,
  version             bigint  NOT NULL DEFAULT 1,

  CONSTRAINT approvals_subject_type CHECK (
    subject_type IN ('run', 'task', 'repository_access', 'spend')
  ),
  CONSTRAINT approvals_kind CHECK (
    kind IN ('deploy', 'destructive_action', 'spend', 'access', 'policy_override')
  ),
  CONSTRAINT approvals_status CHECK (
    status IN ('pending', 'approved', 'rejected', 'expired', 'cancelled')
  ),
  CONSTRAINT approvals_requester_type CHECK (requested_by_type IN ('user', 'agent', 'system')),
  CONSTRAINT approvals_decider_type CHECK (
    decided_by_type IS NULL OR decided_by_type IN ('user', 'agent', 'system')
  ),
  CONSTRAINT approvals_decision_consistent CHECK (
    (status IN ('approved', 'rejected')) =
      (decided_by_id IS NOT NULL AND decided_at IS NOT NULL)
  ),
  CONSTRAINT approvals_no_self_decision CHECK (
    decided_by_id IS NULL OR decided_by_id <> requested_by_id
  ),
  CONSTRAINT approvals_expiry_after_creation CHECK (expires_at > created_at),
  CONSTRAINT approvals_version_positive CHECK (version > 0)
);

CREATE INDEX approvals_project_status_idx ON eros.approvals (project_id, status, created_at DESC);
CREATE INDEX approvals_subject_idx ON eros.approvals (subject_type, subject_id);

CREATE TRIGGER approvals_touch BEFORE UPDATE ON eros.approvals
  FOR EACH ROW EXECUTE FUNCTION eros.touch_version();

-- ---------------------------------------------------------------------------
-- Prove
-- ---------------------------------------------------------------------------
CREATE TABLE eros.evidence (
  id          eros.eros_id PRIMARY KEY,
  project_id  eros.eros_id NOT NULL REFERENCES eros.projects (id) ON DELETE RESTRICT,
  run_id      eros.eros_id NOT NULL REFERENCES eros.runs (id) ON DELETE RESTRICT,
  task_id     eros.eros_id,
  kind        text    NOT NULL,
  uri         text    NOT NULL,
  checksum    text    NOT NULL,
  summary     text    NOT NULL DEFAULT '',
  created_at  eros.ts NOT NULL DEFAULT now(),

  CONSTRAINT evidence_kind CHECK (
    kind IN ('test', 'build', 'diff', 'screenshot', 'log', 'review')
  ),
  CONSTRAINT evidence_checksum_sha256 CHECK (checksum ~ '^sha256:[0-9a-f]{64}$'),
  CONSTRAINT evidence_uri_len CHECK (char_length(uri) BETWEEN 1 AND 2048),
  CONSTRAINT evidence_task_same_project
    FOREIGN KEY (task_id, project_id)
    REFERENCES eros.tasks (id, project_id) ON DELETE RESTRICT
);

CREATE INDEX evidence_run_idx ON eros.evidence (run_id, created_at);
CREATE UNIQUE INDEX evidence_run_checksum_key ON eros.evidence (run_id, checksum);

-- ---------------------------------------------------------------------------
-- Policy, budget, decisioni
-- ---------------------------------------------------------------------------
CREATE TABLE eros.policies (
  id          eros.eros_id PRIMARY KEY,
  scope_type  text    NOT NULL,
  scope_id    eros.eros_id,
  kind        text    NOT NULL,
  rules       jsonb   NOT NULL,
  enabled     boolean NOT NULL DEFAULT true,
  created_at  eros.ts NOT NULL DEFAULT now(),
  updated_at  eros.ts NOT NULL DEFAULT now(),
  version     bigint  NOT NULL DEFAULT 1,

  CONSTRAINT policies_scope CHECK (scope_type IN ('global', 'project', 'agent')),
  CONSTRAINT policies_scope_id_consistent CHECK (
    (scope_type = 'global') = (scope_id IS NULL)
  ),
  CONSTRAINT policies_kind CHECK (
    kind IN ('allowed_tools', 'forbidden_paths', 'max_spend', 'require_approval', 'evidence_required')
  ),
  CONSTRAINT policies_version_positive CHECK (version > 0)
);

CREATE UNIQUE INDEX policies_scope_kind_key
  ON eros.policies (scope_type, coalesce(scope_id, '00000000-0000-0000-0000-000000000000'::uuid), kind);

CREATE TRIGGER policies_touch BEFORE UPDATE ON eros.policies
  FOR EACH ROW EXECUTE FUNCTION eros.touch_version();

CREATE TABLE eros.budgets (
  id          eros.eros_id PRIMARY KEY,
  scope_type  text    NOT NULL,
  scope_id    eros.eros_id NOT NULL,
  period      text    NOT NULL,
  limit_usd   eros.money NOT NULL,
  spent_usd   eros.money NOT NULL DEFAULT 0,
  reset_at    eros.ts NOT NULL,
  created_at  eros.ts NOT NULL DEFAULT now(),
  updated_at  eros.ts NOT NULL DEFAULT now(),
  version     bigint  NOT NULL DEFAULT 1,

  CONSTRAINT budgets_scope CHECK (scope_type IN ('project', 'agent')),
  CONSTRAINT budgets_period CHECK (period IN ('day', 'week', 'month', 'total')),
  CONSTRAINT budgets_spent_non_negative CHECK (spent_usd >= 0),
  CONSTRAINT budgets_version_positive CHECK (version > 0)
);

CREATE UNIQUE INDEX budgets_scope_period_key ON eros.budgets (scope_type, scope_id, period);

CREATE TRIGGER budgets_touch BEFORE UPDATE ON eros.budgets
  FOR EACH ROW EXECUTE FUNCTION eros.touch_version();

CREATE TABLE eros.decisions (
  id          eros.eros_id PRIMARY KEY,
  project_id  eros.eros_id NOT NULL REFERENCES eros.projects (id) ON DELETE RESTRICT,
  title       text    NOT NULL,
  body        text    NOT NULL,
  status      text    NOT NULL DEFAULT 'proposed',
  adr_path    text,
  created_at  eros.ts NOT NULL DEFAULT now(),
  decided_at  eros.ts,

  CONSTRAINT decisions_status CHECK (status IN ('proposed', 'accepted', 'superseded')),
  CONSTRAINT decisions_title_len CHECK (char_length(title) BETWEEN 1 AND 200),
  CONSTRAINT decisions_decided_consistent CHECK (
    (status <> 'proposed') = (decided_at IS NOT NULL)
  )
);

-- ---------------------------------------------------------------------------
-- Mappatura esplicita degli identificativi OpenHands
-- ---------------------------------------------------------------------------
CREATE TABLE eros.openhands_links (
  id                eros.eros_id PRIMARY KEY,
  project_id        eros.eros_id NOT NULL REFERENCES eros.projects (id) ON DELETE RESTRICT,
  run_id            eros.eros_id REFERENCES eros.runs (id) ON DELETE CASCADE,
  workspace_id      eros.eros_id REFERENCES eros.workspaces (id) ON DELETE CASCADE,
  kind              text NOT NULL,
  external_id       text NOT NULL,
  external_host     text NOT NULL DEFAULT '',
  observed_version  text,
  created_at        eros.ts NOT NULL DEFAULT now(),
  last_seen_at      eros.ts NOT NULL DEFAULT now(),

  CONSTRAINT openhands_links_kind CHECK (
    kind IN ('project', 'conversation', 'workspace', 'worktree', 'agent_profile', 'agent_execution', 'event')
  ),
  CONSTRAINT openhands_links_external_len CHECK (char_length(external_id) BETWEEN 1 AND 128)
);

CREATE UNIQUE INDEX openhands_links_external_key
  ON eros.openhands_links (kind, external_host, external_id);
-- Al massimo una conversazione per run: e' il legame che il dominio espone.
CREATE UNIQUE INDEX openhands_links_one_conversation_per_run
  ON eros.openhands_links (run_id)
  WHERE kind = 'conversation' AND run_id IS NOT NULL;

COMMIT;
