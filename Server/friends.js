import { randomUUID } from 'node:crypto'
import { challenges } from './challenges.js'
import { races } from './races.js'
import { beijingMidnight, competition } from './competition.js'

function requireThat(ok, status = 400) {
  if (!ok) throw Object.assign(new Error(), {status})
}

// Shared calendar cutoffs prevent a client from requesting arbitrary slices of a friend's history.
function rankingWindow(time) {
  const offset = 8 * 3600000
  const date = new Date(time + offset)
  const day = beijingMidnight(time)
  const week = day - (date.getUTCDay()+6)%7 * 86400000
  const month = day - (date.getUTCDate()-1) * 86400000
  return [day,week,month,Math.min(week,month),time].map(ms => (ms-Date.UTC(2001,0,1))/1000)
}

export function friends(db, now = Date.now) {
  // The old discoverable table only recorded opt-ins. Only explicit opt-outs from older apps now hide a profile.
  db.exec(`CREATE TABLE IF NOT EXISTS search_opt_out(user TEXT PRIMARY KEY REFERENCES users ON DELETE CASCADE);
    CREATE TABLE IF NOT EXISTS friendships(
      link TEXT PRIMARY KEY, sender TEXT NOT NULL REFERENCES users ON DELETE CASCADE,
      recipient TEXT NOT NULL REFERENCES users ON DELETE CASCADE, accepted INTEGER NOT NULL DEFAULT 0,
      CHECK(sender<>recipient));
    CREATE UNIQUE INDEX IF NOT EXISTS friend_pair ON friendships(min(sender,recipient),max(sender,recipient));
    CREATE INDEX IF NOT EXISTS friend_sender ON friendships(sender);
    CREATE INDEX IF NOT EXISTS friend_recipient ON friendships(recipient);
    CREATE TABLE IF NOT EXISTS race_requests(link TEXT PRIMARY KEY REFERENCES friendships ON DELETE CASCADE);
    CREATE TABLE IF NOT EXISTS friend_notes(
      link TEXT NOT NULL REFERENCES friendships ON DELETE CASCADE,
      user TEXT NOT NULL REFERENCES users ON DELETE CASCADE,
      remark TEXT NOT NULL, PRIMARY KEY(link,user));
    CREATE TABLE IF NOT EXISTS ranking_members(user TEXT PRIMARY KEY REFERENCES users ON DELETE CASCADE);
    CREATE INDEX IF NOT EXISTS workout_by_date ON workouts(user,json_extract(data,'$.startedAt'));
    CREATE TABLE IF NOT EXISTS friend_limits(user TEXT PRIMARY KEY REFERENCES users ON DELETE CASCADE,
      start INTEGER NOT NULL, attempts INTEGER NOT NULL);`)
  const sql = text => db.prepare(text)
  const games = challenges(db)
  const groups = races(db)
  const scores = competition(db)
  const list = sql(`SELECT f.link,profiles.user AS other,
    (accepted=0 AND sender=? AND r.link IS NOT NULL) AS pendingRaceRequest,
    number,nickname,avatar,remark,
    CASE WHEN accepted THEN 'friend' WHEN sender=? THEN 'outgoing' ELSE 'incoming' END AS state
    FROM friendships f JOIN profiles ON profiles.user=CASE WHEN sender=? THEN recipient ELSE sender END
    LEFT JOIN friend_notes n ON n.link=f.link AND n.user=?
    LEFT JOIN race_requests r ON r.link=f.link
    WHERE sender=? OR recipient=? ORDER BY f.rowid DESC`)
  const hidden = sql('SELECT 1 FROM search_opt_out WHERE user=?')
  const profile = sql('SELECT number FROM profiles WHERE user=?')
  const ranked = sql('SELECT 1 FROM ranking_members WHERE user=?')
  const board = sql(`WITH circle(user) AS (
      SELECT ? UNION SELECT CASE WHEN sender=? THEN recipient ELSE sender END
      FROM friendships WHERE accepted=1 AND ? IN (sender,recipient)
    )
    SELECT p.number,
      coalesce(sum(json_extract(w.data,'$.count')) FILTER (WHERE json_extract(w.data,'$.startedAt')>=?),0) AS day,
      coalesce(sum(json_extract(w.data,'$.count')) FILTER (WHERE json_extract(w.data,'$.startedAt')>=?),0) AS week,
      coalesce(sum(json_extract(w.data,'$.count')) FILTER (WHERE json_extract(w.data,'$.startedAt')>=?),0) AS month
    FROM circle c JOIN ranking_members r ON r.user=c.user JOIN profiles p ON p.user=c.user
    LEFT JOIN workouts w ON w.user=c.user AND json_extract(w.data,'$.startedAt') BETWEEN ? AND ?
    GROUP BY p.number ORDER BY p.number`)
  function handle(id, command) {
    const {action, number, link, enabled, round, remark} = command
    const time = now()
    scores.settle(id,time)
    let match = null
    if (['invite','join','dismiss'].includes(action)) {
      games.act(id,action,link,round,time)
    } else if (['createRace','joinRace','leaveRace','startRace'].includes(action)) {
      groups.act(id,command,time)
    } else if (action === 'remark') {
      requireThat(typeof link === 'string' && typeof remark === 'string')
      const value = remark.trim().normalize('NFC')
      requireThat([...value].length <= 24 && !/[\p{Cc}\p{Zl}\p{Zp}]/u.test(value))
      requireThat(sql('SELECT 1 FROM friendships WHERE link=? AND accepted=1 AND ? IN (sender,recipient)').get(link,id),409)
      if (value) sql(`INSERT INTO friend_notes VALUES(?,?,?)
        ON CONFLICT(link,user) DO UPDATE SET remark=excluded.remark`).run(link,id,value)
      else sql('DELETE FROM friend_notes WHERE link=? AND user=?').run(link,id)
    } else if (action === 'ranking') {
      requireThat(typeof enabled === 'boolean')
      if (enabled) sql('INSERT OR IGNORE INTO ranking_members VALUES(?)').run(id)
      else sql('DELETE FROM ranking_members WHERE user=?').run(id)
    } else if (action === 'visibility') {
      requireThat(typeof enabled === 'boolean')
      if (enabled) sql('DELETE FROM search_opt_out WHERE user=?').run(id)
      else sql('INSERT OR IGNORE INTO search_opt_out VALUES(?)').run(id)
    } else if (action === 'search' || action === 'request' || action === 'requestRacer') {
      const inRace = action === 'requestRacer'
      requireThat(inRace || (typeof number === 'string' && /^[1-9]\d{8}$/.test(number)))
      const now = Date.now()
      sql('DELETE FROM friend_limits WHERE user=? AND start<=?').run(id,now-60000)
      const quota = sql(`INSERT INTO friend_limits VALUES(?,?,1) ON CONFLICT(user)
        DO UPDATE SET attempts=attempts+1 WHERE attempts<20`).run(id,now)
      requireThat(quota.changes === 1,429)
      const target = inRace ? {user:groups.contact(id,round,command.ticket,time)} :
        sql(`SELECT user,number,nickname,avatar FROM profiles
          WHERE number=? AND user<>? AND nickname<>''
          AND NOT EXISTS (SELECT 1 FROM search_opt_out WHERE user=profiles.user)`).get(number,id)
      if (action === 'search') {
        if (target) match = {number,nickname:target.nickname,avatar:target.avatar}
      } else {
        requireThat(target,409)
        const request = randomUUID()
        db.exec('BEGIN IMMEDIATE')
        try {
          const result = sql('INSERT INTO friendships(link,sender,recipient) VALUES(?,?,?) ON CONFLICT DO NOTHING')
            .run(request,id,target.user)
          requireThat(result.changes === 1,409)
          if (inRace) sql('INSERT INTO race_requests VALUES(?)').run(request)
          db.exec('COMMIT')
        } catch (error) { db.exec('ROLLBACK'); throw error }
      }
    } else if (action !== 'list') {
      requireThat(typeof link === 'string' && link.length === 36)
      const operations = {
        accept: 'UPDATE friendships SET accepted=1 WHERE link=? AND recipient=? AND accepted=0',
        reject: 'DELETE FROM friendships WHERE link=? AND recipient=? AND accepted=0',
        cancel: 'DELETE FROM friendships WHERE link=? AND sender=? AND accepted=0',
        remove: 'DELETE FROM friendships WHERE link=? AND ? IN (sender,recipient) AND accepted=1'
      }
      requireThat(typeof action === 'string' && Object.hasOwn(operations,action))
      requireThat(sql(operations[action]).run(link,id).changes === 1,409)
    }
    const people = list.all(id,id,id,id,id,id).map(({other,pendingRaceRequest,...person})=>{
      // A race invitation does not grant access to the recipient's profile.
      if (pendingRaceRequest) {
        person.number = ''
        person.avatar = null
      }
      if (!person.nickname) person.nickname = '蹲友' + person.number.slice(-4)
      if (person.state === 'friend') {
        person.challenge = games.view(id,person.link,other,time,scores)
        person.history = scores.history(id,other)
      }
      return person
    })
    const ranking = !!ranked.get(id)
    return {myNumber:profile.get(id).number,discoverable:!hidden.get(id),people,match,races:groups.view(id,time,scores),ranking,
      board:ranking ? board.all(id,id,id,...rankingWindow(time)) : []}
  }
  return {handle,record:(id,workout)=>scores.record(id,workout,now()),settle:id=>scores.settle(id,now())}
}
