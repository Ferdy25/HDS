-- One current result per occurrence. Own cursor, independent of the schedule inbox.
CREATE TABLE habit_live (
 account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
 occurrence text NOT NULL, version bigserial NOT NULL, payload jsonb NOT NULL,
 PRIMARY KEY(account_id, occurrence)
);
CREATE UNIQUE INDEX habit_live_cursor ON habit_live(account_id,version);
