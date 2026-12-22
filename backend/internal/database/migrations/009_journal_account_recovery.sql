-- Opt-in account recovery. A legacy vault remains private until its existing
-- key holder enables account sync. This key is sensitive server-side data.
ALTER TABLE journal_vaults ADD COLUMN account_key bytea
 CHECK (account_key IS NULL OR octet_length(account_key)=32);
