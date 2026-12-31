import { createServer } from 'node:http'
import { DatabaseSync } from 'node:sqlite'
import { randomUUID, randomBytes, randomInt, createHash } from 'node:crypto'
import { identify, productionConfig, associationConfig } from './providers.js'
import { phoneAuth, smsConfig } from './sms.js'
import { friends } from './friends.js'
import { workoutFeed } from './workoutFeed.js'

const hash = token => createHash('sha256').update(token).digest('hex')
const lifetime = 30 * 86400000
const legacyGoal = value => Number.isInteger(value) && value >= 5 && value <= 500 && value % 5 === 0
function check(ok, status = 400) { if (!ok) throw Object.assign(new Error(), {status}) }
const animals = new Set(['momo','penguin','shark','bee','caterpillar','frog','rooster','goat'])
const jpegPrefix = 'data:image/jpeg;base64,'
function checkAvatar(value) {
  if (animals.has(value)) return
  check(typeof value === 'string' && value.startsWith(jpegPrefix))
  const encoded = value.slice(jpegPrefix.length)
  const data = Buffer.from(encoded,'base64')
  check(data.length >= 4 && data.length <= 48*1024 && data.toString('base64') === encoded)
  check(data.readUInt16BE(0) === 0xffd8 && data.readUInt16BE(data.length-2) === 0xffd9)
  // Accept only the small, square JPEGs produced by the photo picker.
  let frame = false
  for (let i = 2; i + 4 <= data.length;) {
    const marker = data.readUInt16BE(i), size = data.readUInt16BE(i+2)
    check(size >= 2 && i+2+size < data.length-2)
    if (marker === 0xffda) {
      check(frame && size >= 8)
      return
    }
    if (marker === 0xffc0 || marker === 0xffc2) {
      check(!frame && size >= 11 && data.readUInt16BE(i+5) === 256 && data.readUInt16BE(i+7) === 256)
      frame = true
    } else {
      check((marker >= 0xffe0 && marker <= 0xffef) || [0xffdb,0xffc4,0xffdd,0xfffe].includes(marker))
    }
    i += 2 + size
  }
  check(false)
}

function workout(w) {
  check(w && typeof w.id === 'string' && /^[a-f\d]{8}(-[a-f\d]{4}){3}-[a-f\d]{12}$/i.test(w.id))
  const {startedAt, duration, count, detected, confidence} = w
  check(Number.isFinite(startedAt) && Math.abs(startedAt) < 1e11 && Number.isFinite(duration) && duration > 0 && duration <= 86400)
  check(Number.isInteger(count) && count > 0 && count <= 99999 && Number.isInteger(detected) && detected >= 0 && detected <= 99999)
  check(confidence == null || (Number.isFinite(confidence) && confidence >= 0 && confidence <= 1))
  return {id:w.id.toUpperCase(), startedAt, duration, count, detected, confidence}
}

function sameWorkout(a,b) {
  return a.startedAt === b.startedAt && a.duration === b.duration && a.count === b.count &&
    a.detected === b.detected && (a.confidence ?? null) === (b.confidence ?? null)
}

