-- Ciphertext only. Journals have no relationship to the habit change feed.
CREATE TABLE journal_vaults (
 account_id uuid PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
 verifier text NOT NULL
);
CREATE TABLE journal_heads (
 account_id uuid NOT NULL REFERENCES journal_vaults(account_id) ON DELETE CASCADE,
 doc text NOT NULL,
 version bigint NOT NULL CHECK(version > 0),
 manifest jsonb NOT NULL,
 PRIMARY KEY(account_id,doc)
);
CREATE TABLE journal_blocks (
 account_id uuid NOT NULL REFERENCES journal_vaults(account_id) ON DELETE CASCADE,
 doc text NOT NULL, blob text NOT NULL, seq integer NOT NULL CHECK(seq>=0),
 payload bytea NOT NULL, committed boolean NOT NULL DEFAULT false,
 staged_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(account_id,doc,blob,seq)
);
CREATE INDEX journal_expiry ON journal_blocks(account_id, staged_at) WHERE NOT committed;

