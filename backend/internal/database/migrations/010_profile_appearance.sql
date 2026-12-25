-- Latest appearance only. A null field records an intentional removal.
CREATE TABLE profile_appearance (
    account_id uuid PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    revision bigint NOT NULL DEFAULT 1,
    appearance jsonb NOT NULL CHECK (jsonb_typeof(appearance) = 'object')
);
