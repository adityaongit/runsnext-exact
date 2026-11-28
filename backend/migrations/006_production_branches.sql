-- Branch patterns whose build-and-deploy runs are production deploys, not devnet.
-- The default keeps the behaviour the apps had before the setting existed.
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS production_branches text[] NOT NULL DEFAULT ARRAY['main','master']::text[];

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='accounts_production_branches_count') THEN
        ALTER TABLE accounts ADD CONSTRAINT accounts_production_branches_count
            CHECK (cardinality(production_branches) BETWEEN 1 AND 20);
    END IF;
END;
$$;

-- The workspace projection carries the patterns, so a change must move its revision.
DROP TRIGGER IF EXISTS preferences_workspace_changed ON accounts;
CREATE CONSTRAINT TRIGGER preferences_workspace_changed AFTER UPDATE ON accounts
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
    WHEN ((OLD.preferences,OLD.production_branches) IS DISTINCT FROM (NEW.preferences,NEW.production_branches))
    EXECUTE FUNCTION touch_workspace_revision();
