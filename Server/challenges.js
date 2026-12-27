import { randomUUID } from 'node:crypto'

const week = 7 * 24 * 60 * 60 * 1000
const swiftEpoch = Date.UTC(2001,0,1)
function check(ok) {
  if (!ok) throw Object.assign(new Error(), {status:409})
}

export function challenges(db, now = Date.now) {
  db.exec(`CREATE TABLE IF NOT EXISTS challenges(
    link TEXT PRIMARY KEY REFERENCES friendships ON DELETE CASCADE,
    round TEXT UNIQUE NOT NULL, inviter TEXT NOT NULL, started INTEGER, deadline INTEGER NOT NULL,
    hostCount INTEGER NOT NULL DEFAULT 0, guestCount INTEGER NOT NULL DEFAULT 0)`)
  const sql = text => db.prepare(text)
  const read = sql('SELECT * FROM challenges WHERE link=?')
  const award = sql(`UPDATE challenges SET
    hostCount=hostCount+CASE WHEN inviter=? THEN ? ELSE 0 END,
    guestCount=guestCount+CASE WHEN inviter<>? THEN ? ELSE 0 END
    WHERE started<=? AND deadline>? AND link IN
      (SELECT link FROM friendships WHERE accepted=1 AND (sender=? OR recipient=?))`)
  return {
    // Called inside the workout insert transaction, only for new workout IDs.
    record(id, workout) {
      const received = now()
      const start = swiftEpoch + workout.startedAt * 1000
      if (start > received) return
      award.run(id,workout.count,id,workout.count,start,received,id,id)
    },
    act(id, action, link, round) {
      check(typeof link === 'string' && sql(`SELECT 1 FROM friendships WHERE link=?
        AND accepted=1 AND ? IN (sender,recipient)`).get(link,id))
      const current = read.get(link)
      const time = now()
      if (action === 'invite') {
        check(!current || current.deadline <= time)
        sql(`INSERT OR REPLACE INTO challenges(link,round,inviter,deadline) VALUES(?,?,?,?)`)
          .run(link,randomUUID(),id,time+week)
        return
      }
      check(current && current.round === round && current.deadline > time)
      if (action === 'join') {
        check(current.started == null && current.inviter !== id)
        sql('UPDATE challenges SET started=?,deadline=? WHERE link=?').run(time,time+week,link)
      } else {
        check(action === 'dismiss' && current.started == null)
        sql('DELETE FROM challenges WHERE link=?').run(link)
      }
    },
    view(id, link) {
      const row = read.get(link)
      if (!row) return null
      const host = row.inviter === id
      const finished = row.deadline <= now()
      if (finished && row.started == null) return null
      return {round:row.round, deadline:row.deadline/1000,
        state:row.started == null ? (host ? 'sent' : 'received') : (finished ? 'finished' : 'active'),
        mine:host ? row.hostCount : row.guestCount, theirs:host ? row.guestCount : row.hostCount}
    }
  }
}
