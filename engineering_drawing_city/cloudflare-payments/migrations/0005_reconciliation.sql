ALTER TABLE payments ADD COLUMN payer_phone TEXT;
ALTER TABLE payments ADD COLUMN firestore_synced_at TEXT;
ALTER TABLE payments ADD COLUMN last_checked_at TEXT;