export function service(file, verify = identify, association, sms = null, challengeClock = Date.now) {
  const db = new DatabaseSync(file)
  const phones = sms && phoneAuth(db,sms)
  db.exec(`PRAGMA foreign_keys=ON;
    CREATE TABLE IF NOT EXISTS users(id TEXT PRIMARY KEY, provider TEXT, subject TEXT, prefs TEXT, UNIQUE(provider,subject));
    CREATE TABLE IF NOT EXISTS sessions(token TEXT PRIMARY KEY, user TEXT REFERENCES users ON DELETE CASCADE, expires INTEGER);
    CREATE TABLE IF NOT EXISTS workouts(user TEXT REFERENCES users ON DELETE CASCADE, id TEXT, data TEXT, PRIMARY KEY(user,id));
    CREATE TABLE IF NOT EXISTS profiles(
      user TEXT PRIMARY KEY REFERENCES users ON DELETE CASCADE, number TEXT UNIQUE NOT NULL,
      nickname TEXT NOT NULL, avatar TEXT NOT NULL DEFAULT 'momo', revision INTEGER NOT NULL DEFAULT 0);`)
  const sql = query => db.prepare(query)
  const social = friends(db, challengeClock)
  const feed = workoutFeed(db)
  const existing = sql('SELECT data FROM workouts WHERE user=? AND id=?')
  function profile(id) {
    const read = sql('SELECT number,nickname,avatar,revision FROM profiles WHERE user=?')
    let row = read.get(id)
    while (!row) {
      const number = String(randomInt(100000000,1000000000))
      sql('INSERT INTO profiles(user,number,nickname) VALUES(?,?,?) ON CONFLICT(number) DO NOTHING')
        .run(id,number,'')
      row = read.get(id)
    }
    return row
  }
  // Retain user-submitted names, even if they happen to match the old default.
  db.exec(`UPDATE profiles SET nickname='' WHERE revision=0 AND nickname='蹲友'||substr(number,-4)`)
  for (const {id} of sql('SELECT id FROM users WHERE id NOT IN (SELECT user FROM profiles)').all()) profile(id)
  async function auth(body, expected) {
    if (body.provider === 'phone') {
      check(phones,503)
      return phones.confirm(body,expected)
    }
    check(['wechat','apple'].includes(body.provider) && typeof body.code === 'string' && body.code.length > 0 && body.code.length < 4096)
    const subject = await verify(body, expected).catch(() => null)
    check(typeof subject === 'string' && subject.length > 0 && (!expected || subject === expected), 403)
    return subject
  }
  async function route(path, header, body) {
    if (path === '/sms') {
      check(phones,503)
      if (body.purpose === 'login') return phones.request(body.phone)
      check(body.purpose === 'delete')
    }
    if (path === '/login') {
      const subject = await auth(body)
      // Only clients that explain automatic ranking may enroll a newly created account.
      // An absent legacy membership can mean an explicit opt-out. Never backfill on login.
      const newId = randomUUID()
      const created = sql('INSERT INTO users(id,provider,subject) VALUES(?,?,?) ON CONFLICT(provider,subject) DO NOTHING')
        .run(newId,body.provider,subject).changes
      if (created && body.rankingByDefault === true) sql('INSERT INTO ranking_members VALUES(?)').run(newId)
      const {id} = sql('SELECT id FROM users WHERE provider=? AND subject=?').get(body.provider,subject)
      profile(id)
      const token = randomBytes(32).toString('hex')
      sql('DELETE FROM sessions WHERE expires<=?').run(Date.now())
      sql('INSERT INTO sessions VALUES(?,?,?)').run(hash(token),id,Date.now()+lifetime)
      return {id, token, provider:body.provider}
    }
    check(header?.startsWith('Bearer '),401)
    const key = hash(header.slice(7))
    const user = sql('SELECT users.* FROM sessions JOIN users ON users.id=sessions.user WHERE token=? AND expires>?').get(key,Date.now())
    check(user,401)
    const {id} = user
    if (path === '/friends' || path === '/sync') {
      check(sql("SELECT 1 FROM profiles WHERE user=? AND nickname<>''").get(id),403)
    }
    if (path === '/friends') return social.handle(id,body)
    if (path === '/profile') {
      check(typeof body.nickname === 'string' && Number.isSafeInteger(body.revision))
      const nickname = body.nickname.trim().normalize('NFC')
      check(/^[\p{L}\p{N} _·-]{1,16}$/u.test(nickname) && /[\p{L}\p{N}]/u.test(nickname))
      if (body.avatar !== undefined) checkAvatar(body.avatar)
      const saved = sql('UPDATE profiles SET nickname=?,avatar=coalesce(?,avatar),revision=revision+1 WHERE user=? AND revision=?')
        .run(nickname,body.avatar ?? null,id,body.revision)
      check(saved.changes === 1,409)
      return profile(id)
    }
    if (path === '/sms') {
      check(user.provider === 'phone',403)
      return phones.request(body.phone,user.subject)
    }
    if (path === '/logout') sql('DELETE FROM sessions WHERE token=?').run(key)
    else if (path === '/delete') {
      check(body.provider === user.provider,403)
      await auth(body,user.subject)
      social.settle(id)
      sql('DELETE FROM users WHERE id=?').run(id)
    } else if (path === '/session' || path === '/sync') {
      sql('UPDATE sessions SET expires=? WHERE token=?').run(Date.now()+lifetime,key)
      if (path === '/session') return {profile:profile(id)}
      const incremental = body.syncVersion === 2
      check(incremental || (body.syncVersion === undefined && body.cursor === undefined))
      check(Array.isArray(body.workouts) && body.workouts.length <= 500)
      const rows = body.workouts.map(workout)
      const {goal, goalSets, repsPerSet} = body
      const legacy = goalSets === undefined && repsPerSet === undefined
      if (legacy) {
        check(legacyGoal(goal))
      } else {
        check(Number.isInteger(goalSets) && goalSets >= 1 && goalSets <= 20)
        check(Number.isInteger(repsPerSet) && repsPerSet >= 1 && repsPerSet <= 100 && goal === goalSets * repsPerSet)
      }
      const saved = user.prefs && JSON.parse(user.prefs)
      // Older clients send only a total. Keep an existing split when that total has not changed.
      const keep = saved && (body.changed !== true || (legacy && saved.goal === goal))
      const prefs = keep ? {goal:saved.goal,goalSets:saved.goalSets,repsPerSet:saved.repsPerSet} : {goal,goalSets,repsPerSet}
      const after = feed.position(id,body.cursor)
      check(after !== undefined,410)
      db.exec('BEGIN')
      try {
        const add = sql('INSERT INTO workouts VALUES(?,?,?) ON CONFLICT(user,id) DO NOTHING')
        for (const row of rows) {
          if (add.run(id,row.id,JSON.stringify(row)).changes) social.record(id,row)
          else if (incremental) check(sameWorkout(JSON.parse(existing.get(id,row.id).data),row),409)
        }
        sql('UPDATE users SET prefs=? WHERE id=?').run(JSON.stringify(prefs),id)
        db.exec('COMMIT')
      } catch (error) { db.exec('ROLLBACK'); throw error }
      // Legacy clients reject the entire workout backup if the target isn't on their five-rep scale.
      const response = !incremental && legacy && !legacyGoal(prefs.goal) ? {goal} : {...prefs}
      // Pre-redesign builds require this key to decode any records. Never save it.
      if ('companion' in body) response.companion = 'momo'
      response.profile = profile(id)
      if (incremental) {
        const confirmedIDs = [...new Set(rows.map(row=>row.id))]
        return {...response, syncVersion:2, confirmedIDs, ...feed.read(id,after,body.cursor)}
      }
      return {...response, workouts:sql('SELECT data FROM workouts WHERE user=?').all(id).map(r=>JSON.parse(r.data))}
    } else check(false,404)
    return {}
  }
  const server = createServer(async (req,res) => {
    res.setHeader('Content-Type','application/json')
    res.setHeader('Cache-Control','no-store')
    try {
      if (req.method === 'GET' && req.url === '/healthz') {
        sql('SELECT id FROM users LIMIT 1').get()
        return res.end(JSON.stringify({ok:true,accountsEnabled:verify !== null,smsEnabled:verify !== null && !!phones && !sms.pilot}))
      }
      if (req.method === 'GET' && req.url === '/.well-known/apple-app-site-association') {
        check(association,404)
        return res.end(JSON.stringify(association))
      }
      check(verify !== null,503)
      check(req.method === 'POST',405)
      let bytes = 0, chunks = []
      for await (const chunk of req) { bytes += chunk.length; check(bytes <= 256*1024,413); chunks.push(chunk) }
      let body
      try { body = JSON.parse(Buffer.concat(chunks)) } catch { check(false) }
      check(body && typeof body === 'object')
      res.end(JSON.stringify(await route(req.url,req.headers.authorization,body)))
    } catch (error) { res.writeHead(error.status || 500); res.end('{}') }
  })
  server.on('close',()=>db.close())
  return server
}
if (import.meta.main) {
  process.umask(0o077)
  const staging = process.env.ASSOCIATION_ONLY === '1' && !process.argv.includes('--check')
  const association = staging ? associationConfig() : await productionConfig()
  const sms = staging ? null : await smsConfig()
  if (process.argv.includes('--check')) console.log('Configuration OK', JSON.stringify(association))
  else service(process.env.DB_FILE, staging ? null : identify, association, sms).listen(Number(process.env.PORT || 8787),'127.0.0.1')
}
