CREATE TABLE workspace_revisions (
    account_id uuid PRIMARY KEY REFERENCES accounts ON DELETE CASCADE,
    revision bigint NOT NULL DEFAULT 0,
    changed_in xid8
);

CREATE FUNCTION seed_workspace_revision() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO workspace_revisions(account_id) VALUES(NEW.id);
    RETURN NULL;
END;
$$;

CREATE TRIGGER account_workspace_revision AFTER INSERT ON accounts
    FOR EACH ROW EXECUTE FUNCTION seed_workspace_revision();

INSERT INTO workspace_revisions(account_id) SELECT id FROM accounts;

ALTER TABLE builds ADD COLUMN dashboard_fingerprint bytea
    GENERATED ALWAYS AS (sha256(jsonb_send(data))) STORED;
CREATE INDEX dashboard_build_order ON builds (
    project_id, (status IN ('queued','running','approval')) DESC,
    (data->>'startedAt') DESC NULLS LAST, id DESC
);

-- Share the indexed sort and limit between the response and its revision.
CREATE FUNCTION project_dashboard_builds(project uuid) RETURNS TABLE(data jsonb, fingerprint bytea)
    LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT b.data,b.dashboard_fingerprint FROM builds b WHERE b.project_id=project
    ORDER BY (b.status IN ('queued','running','approval')) DESC,(b.data->>'startedAt') DESC NULLS LAST,b.id DESC
    LIMIT 30;
$$;

CREATE FUNCTION project_dashboard_fingerprint(project uuid) RETURNS bytea
    LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT sha256(COALESCE(string_agg(b.fingerprint,''::bytea ORDER BY position),''::bytea))
    FROM project_dashboard_builds(project) WITH ORDINALITY AS b(data,fingerprint,position);
$$;

CREATE TABLE workspace_project_builds (
    project_id uuid PRIMARY KEY REFERENCES projects ON DELETE CASCADE,
    fingerprint bytea NOT NULL DEFAULT sha256(''::bytea)
);

INSERT INTO workspace_project_builds(project_id,fingerprint)
SELECT id,project_dashboard_fingerprint(id) FROM projects p
WHERE EXISTS (SELECT 1 FROM builds b WHERE b.project_id=p.id);

CREATE FUNCTION refresh_workspace_project_builds() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    affected uuid[];
    project uuid;
    previous bytea;
    latest bytea;
BEGIN
    CASE TG_OP
        WHEN 'INSERT' THEN SELECT array_agg(DISTINCT project_id) INTO affected FROM new_builds;
        WHEN 'DELETE' THEN SELECT array_agg(DISTINCT project_id) INTO affected FROM old_builds;
        WHEN 'UPDATE' THEN
            SELECT array_agg(DISTINCT changed.id) INTO affected
            FROM new_builds n FULL JOIN old_builds o USING (id)
            CROSS JOIN LATERAL (VALUES (n.project_id),(o.project_id)) changed(id)
            WHERE (n.project_id,n.status,n.dashboard_fingerprint)
                IS DISTINCT FROM (o.project_id,o.status,o.dashboard_fingerprint);
    END CASE;

    FOR project IN SELECT id FROM projects WHERE id=ANY(affected) ORDER BY id LOOP
        -- Serialize the projection with concurrent work for this project. Read builds
        -- after the lock so the fingerprint includes any preceding commit.
        SELECT fingerprint INTO previous FROM workspace_project_builds WHERE project_id=project FOR NO KEY UPDATE;
        IF NOT FOUND THEN
            INSERT INTO workspace_project_builds(project_id) VALUES(project) ON CONFLICT DO NOTHING;
            SELECT fingerprint INTO previous FROM workspace_project_builds WHERE project_id=project FOR NO KEY UPDATE;
        END IF;
        latest := project_dashboard_fingerprint(project);
        IF latest IS DISTINCT FROM previous THEN
            UPDATE workspace_project_builds SET fingerprint=latest WHERE project_id=project;
        END IF;
    END LOOP;
    RETURN NULL;
