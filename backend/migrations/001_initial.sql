CREATE TABLE accounts (
    id uuid PRIMARY KEY, apple_subject text NOT NULL UNIQUE,
    apple_refresh_token text, created_at timestamptz NOT NULL DEFAULT now(),
    preferences jsonb NOT NULL DEFAULT '{"success":true,"failure":true,"approval":true,"started":false}'
);
CREATE TABLE sessions (
    id uuid PRIMARY KEY, account_id uuid NOT NULL REFERENCES accounts ON DELETE CASCADE,
    refresh_hash text NOT NULL UNIQUE, expires_at timestamptz NOT NULL,
    revoked_at timestamptz, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE consumed_apple_tokens (hash text PRIMARY KEY, expires_at timestamptz NOT NULL);
CREATE TABLE oauth_states (
    hash text PRIMARY KEY, account_id uuid NOT NULL REFERENCES accounts ON DELETE CASCADE,
    expires_at timestamptz NOT NULL
);
CREATE TABLE connections (
    id uuid PRIMARY KEY, account_id uuid NOT NULL REFERENCES accounts ON DELETE CASCADE,
    provider text NOT NULL CHECK(provider IN ('circleci','vercel')), label text NOT NULL,
    credential text NOT NULL, scope_id text, needs_reconnect boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE projects (
    id uuid PRIMARY KEY, connection_id uuid NOT NULL REFERENCES connections ON DELETE CASCADE,
    remote_id text NOT NULL, name text NOT NULL, repository text,
    metadata jsonb NOT NULL DEFAULT '{}', watched boolean NOT NULL DEFAULT false,
    baseline_at timestamptz, last_polled_at timestamptz, next_poll_at timestamptz NOT NULL DEFAULT now(),
    lease_until timestamptz, lease_id uuid, failure_count integer NOT NULL DEFAULT 0,
    last_error text, UNIQUE(connection_id, remote_id)
);
CREATE TABLE builds (
    id uuid PRIMARY KEY, project_id uuid NOT NULL REFERENCES projects ON DELETE CASCADE,
    remote_id text NOT NULL, status text NOT NULL, data jsonb NOT NULL,
    observed_at timestamptz NOT NULL DEFAULT now(), UNIQUE(project_id, remote_id)
);
CREATE TABLE events (
    id uuid PRIMARY KEY, account_id uuid NOT NULL REFERENCES accounts ON DELETE CASCADE,
    build_id uuid NOT NULL REFERENCES builds ON DELETE CASCADE,
    status text NOT NULL, occurred_at timestamptz NOT NULL, data jsonb NOT NULL,
    UNIQUE(build_id, status, occurred_at)
);
CREATE TABLE devices (
    id text NOT NULL, account_id uuid NOT NULL REFERENCES accounts ON DELETE CASCADE,
    token text NOT NULL, environment text NOT NULL CHECK(environment IN ('sandbox','production')),
    updated_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(account_id,id), UNIQUE(token,environment)
);
CREATE TABLE live_activities (
    id text NOT NULL, account_id uuid NOT NULL REFERENCES accounts ON DELETE CASCADE,
    build_id uuid NOT NULL REFERENCES builds ON DELETE CASCADE,
    token text NOT NULL, environment text NOT NULL CHECK(environment IN ('sandbox','production')),
    expires_at timestamptz NOT NULL DEFAULT now() + interval '8 hours',
    PRIMARY KEY(account_id,id), UNIQUE(token,environment)
);
CREATE TABLE outbox (
    id uuid PRIMARY KEY, account_id uuid NOT NULL REFERENCES accounts ON DELETE CASCADE,
    event_id uuid REFERENCES events ON DELETE CASCADE,
    target_id text NOT NULL, target_kind text NOT NULL CHECK(target_kind IN ('device','activity')),
    token text NOT NULL, environment text NOT NULL, payload jsonb NOT NULL,
    attempts integer NOT NULL DEFAULT 0, next_attempt_at timestamptz NOT NULL DEFAULT now(),
    delivered_at timestamptz, lease_until timestamptz, last_error text,
    created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(event_id,target_kind,target_id)
);
CREATE TABLE actions (
    id uuid PRIMARY KEY, account_id uuid NOT NULL REFERENCES accounts ON DELETE CASCADE,
    project_id uuid NOT NULL REFERENCES projects ON DELETE CASCADE,
    build_id uuid REFERENCES builds ON DELETE CASCADE,
    idempotency_key text NOT NULL, request_hash text NOT NULL,
    kind text NOT NULL, request jsonb NOT NULL, status text NOT NULL DEFAULT 'pending',
    provider_response jsonb, error text, created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(account_id,idempotency_key)
);
CREATE INDEX due_projects ON projects(next_poll_at) WHERE watched;
CREATE INDEX account_events ON events(account_id, occurred_at DESC, id DESC);
CREATE INDEX pending_outbox ON outbox(next_attempt_at) WHERE delivered_at IS NULL;
CREATE INDEX account_connections ON connections(account_id);
CREATE INDEX project_builds ON builds(project_id, observed_at DESC);
CREATE TABLE widget_tokens (
    account_id uuid NOT NULL REFERENCES accounts ON DELETE CASCADE,
    device_id text NOT NULL, token_hash text NOT NULL UNIQUE,
    expires_at timestamptz NOT NULL DEFAULT now() + interval '90 days',
    PRIMARY KEY(account_id,device_id)
);
