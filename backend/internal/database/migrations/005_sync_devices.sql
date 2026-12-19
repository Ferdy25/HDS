-- Installation registry is account-scoped; it is not an authorization credential.
CREATE TABLE sync_devices (
    account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    device_id text NOT NULL CHECK (device_id ~ '^[0-9a-f]{32}$'),
    platform text NOT NULL CHECK (platform = 'android'),
    first_seen_at timestamptz NOT NULL DEFAULT now(),
    last_seen_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (account_id, device_id)
);
