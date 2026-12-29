import { test } from 'node:test'
import assert from 'node:assert/strict'
import { generateKeyPairSync } from 'node:crypto'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { DatabaseSync } from 'node:sqlite'
import { productionConfig } from './providers.js'
import { service } from './server.js'

test('deployment configuration and persistent recovery', async t => {
  const dir = mkdtempSync(join(tmpdir(),'dundun-'))
  t.after(()=>rmSync(dir,{recursive:true,force:true}))
  const key = join(dir,'test.p8')
  const db = join(dir,'test.sqlite')
  Object.assign(process.env, {APPLE_KEY_ID:'ABCDEF1234',APPLE_TEAM_ID:'ABCDEFGHIJ',APPLE_CLIENT_ID:'app.dundun.test',
    WX_APP_ID:'wx0123456789abcdef',WX_APP_SECRET:'a'.repeat(32),WX_LINK_PATH:'/wechat/',DB_FILE:db,APPLE_KEY_FILE:key})
  await assert.rejects(productionConfig(), /signing key/)
  const {privateKey} = generateKeyPairSync('ec',{namedCurve:'P-256'})
  writeFileSync(key,privateKey.export({type:'pkcs8',format:'pem'}),{mode:0o600})
  const association = await productionConfig()
  process.env.WX_APP_SECRET = ''
  await assert.rejects(productionConfig(), /WX_APP_ID/)
  process.env.WX_APP_ID = ''
  assert.deepEqual(await productionConfig(), association)
  async function start() {
    const server = service(db,async ()=> 'test',association)
    await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
    return {get:(path,options)=>fetch(`http://127.0.0.1:${server.address().port}/${path}`,options),
      stop:()=>new Promise(resolve=>server.close(resolve))}
  }
  const first = await start()
  let token
  try {
    const result = await first.get('.well-known/apple-app-site-association')
    assert.equal(result.status,200)
    assert.deepEqual((await result.json()).applinks.details,[{appIDs:['ABCDEFGHIJ.app.dundun.test'],components:[{'/':'/wechat/*'}]}])
    const session = await first.get('login',{method:'POST',body:JSON.stringify({provider:'wechat',code:'one'})})
    token = (await session.json()).token
    const member = await first.get('profile',{method:'POST',headers:{authorization:`Bearer ${token}`},body:JSON.stringify({nickname:'蹲蹲',avatar:'shark',revision:0})})
    assert.equal(member.status,200)
    const backup = await first.get('sync',{method:'POST',headers:{authorization:`Bearer ${token}`},body:JSON.stringify({goal:75,companion:'duck',workouts:[]})})
    assert.equal(backup.status,200)
  } finally { await first.stop() }
  const old = new DatabaseSync(db)
  const addUser = old.prepare("INSERT INTO users(id,provider,subject) VALUES(?,'apple',?)")
  const addProfile = old.prepare('INSERT INTO profiles(user,number,nickname,revision) VALUES(?,?,?,?)')
  for (const version of [0,1]) {
    const id = `old-${version}`
    addUser.run(id,id)
    addProfile.run(id,`2345${version}6789`,'蹲友6789',version)
  }
  // An existing friend used the old default name and had opted into search.
  old.exec(`CREATE TABLE discoverable(user TEXT PRIMARY KEY REFERENCES users ON DELETE CASCADE);
    INSERT INTO discoverable(user) VALUES('old-0');
    INSERT INTO friendships(link,sender,recipient,accepted)
    SELECT 'legacy-link',id,'old-0',1 FROM users WHERE provider='wechat'`)
  old.close()
  const second = await start()
  try {
    assert.equal((await (await second.get('healthz')).json()).ok,true)
    const restore = await second.get('sync',{method:'POST',headers:{authorization:`Bearer ${token}`},body:JSON.stringify({goal:60,companion:'momo',workouts:[]})})
    const {goal,profile} = await restore.json()
    assert.equal(goal,75)
    assert.equal(profile.avatar,'shark')
    const search = await second.get('friends',{method:'POST',headers:{authorization:`Bearer ${token}`},
      body:JSON.stringify({action:'search',number:'234506789'})})
    assert.equal(search.status,200)
    const {people,match} = await search.json()
    assert.equal(match,null)
    assert.equal(people[0].nickname,'蹲友6789')
    assert.equal(people[0].state,'friend')
    // A completed legacy profile is searchable even without an old opt-in row.
    const complete = await second.get('friends',{method:'POST',headers:{authorization:`Bearer ${token}`},
      body:JSON.stringify({action:'search',number:'234516789'})})
    assert.deepEqual((await complete.json()).match,{number:'234516789',nickname:'蹲友6789',avatar:'momo'})
  } finally { await second.stop() }
  const migrated = new DatabaseSync(db)
  const names = migrated.prepare("SELECT nickname FROM profiles WHERE user LIKE 'old-%' ORDER BY revision").all()
  migrated.close()
  assert.deepEqual(names.map(row=>row.nickname),['','蹲友6789'])
})

test('legacy ranking membership survives upgrades, logins and restarts without backfilling opt-outs', async t => {
  const dir = mkdtempSync(join(tmpdir(),'dundun-ranking-'))
  t.after(()=>rmSync(dir,{recursive:true,force:true}))
  const file = join(dir,'legacy.sqlite')
  const old = new DatabaseSync(file)
  old.exec(`CREATE TABLE users(id TEXT PRIMARY KEY, provider TEXT, subject TEXT, prefs TEXT, UNIQUE(provider,subject));
    CREATE TABLE ranking_members(user TEXT PRIMARY KEY REFERENCES users ON DELETE CASCADE);
    INSERT INTO users VALUES('a','apple','a',NULL),('b','apple','b',NULL);
    INSERT INTO ranking_members VALUES('a')`)
  old.close()
  async function run(check) {
    const server = service(file,async ({code})=>code)
    await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
    async function post(path,body,token) {
      const res = await fetch(`http://127.0.0.1:${server.address().port}/${path}`,{
        method:'POST',headers:{authorization:`Bearer ${token}`},body:JSON.stringify(body)})
      assert.equal(res.status,200,path)
      return res.json()
    }
    try { await check(post) } finally { await new Promise(resolve=>server.close(resolve)) }
  }
  const login = (post,code,rankingByDefault) => post('login',{provider:'apple',code,rankingByDefault})
  await run(async post=>{
    for (const code of ['a','b','c','d']) {
      const {token} = await login(post,code,code==='c' ? undefined : true)
      await post('profile',{nickname:code,revision:0},token)
      const {ranking} = await post('friends',{action:'list'},token)
      assert.equal(ranking,code==='a' || code==='d')
      if (code==='a' || code==='d') await post('friends',{action:'ranking',enabled:false},token)
      if (code==='b') await post('friends',{action:'ranking',enabled:true},token)
    }
  })
  await run(async post=>{
    for (const code of ['a','b','c','d']) {
      const {token} = await login(post,code,true)
      const {ranking,board} = await post('friends',{action:'list'},token)
      assert.equal(ranking,code==='b')
      assert.equal(board.length,code==='b' ? 1 : 0)
    }
  })
})
