import { randomUUID } from 'node:crypto'
import { raceDeadline } from './competition.js'

const week = 7 * 24 * 60 * 60 * 1000
function check(ok) {
  if (!ok) throw Object.assign(new Error(), {status:409})
}

export function challenges(db) {
  db.exec(`CREATE TABLE IF NOT EXISTS challenges(
    link TEXT PRIMARY KEY REFERENCES friendships ON DELETE CASCADE,
    round TEXT UNIQUE NOT NULL, inviter TEXT NOT NULL, started INTEGER, deadline INTEGER NOT NULL,
    hostCount INTEGER NOT NULL DEFAULT 0, guestCount INTEGER NOT NULL DEFAULT 0)`)
  const sql = text => db.prepare(text)
  const read = sql('SELECT * FROM challenges WHERE link=?')
  return {
    act(id, action, link, round, time) {
      check(typeof link === 'string' && sql(`SELECT 1 FROM friendships WHERE link=?
        AND accepted=1 AND ? IN (sender,recipient)`).get(link,id))
      const current = read.get(link)
      if (action === 'invite') {
        check(!current || current.deadline <= time)
        sql(`INSERT INTO challenges(link,round,inviter,deadline) VALUES(?,?,?,?)
          ON CONFLICT(link) DO UPDATE SET round=excluded.round,inviter=excluded.inviter,
            deadline=excluded.deadline,started=NULL,hostCount=0,guestCount=0`)
          .run(link,randomUUID(),id,time+week)
        return
      }
      check(current && current.round === round && current.deadline > time)
      if (action === 'join') {
        check(current.started == null && current.inviter !== id)
        sql('UPDATE challenges SET started=?,deadline=? WHERE link=?').run(time,raceDeadline(time),link)
      } else {
        check(action === 'dismiss' && current.started == null)
        sql('DELETE FROM challenges WHERE link=?').run(link)
      }
    },
    view(id, link, other, time, scores) {
      const row = read.get(link)
      if (!row) return null
      const host = row.inviter === id
      const finished = row.deadline <= time
      if (finished && row.started == null) return null
      const mine = host ? row.hostCount : row.guestCount
      const theirs = host ? row.guestCount : row.hostCount
      const daily = row.started == null ? {} : {
        myDays:scores.daily(row.round,id,mine), theirDays:scores.daily(row.round,other,theirs)
      }
      return {round:row.round, deadline:row.deadline/1000,
        state:row.started == null ? (host ? 'sent' : 'received') : (finished ? 'finished' : 'active'),
        mine,theirs,...daily}
    }
  }
}
