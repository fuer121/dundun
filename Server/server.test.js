import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { service } from './server.js'

test('identity, backup isolation, revocation and deletion', async t => {
  const server = service(':memory:', async ({code}) => ['a','b'].includes(code) ? code : null)
  await new Promise(resolve => server.listen(0,'127.0.0.1',resolve))
  t.after(()=>server.close())
  async function post(path,body,session,status=200) {
    const res = await fetch(`http://127.0.0.1:${server.address().port}/${path}`,{
      method:'POST', headers:{authorization:`Bearer ${session?.token}`},body:JSON.stringify(body)
    })
    assert.equal(res.status,status)
    return res.json()
  }
  const a = {provider:'wechat',code:'a'}, b = {...a,code:'b'}
  await post('login',{...a,code:'invalid'},null,403)
  const first = await post('login',a), second = await post('login',a), other = await post('login',b)
  assert.equal(first.id,second.id)
  assert.notEqual(first.id,other.id)
  const {profile} = await post('session',{},first)
  assert.match(profile.number,/^[1-9]\d{8}$/)
  assert.equal(profile.nickname,'')
  assert.equal(profile.avatar,'momo')
  await post('friends',{action:'list'},first,403)
  await post('sync',{goal:60,workouts:[]},first,403)
  const original = (await post('session',{},other)).profile
  assert.notEqual(profile.number,original.number)
  const edit = {nickname:' 早起的企鹅 · 7 ',avatar:'penguin',revision:0,number:original.number,id:other.id}
  await post('profile',edit,null,401)
  for (const nickname of ['','   ','---','a'.repeat(17),'蹲\n友','a\u202eb']) {
    await post('profile',{...edit,nickname},first,400)
  }
  for (const avatar of [null,'lion','https://invalid.test/image','data:image/jpeg;base64,/9j/2Q==']) {
    await post('profile',{...edit,avatar},first,400)
  }
  const saved = await post('profile',edit,first)
  assert.deepEqual(saved,{number:profile.number,nickname:'早起的企鹅 · 7',avatar:'penguin',revision:1})
  await post('profile',edit,second,409)
  assert.deepEqual((await post('session',{},other)).profile,original)
  assert.deepEqual((await post('session',{},await post('login',a))).profile,saved)
  const row = {id:crypto.randomUUID(), startedAt:1234, duration:50, count:20, detected:19}
  const prefs = {goal:85, companion:'duck',workouts:[]}
  await post('sync',{...prefs,workouts:[row,{...row,count:-1}]},first,400)
  assert.deepEqual((await post('sync',prefs,first)).workouts,[])
  await post('sync',{...prefs,workouts:[row,row]},first)
  const restore = await post('sync',{...prefs,goal:60},second)
  assert.deepEqual(restore.profile,saved)
  assert.equal(restore.goal,85)
  assert.equal(restore.workouts.length,1)
  const target = {goal:36,goalSets:3,repsPerSet:12,changed:true,workouts:[]}
  assert.equal('companion' in await post('sync',target,first),false)
  const revised = {...target,goalSets:4,repsPerSet:9}
  await post('sync',revised,first)
  for (const invalid of [{goal:40},{goalSets:0},{goalSets:21,goal:189},{repsPerSet:101,goal:404},{goalSets:undefined}]) {
    await post('sync',{...revised,...invalid},first,400)
  }
  const oldClient = await post('sync',prefs,second)
  assert.equal(oldClient.goal,prefs.goal)
  assert.equal(oldClient.companion,'momo')
  assert.equal(oldClient.workouts.length,1)
  const synced = await post('sync',{...target,changed:false},second)
  assert.deepEqual([synced.goal,synced.goalSets,synced.repsPerSet],[36,4,9])
  await post('sync',{...prefs,changed:true,goal:60,goalSets:4,repsPerSet:15},first)
  await post('sync',{...prefs,changed:true,goal:60,companion:'momo'},second)
  const legacyEdit = await post('sync',{...target,changed:false},first)
  assert.deepEqual([legacyEdit.goalSets,legacyEdit.repsPerSet,legacyEdit.companion],[4,15,undefined])
  const jpeg = readFileSync(new URL('./fixtures/avatar.jpg',import.meta.url))
  const dataURI = data => 'data:image/jpeg;base64,' + data.toString('base64')
  const photo = {nickname:'另一个用户',avatar:dataURI(jpeg),revision:0}
  const wrongSize = Buffer.from(jpeg)
  wrongSize.writeUInt16BE(512,wrongSize.indexOf(Buffer.from([0xff,0xc0]))+5)
  for (const invalid of [wrongSize, jpeg.subarray(0,-2), Buffer.concat([jpeg,Buffer.alloc(48*1024)])]) {
    await post('profile',{...photo,avatar:dataURI(invalid)},other,400)
  }
  await post('profile',photo,other)
  await post('profile',{nickname:'只改昵称',revision:1},other)
  assert.equal((await post('session',{},await post('login',b))).profile.avatar,photo.avatar)
  let revision = 2
  for (const avatar of ['momo','penguin','shark','bee','caterpillar','frog','rooster','goat']) {
    const preset = await post('profile',{nickname:'只改昵称',avatar,revision},other)
    assert.equal(preset.avatar,avatar)
    revision = preset.revision
  }
  assert.deepEqual((await post('sync',{...prefs,id:first.id},other)).workouts,[])
  await post('delete',b,first,403)
  await post('logout',{},first)
  await post('sync',prefs,first,401)
  await post('delete',a,second)
  await post('session',{},second,401)
  const again = await post('login',a)
  assert.notEqual(again.id,first.id)
  const fresh = (await post('session',{},again)).profile
  assert.notEqual(fresh.number,profile.number)
  assert.equal(fresh.nickname,'')
  await post('profile',{nickname:'重来',revision:0},again)
  assert.deepEqual((await post('sync',prefs,again)).workouts,[])
})