END;
$$;

-- Transition tables use one bounded projection per affected project, including batch upserts.
CREATE TRIGGER workspace_project_builds_inserted AFTER INSERT ON builds
    REFERENCING NEW TABLE AS new_builds FOR EACH STATEMENT EXECUTE FUNCTION refresh_workspace_project_builds();
CREATE TRIGGER workspace_project_builds_updated AFTER UPDATE ON builds
    REFERENCING OLD TABLE AS old_builds NEW TABLE AS new_builds
    FOR EACH STATEMENT EXECUTE FUNCTION refresh_workspace_project_builds();
CREATE TRIGGER workspace_project_builds_deleted AFTER DELETE ON builds
    REFERENCING OLD TABLE AS old_builds FOR EACH STATEMENT EXECUTE FUNCTION refresh_workspace_project_builds();

CREATE FUNCTION touch_workspace_revision() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    row_data record;
    owner_id uuid;
    transaction_id xid8 := pg_current_xact_id();
BEGIN
    IF TG_OP = 'DELETE' THEN row_data := OLD;
    ELSE row_data := NEW;
    END IF;

    CASE TG_TABLE_NAME
        WHEN 'accounts' THEN owner_id := row_data.id;
        WHEN 'connections' THEN owner_id := row_data.account_id;
        WHEN 'projects' THEN
            SELECT c.account_id INTO owner_id FROM connections c WHERE c.id=row_data.connection_id;
        WHEN 'workspace_project_builds' THEN
            SELECT c.account_id INTO owner_id FROM projects p JOIN connections c ON c.id=p.connection_id
            WHERE p.id=row_data.project_id;
            -- Synchronize with watch changes before deciding whether builds are visible.
            PERFORM 1 FROM workspace_revisions WHERE account_id=owner_id FOR NO KEY UPDATE;
            IF NOT EXISTS (SELECT 1 FROM projects WHERE id=row_data.project_id AND watched) THEN RETURN NULL; END IF;
    END CASE;

    IF owner_id IS NOT NULL THEN
        UPDATE workspace_revisions SET revision=revision+1,changed_in=transaction_id
        WHERE account_id=owner_id AND changed_in IS DISTINCT FROM transaction_id;
    END IF;
    RETURN NULL;
END;
$$;

-- Defer revision locks until commit, after action, project, and outbox work.
-- Each account receives at most one revision write per transaction.
CREATE CONSTRAINT TRIGGER preferences_workspace_changed AFTER UPDATE ON accounts
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
    WHEN (OLD.preferences IS DISTINCT FROM NEW.preferences)
    EXECUTE FUNCTION touch_workspace_revision();

CREATE CONSTRAINT TRIGGER connections_workspace_membership AFTER INSERT OR DELETE ON connections
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION touch_workspace_revision();
CREATE CONSTRAINT TRIGGER connections_workspace_changed AFTER UPDATE ON connections
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
    WHEN ((OLD.provider,OLD.label,OLD.needs_reconnect) IS DISTINCT FROM (NEW.provider,NEW.label,NEW.needs_reconnect))
    EXECUTE FUNCTION touch_workspace_revision();

CREATE CONSTRAINT TRIGGER projects_workspace_membership AFTER INSERT OR DELETE ON projects
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION touch_workspace_revision();
CREATE CONSTRAINT TRIGGER projects_workspace_changed AFTER UPDATE ON projects
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
    WHEN ((OLD.name,OLD.repository,OLD.watched,OLD.monitoring_mode)
          IS DISTINCT FROM (NEW.name,NEW.repository,NEW.watched,NEW.monitoring_mode))
    EXECUTE FUNCTION touch_workspace_revision();

CREATE CONSTRAINT TRIGGER workspace_project_builds_changed AFTER UPDATE ON workspace_project_builds
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
    WHEN (OLD.fingerprint IS DISTINCT FROM NEW.fingerprint)
    EXECUTE FUNCTION touch_workspace_revision();
