ALTER TABLE accounts ADD COLUMN email_verified_at timestamptz;
CREATE TABLE auth_email_codes (
    purpose text NOT NULL CHECK (purpose IN ('register','verify','reset')),
    email text NOT NULL,
    account_id uuid REFERENCES accounts(id) ON DELETE CASCADE,
    code_hash text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    expires_at timestamptz NOT NULL,
    attempts integer NOT NULL DEFAULT 0,
    consumed_at timestamptz,
    PRIMARY KEY(purpose,email)
);
CREATE TABLE auth_google_links (
    subject text PRIMARY KEY,
    account_id uuid NOT NULL UNIQUE REFERENCES accounts(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now()
);
