ALTER TABLE accounts ADD COLUMN display_name text NOT NULL DEFAULT '';
ALTER TABLE accounts ADD COLUMN bio text NOT NULL DEFAULT '';

CREATE TABLE auth_sessions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    expires_at timestamptz NOT NULL,
    revoked_at timestamptz
);
CREATE INDEX auth_sessions_account_idx ON auth_sessions(account_id);

CREATE TABLE auth_refresh_tokens (
    token_hash text PRIMARY KEY CHECK (length(token_hash) = 64),
    session_id uuid NOT NULL REFERENCES auth_sessions(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    used_at timestamptz
);
CREATE INDEX auth_refresh_session_idx ON auth_refresh_tokens(session_id);
