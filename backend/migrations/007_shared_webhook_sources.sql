-- One webhook source per remote provider project and kind, shared by every runsnext account that watches it.
-- Each verified event fans out to one delivery per subscribed project. Safe to run more than once.
CREATE TABLE IF NOT EXISTS webhook_sources (
    id uuid PRIMARY KEY,
    provider text NOT NULL CHECK (provider IN ('circleci', 'vercel')),
    -- CircleCI: the normalized project slug. Vercel: the project id.
    remote_key text NOT NULL,
    kind text NOT NULL CHECK (kind IN ('provider', 'circleci-signal')),
    secret text,
    -- The AES-GCM associated data that sealed secret. New sources use webhook-source:<id>.
    secret_context text NOT NULL,
    generation integer NOT NULL DEFAULT 1,
    -- The provider's webhook id when runsnext registered the webhook itself.
    remote_webhook_id text,
    registered_by uuid REFERENCES connections ON DELETE SET NULL,
    registration_error text,
    verified_at timestamptz,
    last_delivery_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (provider, remote_key, kind),
    UNIQUE (id, kind)
);

-- The kind column lets the database hold a project to one subscription per kind.
CREATE TABLE IF NOT EXISTS webhook_subscriptions (
    project_id uuid NOT NULL REFERENCES projects ON DELETE CASCADE,
    source_id uuid NOT NULL,
    kind text NOT NULL,
    switch_on_verify boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (project_id, source_id),
    UNIQUE (project_id, kind),
    FOREIGN KEY (source_id, kind) REFERENCES webhook_sources (id, kind) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS webhook_source_subscriptions ON webhook_subscriptions(source_id);

-- Keep the per-hook event table aside while its rows move to the per-source tables.
DO $$
BEGIN
    IF to_regclass('webhook_hooks') IS NOT NULL AND to_regclass('webhook_events_by_hook') IS NULL THEN
        ALTER TABLE webhook_events RENAME TO webhook_events_by_hook;
        ALTER TABLE webhook_events_by_hook RENAME CONSTRAINT webhook_events_pkey TO webhook_events_by_hook_pkey;
        ALTER INDEX pending_webhook_events RENAME TO pending_webhook_events_by_hook;
        ALTER INDEX webhook_event_retention RENAME TO webhook_event_retention_by_hook;
    END IF;
END;
$$;

CREATE TABLE IF NOT EXISTS webhook_events (
    id uuid PRIMARY KEY,
    source_id uuid NOT NULL REFERENCES webhook_sources ON DELETE CASCADE,
    generation integer NOT NULL,
    event_key text NOT NULL,
    data jsonb NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (source_id, event_key)
);
CREATE INDEX IF NOT EXISTS webhook_event_retention ON webhook_events(created_at);

-- One row per subscribed project, snapshotted when the event arrives. The queue message id is the delivery id.
CREATE TABLE IF NOT EXISTS webhook_deliveries (
    id uuid PRIMARY KEY,
    event_id uuid NOT NULL REFERENCES webhook_events ON DELETE CASCADE,
    project_id uuid NOT NULL REFERENCES projects ON DELETE CASCADE,
    next_attempt_at timestamptz NOT NULL DEFAULT now(),
    processed_at timestamptz,
    outbox_ids uuid[] NOT NULL DEFAULT '{}',
    UNIQUE (event_id, project_id)
);
CREATE INDEX IF NOT EXISTS pending_webhook_deliveries ON webhook_deliveries(next_attempt_at) WHERE processed_at IS NULL;
CREATE INDEX IF NOT EXISTS project_webhook_deliveries ON webhook_deliveries(project_id);

-- Each hook becomes a source that keeps the hook's id, so a configured /v1/webhooks/<id> URL keeps working,
-- and the context that sealed its secret. When several hooks point at one remote project, the earliest
-- verified hook stays (else the configured one that last received a delivery, then the lowest id); the
-- other projects subscribe to it and the dropped hooks' URLs stop verifying.
-- Events of each hook's current generation from the 30-day retention window move across. Unprocessed
-- events older than 24 hours are dropped: the queue keeps an event message for 24 hours and recovery
-- looks back as far, so nothing would process them.
DO $$
BEGIN
    IF to_regclass('webhook_hooks') IS NULL THEN RETURN; END IF;

    CREATE TEMP TABLE migrated_hooks AS
    SELECT h.id AS hook_id, h.project_id, h.kind, h.secret, h.generation, h.verified_at, h.last_delivery_at,
        c.provider, c.account_id,
        CASE WHEN c.provider = 'vercel' THEN p.remote_id
            WHEN slug.value ~* '^(gh|bb)/' THEN lower(slug.value) ELSE slug.value END AS remote_key,
        row_number() OVER (
            PARTITION BY c.provider,
                CASE WHEN c.provider = 'vercel' THEN p.remote_id
                    WHEN slug.value ~* '^(gh|bb)/' THEN lower(slug.value) ELSE slug.value END,
                h.kind
            ORDER BY h.verified_at ASC NULLS LAST, (h.secret IS NULL), h.last_delivery_at DESC NULLS LAST, h.id
        ) AS position
    FROM webhook_hooks h
    JOIN projects p ON p.id = h.project_id
    JOIN connections c ON c.id = p.connection_id
    CROSS JOIN LATERAL (SELECT regexp_replace(regexp_replace(COALESCE(p.metadata->>'slug', p.remote_id),
        '^github/', 'gh/', 'i'), '^bitbucket/', 'bb/', 'i') AS value) slug;

    INSERT INTO webhook_sources(id, provider, remote_key, kind, secret, secret_context, generation, verified_at, last_delivery_at)
    SELECT hook_id, provider, remote_key, kind, secret, 'webhook:' || account_id || ':' || hook_id, generation, verified_at, last_delivery_at
    FROM migrated_hooks WHERE position = 1
    ON CONFLICT DO NOTHING;

    INSERT INTO webhook_subscriptions(project_id, source_id, kind)
    SELECT hook.project_id, source.id, hook.kind
    FROM migrated_hooks hook
    JOIN webhook_sources source ON (source.provider, source.remote_key, source.kind) = (hook.provider, hook.remote_key, hook.kind)
    ON CONFLICT DO NOTHING;

    CREATE TEMP TABLE migrated_events AS
    SELECT e.id, e.event_key, e.data, e.created_at, e.next_attempt_at, e.processed_at, e.outbox_ids,
        hook.project_id, source.id AS source_id, source.generation
    FROM webhook_events_by_hook e
    JOIN migrated_hooks hook ON hook.hook_id = e.hook_id AND hook.generation = e.generation
    JOIN webhook_sources source ON (source.provider, source.remote_key, source.kind) = (hook.provider, hook.remote_key, hook.kind)
    WHERE e.created_at > now() - interval '30 days'
        AND (e.processed_at IS NOT NULL OR e.created_at > now() - interval '24 hours');

    INSERT INTO webhook_events(id, source_id, generation, event_key, data, created_at)
    SELECT DISTINCT ON (source_id, event_key) id, source_id, generation, event_key, data, created_at
    FROM migrated_events ORDER BY source_id, event_key, created_at, id
    ON CONFLICT DO NOTHING;

    -- The delivery keeps the old event id, which is the id of any queue message still in flight.
    INSERT INTO webhook_deliveries(id, event_id, project_id, next_attempt_at, processed_at, outbox_ids)
    SELECT old.id, event.id, old.project_id, old.next_attempt_at, old.processed_at, old.outbox_ids
    FROM migrated_events old
    JOIN webhook_events event ON event.source_id = old.source_id AND event.event_key = old.event_key
    ON CONFLICT DO NOTHING;

    DROP TABLE migrated_events;
    DROP TABLE migrated_hooks;
    DROP TABLE webhook_events_by_hook;
    DROP TABLE webhook_hooks;
END;
$$;

-- A Vercel project that moves team leaves its webhook behind in the old team. Clear the shared source's
-- secret and proof so every subscriber stops trusting it until the webhook is set up again.
CREATE OR REPLACE FUNCTION reset_moved_project_hook() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE webhook_sources s SET secret=NULL,generation=s.generation+1,last_delivery_at=NULL,verified_at=NULL
    FROM webhook_subscriptions w
    WHERE w.source_id=s.id AND w.project_id=NEW.id AND s.kind='provider' AND s.provider='vercel';
    RETURN NULL;
END;
$$;
