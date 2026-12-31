CREATE TABLE IF NOT EXISTS records (id INTEGER PRIMARY KEY AUTOINCREMENT, course_key TEXT NOT NULL, client_id TEXT NOT NULL, player_name TEXT NOT NULL, lap_frames INTEGER NOT NULL, sectors TEXT NOT NULL DEFAULT '', updated_at INTEGER NOT NULL, UNIQUE(course_key, client_id));
CREATE INDEX IF NOT EXISTS idx_records_leaderboard ON records(course_key, lap_frames ASC, updated_at ASC);
CREATE TABLE IF NOT EXISTS ghosts (record_id INTEGER PRIMARY KEY, ghost_data TEXT NOT NULL, FOREIGN KEY (record_id) REFERENCES records(id) ON DELETE CASCADE);
