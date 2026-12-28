const day = 86400000
const epoch = Date.UTC(2001,0,1)

// All participants share the same civil dates, even when their devices are in different zones.
export function beijingMidnight(time) {
  const offset = 8*3600000
  return Math.floor((time+offset)/day)*day-offset
}

export function raceDeadline(started) {
  return beijingMidnight(started)+7*day
}

// The same database transaction credits both the total and its calendar day.
export function competition(db) {
  db.exec(`CREATE TABLE IF NOT EXISTS competition_days(
      round TEXT NOT NULL, user TEXT NOT NULL REFERENCES users ON DELETE CASCADE,
      day INTEGER NOT NULL CHECK(day BETWEEN 0 AND 6), score INTEGER NOT NULL,
      PRIMARY KEY(round,user,day));
    CREATE TRIGGER IF NOT EXISTS clear_duel_days AFTER DELETE ON challenges
      BEGIN DELETE FROM competition_days WHERE round=OLD.round; END;
    CREATE TRIGGER IF NOT EXISTS clear_rematch_days AFTER UPDATE OF round ON challenges
      BEGIN DELETE FROM competition_days WHERE round=OLD.round; END;
    CREATE TRIGGER IF NOT EXISTS clear_group_days AFTER DELETE ON race_members
      BEGIN DELETE FROM competition_days WHERE round=OLD.round AND user=OLD.user; END;
    CREATE TABLE IF NOT EXISTS competition_results(
      round TEXT NOT NULL, a TEXT NOT NULL REFERENCES users ON DELETE CASCADE,
      b TEXT NOT NULL REFERENCES users ON DELETE CASCADE, outcome INTEGER NOT NULL,
      PRIMARY KEY(round,a,b));
    CREATE INDEX IF NOT EXISTS results_by_pair ON competition_results(a,b);
    CREATE INDEX IF NOT EXISTS results_by_opponent ON competition_results(b);`)
  const sql = text => db.prepare(text)
  const add = sql(`INSERT INTO competition_days VALUES(?,?,?,?)
    ON CONFLICT(round,user,day) DO UPDATE SET score=score+excluded.score`)
  const days = sql('SELECT day,score FROM competition_days WHERE round=? AND user=?')
  // Save the result before a rematch, an unfriend, or cleanup can remove the original round.
  // Each pair is stored in account order, including pairs who become friends after racing.
  const duels = sql(`INSERT OR IGNORE INTO competition_results
    SELECT round,min(sender,recipient),max(sender,recipient),
      CASE WHEN inviter=min(sender,recipient) THEN sign(hostCount-guestCount) ELSE sign(guestCount-hostCount) END
    FROM friendships JOIN challenges USING(link)
    WHERE (sender=? OR recipient=?) AND started IS NOT NULL AND deadline<=?`)
  const groups = sql(`INSERT OR IGNORE INTO competition_results
    SELECT r.round,a.user,b.user,sign(a.score-b.score) FROM races r
    JOIN race_members a ON a.round=r.round JOIN race_members b ON b.round=r.round AND a.user<b.user
    WHERE r.started IS NOT NULL AND r.deadline<=? AND (r.deadline<=? OR r.round IN
      (SELECT round FROM race_members WHERE user=?))`)
  const purge = sql('DELETE FROM races WHERE (started IS NULL AND deadline<=?) OR deadline<=?')
  const record = sql(`SELECT count(*) FILTER (WHERE outcome=?) AS wins,
    count(*) FILTER (WHERE outcome=?) AS losses, count(*) FILTER (WHERE outcome=0) AS draws
    FROM competition_results WHERE a=min(?,?) AND b=max(?,?)`)
  const duel = sql(`UPDATE challenges SET
      hostCount=hostCount+CASE WHEN inviter=? THEN ? ELSE 0 END,
      guestCount=guestCount+CASE WHEN inviter<>? THEN ? ELSE 0 END
    WHERE link IN (SELECT link FROM friendships WHERE accepted=1 AND (sender=? OR recipient=?))
      AND started<=? AND deadline>? RETURNING round,deadline`)
  const group = sql(`UPDATE race_members SET score=score+? WHERE user=? AND joined=1
    AND EXISTS (SELECT 1 FROM races r WHERE r.round=race_members.round AND r.started<=? AND r.deadline>?)
    RETURNING round,(SELECT deadline FROM races r WHERE r.round=race_members.round) AS deadline`)
  return {
    record(id, workout, received) {
      const start = epoch + workout.startedAt * 1000
      if (start > received) return
      const {count} = workout
      const rows = duel.all(id,count,id,count,id,id,start,received)
      rows.push(...group.all(count,id,start,received))
      for (const {round,deadline} of rows) {
        // Pre-upgrade rounds keep their promised deadline and total, without invented daily scores.
        if (deadline === beijingMidnight(deadline)) add.run(round,id,Math.floor((start-(deadline-7*day))/day),count)
      }
    },
    daily(round,id,total) {
      const counts = Array(7).fill(0)
      for (const row of days.all(round,id)) counts[row.day] = row.score
      // Old versions stored no receipt times, so they cannot reliably reconstruct scored days.
      return counts.reduce((a,b)=>a+b) === total ? counts : null
    },
    settle(id,time) {
      const cutoff = time-7*day
      db.exec('BEGIN IMMEDIATE')
      try {
        duels.run(id,id,time)
        groups.run(time,cutoff,id)
        purge.run(time,cutoff)
        db.exec('COMMIT')
      } catch (error) { db.exec('ROLLBACK'); throw error }
    },
    history(id,other) {
      const win = id < other ? 1 : -1
      return record.get(win,-win,id,other,id,other)
    }
  }
}
