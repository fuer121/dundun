const pageSize = 500

export function workoutFeed(db) {
  // Keep the three-column workouts table writable by the previous server.
  // Its INSERTs also fire the trigger if we roll back and later upgrade again.
  if (!db.prepare("SELECT 1 FROM sqlite_schema WHERE type='table' AND name='workout_feed'").get()) {
    db.exec('BEGIN IMMEDIATE')
    try {
      db.exec(`CREATE TABLE workout_feed(
          seq INTEGER PRIMARY KEY,
          user TEXT NOT NULL, id TEXT NOT NULL,
          cursor TEXT NOT NULL DEFAULT (hex(randomblob(16))),
          UNIQUE(user,id), UNIQUE(user,cursor),
          FOREIGN KEY(user,id) REFERENCES workouts(user,id) ON DELETE CASCADE);
        INSERT INTO workout_feed(user,id) SELECT user,id FROM workouts ORDER BY rowid;
        CREATE INDEX workout_feed_page ON workout_feed(user,seq);
        CREATE TRIGGER workout_received AFTER INSERT ON workouts BEGIN
          INSERT INTO workout_feed(user,id) VALUES(NEW.user,NEW.id);
        END;`)
      db.exec('COMMIT')
    } catch (error) { db.exec('ROLLBACK'); throw error }
  }
  const position = db.prepare('SELECT seq FROM workout_feed WHERE user=? AND cursor=?')
  const page = db.prepare(`SELECT f.cursor,w.data FROM workout_feed f
    JOIN workouts w ON w.user=f.user AND w.id=f.id
    WHERE f.user=? AND f.seq>? ORDER BY f.seq LIMIT ?`)
  return {
    position(user,cursor) {
      if (cursor == null) return 0
      if (typeof cursor === 'string') return position.get(user,cursor)?.seq
    },
    read(user,after,cursor) {
      const rows = page.all(user,after,pageSize+1)
      const hasMore = rows.length > pageSize
      if (hasMore) rows.pop()
      return {
        changes:rows.map(row=>JSON.parse(row.data)),
        nextCursor:rows.at(-1)?.cursor ?? cursor ?? null,
        hasMore
      }
    }
  }
}
