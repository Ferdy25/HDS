-- Metadata-only ETL: one fact per durable habit mutation, never the payload.
-- All timestamps are grouped in UTC. These are sync events, not completed habits.
CREATE TABLE sync_activity_facts (
    account_id uuid NOT NULL,
    cursor bigint NOT NULL,
    event_day date NOT NULL,
    entity_type text NOT NULL,
    operation text NOT NULL,
    version bigint NOT NULL,
    PRIMARY KEY (account_id, cursor),
    FOREIGN KEY (account_id, cursor) REFERENCES sync_changes(account_id, cursor) ON DELETE CASCADE
);
CREATE INDEX sync_activity_facts_account_day ON sync_activity_facts(account_id, event_day);
-- Serialize backfill with new sync writes; migration itself is transactional.
LOCK TABLE sync_changes IN SHARE ROW EXCLUSIVE MODE;
INSERT INTO sync_activity_facts(account_id,cursor,event_day,entity_type,operation,version)
SELECT account_id,cursor,(created_at AT TIME ZONE 'UTC')::date,entity_type,operation,version
FROM sync_changes;
CREATE FUNCTION hds_capture_sync_activity() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO sync_activity_facts(account_id,cursor,event_day,entity_type,operation,version)
    VALUES (NEW.account_id,NEW.cursor,(NEW.created_at AT TIME ZONE 'UTC')::date,NEW.entity_type,NEW.operation,NEW.version);
    RETURN NEW;
END;
$$;
CREATE TRIGGER hds_sync_activity_capture AFTER INSERT ON sync_changes
FOR EACH ROW EXECUTE FUNCTION hds_capture_sync_activity();
CREATE VIEW sync_activity_daily AS
SELECT account_id,event_day,entity_type,operation,count(*) AS total
FROM sync_activity_facts
GROUP BY account_id,event_day,entity_type,operation;
