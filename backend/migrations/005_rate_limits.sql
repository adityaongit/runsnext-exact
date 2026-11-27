-- Fixed-window request counters. Serverless instances share no memory, so each count lives here.
-- bucket is a keyed digest of the policy and its subject (client IP address or account), never the raw value.
CREATE TABLE IF NOT EXISTS rate_limits (
    bucket text PRIMARY KEY,
    window_start timestamptz NOT NULL,
    hits integer NOT NULL,
    expires_at timestamptz NOT NULL
);
CREATE INDEX IF NOT EXISTS rate_limit_expiry ON rate_limits(expires_at);
