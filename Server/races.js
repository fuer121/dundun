import { randomUUID } from 'node:crypto'

const week = 7 * 86400000
const swiftEpoch = Date.UTC(2001,0,1)
function check(ok, status = 409) {
  if (!ok) throw Object.assign(new Error(), {status})
}

// One seat per account. A guest's seat is tied to their friendship with the host,
// so removing a friendship (even from an older client) also revokes access.
export function races(db, now) {
  db.exec(`CREATE TABLE IF NOT EXISTS races(
      round TEXT PRIMARY KEY, host TEXT NOT NULL REFERENCES users ON DELETE CASCADE,
      started INTEGER, deadline INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS race_members(
      round TEXT NOT NULL REFERENCES races ON DELETE CASCADE,
      user TEXT NOT NULL REFERENCES users ON DELETE CASCADE,
      link TEXT REFERENCES friendships ON DELETE CASCADE,
      joined INTEGER NOT NULL DEFAULT 0, score INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY(round,user));
    CREATE INDEX IF NOT EXISTS race_by_host ON races(host,deadline);
    CREATE INDEX IF NOT EXISTS race_by_deadline ON races(deadline);
    CREATE INDEX IF NOT EXISTS race_invites ON races(deadline) WHERE started IS NULL;
    CREATE INDEX IF NOT EXISTS race_by_user ON race_members(user);
    CREATE INDEX IF NOT EXISTS race_by_link ON race_members(link);
    CREATE TRIGGER IF NOT EXISTS dissolve_race AFTER DELETE ON race_members
      WHEN OLD.link IS NOT NULL AND NOT EXISTS(
        SELECT 1 FROM race_members WHERE round=OLD.round AND link IS NOT NULL)
      BEGIN DELETE FROM races WHERE round=OLD.round; END;`)
  const sql = text => db.prepare(text)
  const friend = sql(`SELECT CASE WHEN sender=? THEN recipient ELSE sender END AS user
    FROM friendships WHERE link=? AND accepted=1 AND ? IN (sender,recipient)`)
  const seat = sql('INSERT INTO race_members(round,user,link,joined) VALUES(?,?,?,?)')
  const award = sql(`UPDATE race_members SET score=score+? WHERE user=? AND joined=1
    AND EXISTS (SELECT 1 FROM races r WHERE r.round=race_members.round AND r.started<=? AND r.deadline>?)`)
  const purge = sql(`DELETE FROM races WHERE (started IS NULL AND deadline<=?) OR deadline<=?`)
  const list = sql(`SELECT r.round,r.host,r.started,r.deadline,m.joined FROM race_members m
    JOIN races r USING(round) WHERE m.user=? ORDER BY r.rowid DESC`)
  // Only the viewer's own remarks are used. Non-friends never receive account IDs or numbers.
  const roster = sql(`SELECT m.user,m.joined,m.score,coalesce(n.remark,p.nickname) AS name
    FROM race_members m JOIN profiles p ON p.user=m.user
    LEFT JOIN friendships f ON f.accepted=1 AND min(f.sender,f.recipient)=min(?,m.user)
      AND max(f.sender,f.recipient)=max(?,m.user)
    LEFT JOIN friend_notes n ON n.link=f.link AND n.user=?
    WHERE m.round=? ORDER BY m.link IS NOT NULL,m.rowid`)

  function create(id, links, time) {
    check(Array.isArray(links) && links.length >= 2 && links.length <= 9 &&
      links.every(link => typeof link === 'string') && new Set(links).size === links.length,400)
    const guests = links.map(link => friend.get(id,link,id)?.user)
    check(guests.every(Boolean))
    check(sql('SELECT count(*) AS count FROM races WHERE host=? AND deadline>?').get(id,time).count < 10,429)
    const round = randomUUID()
    sql('INSERT INTO races(round,host,deadline) VALUES(?,?,?)').run(round,id,time+week)
    seat.run(round,id,null,1)
    guests.forEach((guest,i) => seat.run(round,guest,links[i],0))
  }

  function change(id, {action,round,links}) {
    const time = now()
    if (action === 'createRace') return create(id,links,time)
    check(typeof round === 'string',400)
    const race = sql(`SELECT host,joined FROM races JOIN race_members USING(round)
      WHERE round=? AND user=? AND started IS NULL AND deadline>?`).get(round,id,time)
    check(race)
    if (action === 'joinRace') {
      check(!race.joined)
      sql('UPDATE race_members SET joined=1 WHERE round=? AND user=?').run(round,id)
    } else if (action === 'leaveRace') {
      if (race.host === id) sql('DELETE FROM races WHERE round=?').run(round)
      else sql('DELETE FROM race_members WHERE round=? AND user=?').run(round,id)
    } else {
      check(action === 'startRace' && race.host === id)
      check(sql('SELECT 1 FROM race_members WHERE round=? AND joined=1 AND user<>?').get(round,id))
      sql('DELETE FROM race_members WHERE round=? AND joined=0').run(round)
      sql('UPDATE races SET started=?,deadline=? WHERE round=?').run(time,time+week,round)
    }
  }

  return {
    act(id, command) {
      db.exec('BEGIN IMMEDIATE')
      try {
        change(id,command)
        db.exec('COMMIT')
      } catch (error) { db.exec('ROLLBACK'); throw error }
    },
    record(id, workout) {
      const start = swiftEpoch + workout.startedAt * 1000
      const time = now()
      if (start <= time) award.run(workout.count,id,start,time)
    },
    view(id) {
      const time = now()
      purge.run(time,time-week)
      return list.all(id).map(({round,host,started,deadline,joined}) => {
        const rows = roster.all(id,id,id,round)
        const members = rows.filter(m => host === id || m.user === host || m.user === id || (joined && m.joined))
          .map(m => ({name:m.name,mine:m.user === id,host:m.user === host,joined:!!m.joined,score:m.score}))
        return {round,deadline:deadline/1000, members, total:rows.length,
          state:started == null ? (host === id ? 'sent' : joined ? 'waiting' : 'received') :
            deadline <= time ? 'finished' : 'active'}
      })
    }
  }
}
