-- Drive stores ciphertext; HDS retains the version coordinator.
CREATE TABLE journal_drive_accounts (
    account_id uuid PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    drive_id text NOT NULL CHECK (length(drive_id) BETWEEN 1 AND 180),
    connected_at timestamptz NOT NULL DEFAULT now()
);
-- Preserve the last server-backed version before moving a journal to Drive.
-- Purging legacy storage is a separate, explicitly verified operation.
CREATE TABLE journal_drive_legacy_heads (
    account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    doc text NOT NULL,
    version bigint NOT NULL,
    manifest jsonb NOT NULL,
    PRIMARY KEY(account_id,doc)
);
