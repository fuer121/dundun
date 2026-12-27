import { test } from 'node:test'
import assert from 'node:assert/strict'
import { DatabaseSync } from 'node:sqlite'
import { createHmac, randomBytes } from 'node:crypto'
import { service } from './server.js'
import { phoneAuth, smsConfig } from './sms.js'

const phone = '13800000000'
const other = '13900000000'
const mock = () => ({key:randomBytes(32),send:async()=>true,verify:async (_phone,_purpose,_id,code)=>code==='012345'})

test('private pilot: one login send across restarts, no deletion, fixed expiry', async t=>{
  const db = new DatabaseSync(':memory:')
  t.after(()=>db.close())
  let now = Date.now(), sends = 0
  const config = mock()
  const subject = createHmac('sha256',config.key).update('+86'+phone).digest('hex')
  const env = {SMS_ENABLED:'pilot',SMS_PILOT_SUBJECT:subject,SMS_PILOT_UNTIL:String(now+600000)}
  await assert.rejects(smsConfig({...env,SMS_PILOT_SUBJECT:''}),/Invalid SMS pilot/)
  await assert.rejects(smsConfig({...env,SMS_ENABLED:'1'}),/Remove SMS pilot/)
  assert.equal(await smsConfig({...env,SMS_PILOT_UNTIL:String(now-1)}),null)
  config.pilot = {subject,until:now+600000}
  config.send = async()=>{sends++;return true}
  const start = ()=>phoneAuth(db,config,()=>now)
  const auth = start()
  await assert.rejects(auth.request(other),{status:403})
  await assert.rejects(auth.request(phone,subject),{status:403})
  const proof = {phone,code:'012345',...await auth.request(phone)}
  now += 61000
  await assert.rejects(start().request(phone),{status:429})
  assert.equal(await auth.confirm(proof),subject)
  now = config.pilot.until
  await assert.rejects(auth.request(phone),{status:403})
  assert.equal(sends,1)
})

test('SMS expiry, resend, limited attempts, replay and concurrent verification', async t=>{
  const db = new DatabaseSync(':memory:')
  t.after(()=>db.close())
  let now = Date.now()
  const auth = phoneAuth(db,mock(),()=>now)
  const proof = {phone,code:'012345',...await auth.request(phone)}
  await assert.rejects(auth.request(phone),{status:429})
  await assert.rejects(auth.confirm({...proof,phone:other}),{status:403})
  now += 60000
  const newer = {...proof,...await auth.request(phone)}
  await assert.rejects(auth.confirm(proof),{status:403})
  for(let n=0;n<5;n++) await assert.rejects(auth.confirm({...newer,code:'999999'}),{status:403})
  await assert.rejects(auth.confirm(newer),{status:403})
  now += 60000
  const expired = {...proof,...await auth.request(phone)}
  now += 300000
  await assert.rejects(auth.confirm(expired),{status:403})
  const current = {...proof,...await auth.request(phone)}
  const results = await Promise.allSettled([auth.confirm(current),auth.confirm(current)])
  assert.equal(results.filter(r=>r.status==='fulfilled').length,1)
  await assert.rejects(auth.confirm(current),{status:403})
  now += 60000
  await auth.request(phone)
  now += 60000
  await assert.rejects(auth.request(phone),{status:429})
  assert.ok(!JSON.stringify(db.prepare('SELECT * FROM sms_requests').all()).includes(phone))
})

test('phone account: first verification, repeat login, separate identity, deletion and re-registration', async t=>{
  t.mock.timers.enable({apis:['Date'],now:Date.now()})
  const server = service(':memory:',async()=> 'apple-user',undefined,mock())
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
  t.after(()=>server.close())
  const url = `http://127.0.0.1:${server.address().port}/`
  async function post(path,body,status=200,token) {
    const res = await fetch(url+path,{method:'POST',body:JSON.stringify(body),headers:token?{authorization:`Bearer ${token}`}:{}})
    assert.equal(res.status,status)
    return res.json()
  }
  assert.equal((await (await fetch(url+'healthz')).json()).smsEnabled,true)
  const send = {phone,purpose:'login'}
  await post('sms',{...send,phone:'123'},400)
  await post('sms',{phone,purpose:'delete'},401)
  const proof = {provider:'phone',phone,code:'012345',...await post('sms',send)}
  await post('login',{...proof,code:'123456'},403)
  const a = await post('login',proof)
  assert.equal(a.provider,'phone')
  assert.ok(!JSON.stringify(a).includes(phone))
  await post('login',proof,403)
  const b = await post('login',{...proof,phone:other,...await post('sms',{...send,phone:other})})
  assert.notEqual(a.id,b.id)
  t.mock.timers.tick(61000)
  const next = {...proof,...await post('sms',send)}
  await post('delete',next,403,a.token)
  const again = await post('login',next)
  assert.equal(a.id,again.id)
  await post('sms',{phone:other,purpose:'delete'},403,a.token)
  t.mock.timers.tick(61000)
  const deletion = {...proof,...await post('sms',{phone,purpose:'delete'},200,a.token)}
  await post('login',deletion,403)
  await post('delete',deletion,200,a.token)
  await post('session',{},401,again.token)
  t.mock.timers.tick(61000)
  assert.notEqual((await post('login',{...proof,...await post('sms',send)})).id,a.id)
})

test('disabled SMS, missing settings and provider outage fail closed',async t=>{
  assert.equal(await smsConfig({}),null)
  await assert.rejects(smsConfig({SMS_ENABLED:'1'}),/SMS_ROLE/)
  const db = new DatabaseSync(':memory:')
  t.after(()=>db.close())
  const auth=phoneAuth(db,{...mock(),send:async()=>false})
  await assert.rejects(auth.request(phone),{status:503})
  const server = service(':memory:')
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
  t.after(()=>server.close())
  for(const path of ['sms','login']) {
    const res=await fetch(`http://127.0.0.1:${server.address().port}/${path}`,{method:'POST',body:JSON.stringify({phone,provider:'phone',code:'246810'})})
    assert.equal(res.status,503)
  }
})
