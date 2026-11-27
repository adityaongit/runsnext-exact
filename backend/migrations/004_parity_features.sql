ALTER TABLE projects ADD COLUMN follow_mode text NOT NULL DEFAULT 'all'
    CHECK (follow_mode IN ('all', 'mine'));

CREATE TABLE auto_approvals (
    build_id uuid PRIMARY KEY REFERENCES builds ON DELETE CASCADE,
    account_id uuid NOT NULL REFERENCES accounts ON DELETE CASCADE,
    project_id uuid NOT NULL REFERENCES projects ON DELETE CASCADE,
    armed_at timestamptz NOT NULL DEFAULT now(),
    approved_gate_ids text[] NOT NULL DEFAULT '{}'
);

CREATE INDEX account_auto_approvals ON auto_approvals(account_id);

DROP TRIGGER projects_workspace_changed ON projects;
CREATE CONSTRAINT TRIGGER projects_workspace_changed AFTER UPDATE ON projects
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
    WHEN ((OLD.name,OLD.repository,OLD.watched,OLD.monitoring_mode,OLD.follow_mode)
          IS DISTINCT FROM (NEW.name,NEW.repository,NEW.watched,NEW.monitoring_mode,NEW.follow_mode))
    EXECUTE FUNCTION touch_workspace_revision();

CREATE FUNCTION touch_auto_approval_revision() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    owner_id uuid;
    transaction_id xid8 := pg_current_xact_id();
BEGIN
    owner_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.account_id ELSE NEW.account_id END;
    IF owner_id IS NOT NULL THEN
        UPDATE workspace_revisions SET revision=revision+1,changed_in=transaction_id
        WHERE account_id=owner_id AND changed_in IS DISTINCT FROM transaction_id;
    END IF;
    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER auto_approvals_workspace_changed AFTER INSERT OR DELETE ON auto_approvals
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
    EXECUTE FUNCTION touch_auto_approval_revision();
