-- Account-scoped append-only mutation log. Cursor order is serialized by
-- locking the owning account row in the same transaction as each append.
-- Journal, credentials, device permissions and encryption keys are excluded.
CREATE TABLE sync_changes (
    account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    cursor bigint NOT NULL CHECK (cursor > 0),
    mutation_id text NOT NULL,
    request_hash text NOT NULL,
    entity_type text NOT NULL CHECK (entity_type IN ('habit','habit_occurrence','habit_completion','habit_schedule_override','habit_exception','habit_archive')),
    entity_id text NOT NULL,
    version bigint NOT NULL CHECK (version > 0),
    operation text NOT NULL CHECK (operation IN ('upsert','delete')),
    payload jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(account_id,cursor),
    UNIQUE(account_id,mutation_id),
    UNIQUE(account_id,entity_type,entity_id,version),
    CHECK ((operation='delete' AND payload IS NULL) OR
           (operation='upsert' AND payload IS NOT NULL AND jsonb_typeof(payload)='object'))
);
