-- Caches the latest App Store and TestFlight versions synced from App Store Connect.
CREATE TABLE IF NOT EXISTS app_version_cache (
    app_store_id text PRIMARY KEY,
    payload jsonb NOT NULL,
    fetched_at timestamptz NOT NULL DEFAULT now()
);
