-- User-chosen display order for watched projects across Mac and iPhone.
-- NULL falls back to alphabetical order after any ordered projects.
ALTER TABLE projects ADD COLUMN IF NOT EXISTS sort_order integer;

DROP TRIGGER IF EXISTS projects_workspace_changed ON projects;
CREATE CONSTRAINT TRIGGER projects_workspace_changed AFTER UPDATE ON projects
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
    WHEN ((OLD.name,OLD.repository,OLD.watched,OLD.monitoring_mode,OLD.follow_mode,OLD.sort_order)
          IS DISTINCT FROM (NEW.name,NEW.repository,NEW.watched,NEW.monitoring_mode,NEW.follow_mode,NEW.sort_order))
    EXECUTE FUNCTION touch_workspace_revision();
