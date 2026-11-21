ALTER TABLE projects ADD COLUMN monitoring_mode text NOT NULL DEFAULT 'legacy'
    CHECK (monitoring_mode IN ('legacy', 'webhook', 'manual'));
ALTER TABLE projects ADD COLUMN monitoring_since timestamptz NOT NULL DEFAULT now();
ALTER TABLE builds ADD COLUMN source_at timestamptz;

CREATE TABLE webhook_hooks (
    id uuid PRIMARY KEY,
    project_id uuid NOT NULL REFERENCES projects ON DELETE CASCADE,
    kind text NOT NULL CHECK (kind IN ('provider', 'circleci-signal')),
    secret text,
    generation integer NOT NULL DEFAULT 1,
    last_delivery_at timestamptz,
    verified_at timestamptz,
    UNIQUE (project_id, kind)
);
CREATE TABLE webhook_events (
    id uuid PRIMARY KEY,
    hook_id uuid NOT NULL REFERENCES webhook_hooks ON DELETE CASCADE,
    generation integer NOT NULL,
    event_key text NOT NULL,
    data jsonb NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    next_attempt_at timestamptz NOT NULL DEFAULT now(),
    processed_at timestamptz,
    outbox_ids uuid[] NOT NULL DEFAULT '{}',
    UNIQUE (hook_id, generation, event_key)
);
CREATE INDEX pending_webhook_events ON webhook_events(next_attempt_at) WHERE processed_at IS NULL;
CREATE INDEX webhook_event_retention ON webhook_events(created_at);

CREATE FUNCTION reset_moved_project_hook() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE webhook_hooks SET secret=NULL,generation=generation+1,last_delivery_at=NULL,verified_at=NULL
    WHERE project_id=NEW.id AND kind='provider';
    RETURN NULL;
END;
$$;

CREATE TRIGGER project_team_changed AFTER UPDATE OF metadata ON projects
    FOR EACH ROW WHEN ((OLD.metadata->>'teamId') IS DISTINCT FROM (NEW.metadata->>'teamId'))
    EXECUTE FUNCTION reset_moved_project_hook();

DROP INDEX due_projects;
CREATE INDEX due_projects ON projects(next_poll_at) WHERE watched AND monitoring_mode='legacy';
