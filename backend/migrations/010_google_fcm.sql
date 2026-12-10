-- Android signs in with Google and receives alerts through FCM; iOS and Mac keep Sign in with Apple.
-- Each account has exactly one identity. Safe to run more than once.
ALTER TABLE accounts ALTER COLUMN apple_subject DROP NOT NULL;
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS google_subject text UNIQUE;
ALTER TABLE accounts DROP CONSTRAINT IF EXISTS accounts_one_subject;
ALTER TABLE accounts ADD CONSTRAINT accounts_one_subject CHECK (num_nonnulls(apple_subject, google_subject) = 1);
-- Google ID tokens are consumed once, like Apple identity tokens.
CREATE TABLE IF NOT EXISTS consumed_google_tokens (hash text PRIMARY KEY, expires_at timestamptz NOT NULL);
-- Devices may register an FCM token. Live Activities stay Apple-only (their check is unchanged).
-- outbox.environment copies the registration and has no check of its own.
ALTER TABLE devices DROP CONSTRAINT IF EXISTS devices_environment_check;
ALTER TABLE devices ADD CONSTRAINT devices_environment_check CHECK (environment IN ('sandbox', 'production', 'fcm'));
