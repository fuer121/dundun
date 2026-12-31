import { test } from 'node:test'
import assert from 'node:assert/strict'
import { copyFileSync, mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { DatabaseSync } from 'node:sqlite'
import { service } from './server.js'

const workout = (startedAt=800000000) => ({
  id:crypto.randomUUID().toUpperCase(), startedAt, duration:45, count:20, detected:19, confidence:0.92
})
const full = {goal:60,goalSets:3,repsPerSet:20,changed:false,workouts:[]}
const delta = {...full,syncVersion:2}
const proof = code => ({provider:'apple',code})

async function start(t,file=':memory:') {
  const server = service(file,async ({code})=>code)
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
  const stop = async () => {
    if (server.listening) await new Promise(resolve=>server.close(resolve))
  }
  t.after(stop)
  async function request(session,path,body,status=200) {
    const res = await fetch(`http://127.0.0.1:${server.address().port}/${path}`,{
      method:'POST',headers:{authorization:`Bearer ${session?.token}`},body:JSON.stringify(body)})
    assert.equal(res.status,status,path)
    return res
  }
  const post = async (...args) => (await request(...args)).json()
  const login = code => post(null,'login',proof(code))
  async function signup(code) {
    const session = await login(code)
    await post(session,'profile',{nickname:code,revision:0})
    return session
  }
  const sync = (session,body,status) => post(session,'sync',body,status)
  return {server,stop,request,post,login,signup,sync}
}

test('only the signed-in account can use a position; bad batches do not change goals or history',async t=>{
  const {post,signup,login,sync} = await start(t)
  const a = await login('a')
  await sync(null,delta,401)
  await sync(a,delta,403)
  const profile = await post(a,'profile',{nickname:'a',avatar:'shark',revision:0})
  const row = workout()
  const saved = await sync(a,{...delta,goal:36,goalSets:4,repsPerSet:9,changed:true,workouts:[row]})
  const cursor = saved.nextCursor
  assert.ok(cursor)
  const b = await signup('b')
  const own = {...row,count:9}
  const isolated = await sync(b,{...delta,id:a.id,workouts:[own]})
  assert.deepEqual(isolated.changes,[own])
  assert.equal(isolated.profile.nickname,'b')
  assert.equal(isolated.goal,60)
  const edit = {...delta,changed:true,workouts:[workout()]}
  for (const invalid of [isolated.nextCursor,'unknown','',-1,{},false]) {
    assert.deepEqual(await sync(a,{...edit,cursor:invalid},410),{})
  }
  await sync(a,{...edit,syncVersion:3},400)
  await sync(a,{...full,cursor},400)
  await sync(a,{...edit,workouts:[...edit.workouts,{...row,count:-1}]},400)
  await sync(a,{...edit,cursor,workouts:[...edit.workouts,own]},409)
  await sync(a,{...edit,cursor,workouts:[workout(),{...row,confidence:null}]},409)
  const reload = await sync(await login('a'),{...delta,cursor})
  assert.deepEqual(reload,{syncVersion:2,profile,goal:36,goalSets:4,repsPerSet:9,
    changes:[],confirmedIDs:[],nextCursor:cursor,hasMore:false})
  const legacy = await sync(a,{goal:60,companion:'duck',workouts:[own]})
  assert.deepEqual(legacy,{profile,goal:60,companion:'momo',workouts:[row]})
  assert.deepEqual(await sync(a,{syncVersion:2,cursor,goal:60,workouts:[]}),reload)
  await post(a,'delete',proof('a'))
  await sync(a,delta,401)
  const fresh = await signup('a')
  await sync(fresh,{...delta,cursor},410)
  const empty = await sync(fresh,delta)
  assert.deepEqual(empty.changes,[])
  assert.equal(empty.nextCursor,null)
  assert.deepEqual((await sync(b,delta)).changes,[own])
})

test('restore pages track the last downloaded row, not the last upload or its start time',async t=>{
  const {signup,login,sync} = await start(t)
  const a = await signup('a'), b = await login('a')
  const rows = Array.from({length:500},()=>workout())
  const late = workout(700000000), latest = workout(800000001)
  await sync(a,{...delta,workouts:[...rows,late]},400)
  const batch = await sync(a,{...delta,workouts:rows})
  assert.deepEqual(batch.changes,rows)
  assert.deepEqual(batch.confirmedIDs,rows.map(row=>row.id))
  assert.equal(batch.hasMore,false)
  const first = await sync(b,{...delta,cursor:null,workouts:[late]})
  assert.deepEqual(first.changes,rows)
  assert.deepEqual(first.confirmedIDs,[late.id])
  assert.equal(first.nextCursor,batch.nextCursor)
  assert.equal(first.hasMore,true)
  // The other phone still uses the full protocol while this restore is in flight.
  assert.equal((await sync(a,{...full,workouts:[latest]})).workouts.length,502)
  const second = await sync(b,{...delta,cursor:first.nextCursor})
  assert.deepEqual(second.changes,[late,latest])
  assert.deepEqual(second.confirmedIDs,[])
  assert.equal(second.hasMore,false)
  assert.deepEqual(await sync(a,{...delta,cursor:batch.nextCursor}),second)
  assert.deepEqual((await sync(b,{...delta,cursor:second.nextCursor})).changes,[])
})

test('connection lost after commit: retry the old position, then retry just the receipt',async t=>{
  const {server,signup,sync} = await start(t)
  const a = await signup('a')
  const {nextCursor:cursor} = await sync(a,{...delta,workouts:[workout()]})
  const row = workout(1000)
  const body = {...delta,cursor,workouts:[row]}
  // Drop the socket exactly when the service would send the committed response.
  server.once('request',(_,res)=>{ res.end = () => res.destroy() })
  await assert.rejects(sync(a,body),/fetch failed/)
  assert.deepEqual((await sync(a,{...delta,cursor})).changes,[row])
  const retry = await sync(a,body)
  assert.deepEqual(retry.changes,[row])
  assert.deepEqual(retry.confirmedIDs,[row.id])
  const duplicate = await sync(a,{...delta,cursor:retry.nextCursor,workouts:[row,{...row,id:row.id.toLowerCase()}]})
  assert.deepEqual(duplicate.confirmedIDs,[row.id])
  assert.deepEqual(duplicate.changes,[])
  assert.equal(duplicate.nextCursor,retry.nextCursor)
  assert.equal((await sync(a,full)).workouts.length,2)
})

test('old database, rollback writes, restart and invalidation after restoring an older snapshot',async t=>{
  const dir = mkdtempSync(join(tmpdir(),'dundun-sync-'))
  t.after(()=>rmSync(dir,{recursive:true,force:true}))
  const file = join(dir,'history.sqlite'), backup = join(dir,'backup.sqlite')
  const old = new DatabaseSync(file)
  old.exec(`CREATE TABLE users(id TEXT PRIMARY KEY, provider TEXT, subject TEXT, prefs TEXT, UNIQUE(provider,subject));
    CREATE TABLE workouts(user TEXT REFERENCES users ON DELETE CASCADE, id TEXT, data TEXT, PRIMARY KEY(user,id));
    INSERT INTO users VALUES('a','apple','a','{"goal":75}')`)
  const insert = (db,row) => db.prepare('INSERT INTO workouts VALUES(?,?,?) ON CONFLICT(user,id) DO NOTHING')
    .run('a',row.id,JSON.stringify(row))
  const rows = [workout(),workout(1234)]
  for (const row of rows) insert(old,row)
  old.close()
  const upgraded = await start(t,file)
  const a = await upgraded.signup('a')
  const page = await upgraded.sync(a,delta)
  assert.deepEqual(page.changes,rows)
  assert.equal(page.goal,75)
  await upgraded.stop()
  copyFileSync(file,backup)

  const rollback = new DatabaseSync(file)
  const late = workout(100)
  insert(rollback,rows[0])
  insert(rollback,late)
  rollback.exec('VACUUM')
  rollback.close()
  const restarted = await start(t,file)
  const next = await restarted.sync(a,{...delta,cursor:page.nextCursor})
  assert.deepEqual(next.changes,[late])
  await restarted.stop()

  copyFileSync(backup,file)
  const restored = await start(t,file)
  const other = workout(200)
  await restored.sync(a,{...full,workouts:[other]})
  await restored.sync(a,{...delta,cursor:next.nextCursor,workouts:[late]},410)
  assert.deepEqual((await restored.sync(a,delta)).changes,[...rows,other])
})

for (const count of [100,1000,10000]) {
  test(`daily sync and complete restore with ${count} existing workouts`,async t=>{
    const {request,signup,login,sync} = await start(t)
    const old = await signup('a'), current = await signup('b')
    const history = Array.from({length:count},(_,i)=>workout(800000000+i))
    let cursor = null
    for (let i=0;i<count;i+=500) {
      const workouts = history.slice(i,i+500)
      await sync(old,{...full,workouts})
      const page = await sync(current,{...delta,cursor,workouts})
      assert.equal(page.hasMore,false)
      cursor = page.nextCursor
    }
    const added = workout(700000000)
    for (const [scenario,workouts,changes] of [['idle',[],[]],['add',[added],[added]],['retry',[added],[]]]) {
      const legacy = await (await request(old,'sync',{...full,workouts})).bytes()
      const incremental = await (await request(current,'sync',{...delta,cursor,workouts})).bytes()
      const snapshot = JSON.parse(Buffer.from(legacy))
      const page = JSON.parse(Buffer.from(incremental))
      const total = scenario === 'idle' ? count : count+1
      assert.equal(snapshot.workouts.length,total)
      assert.equal('workouts' in page,false)
      assert.deepEqual(page.changes,changes)
      assert.deepEqual(page.confirmedIDs,workouts.map(row=>row.id))
      assert.equal(page.hasMore,false)
      assert.ok(incremental.length < 1024)
      cursor = page.nextCursor
      const stored = (await sync(current,full)).workouts
      assert.equal(stored.length,total)
      assert.equal(new Set(stored.map(row=>row.id)).size,total)
      t.diagnostic(`${scenario}: legacy ${legacy.length} B / ${snapshot.workouts.length} rows; `+
        `v2 ${incremental.length} B / ${page.changes.length} rows / ${page.confirmedIDs.length} IDs; stored ${stored.length}`)
    }

    const replacement = await login('b')
    const restored = []
    let position = null
    for (let i=0;i<=count;i+=500) {
      const page = await sync(replacement,{...delta,cursor:position})
      assert.deepEqual(page.confirmedIDs,[])
      assert.equal(page.hasMore,i+500<=count)
      assert.ok(page.changes.length<=500)
      restored.push(...page.changes)
      position = page.nextCursor
    }
    assert.deepEqual(restored,[...history,added])
    assert.equal(position,cursor)
  })
}
