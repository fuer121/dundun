import { randomUUID } from 'node:crypto'
import { raceDeadline } from './competition.js'

const maxPlayers = 4
const week = 7 * 86400000
function check(ok, status = 409) {
  if (!ok) throw Object.assign(new Error(), {status})
}

// One seat per account. A guest's seat is tied to their friendship with the host,
// so removing a friendship (even from an older client) also revokes access.
export function races(db) {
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
  // A round-local token lets joined guests contact each other without sharing account IDs or numbers.
  if (!sql('PRAGMA table_info(race_members)').all().some(c=>c.name==='ticket')) {
    db.exec(`ALTER TABLE race_members ADD COLUMN ticket TEXT;
      UPDATE race_members SET ticket=lower(hex(randomblob(16)));`)
  }
  const friend = sql(`SELECT CASE WHEN sender=? THEN recipient ELSE sender END AS user
    FROM friendships WHERE link=? AND accepted=1 AND ? IN (sender,recipient)`)
  const seat = sql('INSERT INTO race_members(round,user,link,joined,ticket) VALUES(?,?,?,?,lower(hex(randomblob(16))))')
  const list = sql(`SELECT r.round,r.host,r.started,r.deadline,m.joined FROM race_members m
    JOIN races r USING(round) WHERE m.user=? ORDER BY r.rowid DESC`)
  // Only the viewer's own remarks are used. Non-friends never receive account IDs or numbers.
  const roster = sql(`SELECT m.user,m.joined,m.score,m.ticket,f.sender,f.accepted,f.link,
    coalesce(n.remark,nullif(p.nickname,''),'蹲友') AS name
    FROM race_members m JOIN profiles p ON p.user=m.user
    LEFT JOIN friendships f ON min(f.sender,f.recipient)=min(?,m.user)
      AND max(f.sender,f.recipient)=max(?,m.user)
    LEFT JOIN friend_notes n ON n.link=f.link AND n.user=?
    WHERE m.round=? ORDER BY m.link IS NOT NULL,m.rowid`)

  function create(id, links, time) {
    check(Array.isArray(links) && links.length >= 2 && links.length < maxPlayers &&
      links.every(link => typeof link === 'string') && new Set(links).size === links.length,400)
    const guests = links.map(link => friend.get(id,link,id)?.user)
    check(guests.every(Boolean))
    check(sql('SELECT count(*) AS count FROM races WHERE host=? AND deadline>?').get(id,time).count < 10,429)
    const round = randomUUID()
    sql('INSERT INTO races(round,host,deadline) VALUES(?,?,?)').run(round,id,time+week)
    seat.run(round,id,null,1)
    guests.forEach((guest,i) => seat.run(round,guest,links[i],0))
  }

  function change(id, {action,round,links}, time) {
    if (action === 'createRace') return create(id,links,time)
    check(typeof round === 'string',400)
    const race = sql(`SELECT host,joined FROM races JOIN race_members USING(round)
      WHERE round=? AND user=? AND started IS NULL AND deadline>?`).get(round,id,time)
    check(race)
    if (action !== 'leaveRace') {
      check(sql('SELECT count(*) AS n FROM race_members WHERE round=? AND joined=1').get(round).n <=
        (action === 'joinRace' ? maxPlayers - 1 : maxPlayers))
    }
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
      sql('UPDATE races SET started=?,deadline=? WHERE round=?').run(time,raceDeadline(time),round)
    }
  }

  return {
    act(id, command, time) {
      db.exec('BEGIN IMMEDIATE')
      try {
        change(id,command,time)
        db.exec('COMMIT')
      } catch (error) { db.exec('ROLLBACK'); throw error }
    },
    contact(id, round, ticket, time) {
      check(typeof round === 'string' && typeof ticket === 'string',400)
      const member = sql(`SELECT other.user FROM races r JOIN race_members me USING(round)
        JOIN race_members other USING(round) WHERE r.round=? AND me.user=? AND other.ticket=?
        AND me.user<>other.user AND me.joined=1 AND other.joined=1
        AND (r.deadline>? OR (r.started IS NOT NULL AND r.deadline>?))`).get(round,id,ticket,time,time-week)
      check(member)
      return member.user
    },
    view(id, time, scores) {
      return list.all(id).map(({round,host,started,deadline,joined}) => {
        const rows = roster.all(id,id,id,round)
        const members = rows.filter(m => host === id || m.user === host || m.user === id || (joined && m.joined))
          .map(m => {
            const member = {name:m.name,mine:m.user === id,host:m.user === host,joined:!!m.joined,score:m.score}
            // Reuse the viewer's friend list instead of duplicating photos in each race.
            if (m.accepted) member.friendLink = m.link
            if (started != null) member.days = scores.daily(round,m.user,m.score)
            if (joined && m.joined && !member.mine && !m.accepted) {
              member.contact = {ticket:m.ticket,state:!m.link ? 'available' : m.sender===id ? 'outgoing' : 'incoming'}
              if (member.contact.state === 'incoming') member.contact.link = m.link
            }
            return member
          })
        return {round,deadline:deadline/1000, members, total:rows.length,
          state:started == null ? (host === id ? 'sent' : joined ? 'waiting' : 'received') :
            deadline <= time ? 'finished' : 'active'}
      })
    }
  }
}
