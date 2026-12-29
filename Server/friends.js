import { randomUUID } from 'node:crypto'
import { challenges } from './challenges.js'

function requireThat(ok, status = 400) {
  if (!ok) throw Object.assign(new Error(), {status})
}

export function friends(db, now) {
  db.exec(`CREATE TABLE IF NOT EXISTS discoverable(user TEXT PRIMARY KEY REFERENCES users ON DELETE CASCADE);
    CREATE TABLE IF NOT EXISTS friendships(
      link TEXT PRIMARY KEY, sender TEXT NOT NULL REFERENCES users ON DELETE CASCADE,
      recipient TEXT NOT NULL REFERENCES users ON DELETE CASCADE, accepted INTEGER NOT NULL DEFAULT 0,
      CHECK(sender<>recipient));
    CREATE UNIQUE INDEX IF NOT EXISTS friend_pair ON friendships(min(sender,recipient),max(sender,recipient));
    CREATE INDEX IF NOT EXISTS friend_sender ON friendships(sender);
    CREATE INDEX IF NOT EXISTS friend_recipient ON friendships(recipient);
    CREATE TABLE IF NOT EXISTS friend_limits(user TEXT PRIMARY KEY REFERENCES users ON DELETE CASCADE,
      start INTEGER NOT NULL, attempts INTEGER NOT NULL);`)
  const sql = text => db.prepare(text)
  const games = challenges(db, now)
  const list = sql(`SELECT link,number,coalesce(nullif(nickname,''),'蹲友'||substr(number,-4)) AS nickname,avatar,
    CASE WHEN accepted THEN 'friend' WHEN sender=? THEN 'outgoing' ELSE 'incoming' END AS state
    FROM friendships JOIN profiles ON profiles.user=CASE WHEN sender=? THEN recipient ELSE sender END
    WHERE sender=? OR recipient=? ORDER BY friendships.rowid DESC`)
  const visible = sql('SELECT 1 FROM discoverable WHERE user=?')
  function handle(id, {action, number, link, enabled, round}) {
    let match = null
    if (['invite','join','dismiss'].includes(action)) {
      games.act(id,action,link,round)
    } else if (action === 'visibility') {
      requireThat(typeof enabled === 'boolean')
      if (enabled) sql('INSERT OR IGNORE INTO discoverable VALUES(?)').run(id)
      else sql('DELETE FROM discoverable WHERE user=?').run(id)
    } else if (action === 'search' || action === 'request') {
      requireThat(typeof number === 'string' && /^[1-9]\d{8}$/.test(number))
      const now = Date.now()
      sql('DELETE FROM friend_limits WHERE user=? AND start<=?').run(id,now-60000)
      const quota = sql(`INSERT INTO friend_limits VALUES(?,?,1) ON CONFLICT(user)
        DO UPDATE SET attempts=attempts+1 WHERE attempts<20`).run(id,now)
      requireThat(quota.changes === 1,429)
      const target = sql(`SELECT profiles.user,number,nickname,avatar FROM profiles
        JOIN discoverable USING(user) WHERE number=? AND user<>? AND nickname<>''`).get(number,id)
      if (action === 'search') {
        if (target) match = {number,nickname:target.nickname,avatar:target.avatar}
      } else {
        requireThat(target,409)
        const result = sql('INSERT INTO friendships(link,sender,recipient) VALUES(?,?,?) ON CONFLICT DO NOTHING')
          .run(randomUUID(),id,target.user)
        requireThat(result.changes === 1,409)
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
    const people = list.all(id,id,id,id)
    for (const person of people) {
      if (person.state === 'friend') person.challenge = games.view(id,person.link)
    }
    return {discoverable:!!visible.get(id),people,match}
  }
  return {handle,record:games.record}
}
