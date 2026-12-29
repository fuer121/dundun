import { test } from 'node:test'
import assert from 'node:assert/strict'
import { service } from './server.js'

test('seven-day challenge: consent, scoring window, retries, final result and rematch', async t=>{
  const week = 604800000
  let now = Date.UTC(2026,11,24)
  const server = service(':memory:',async ({code})=>code,undefined,null,()=>now)
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
  t.after(()=>server.close())
  async function post(path,body,user,status=200) {
    const response = await fetch(`http://127.0.0.1:${server.address().port}/${path}`,{
      method:'POST',headers:{authorization:`Bearer ${user?.token}`},body:JSON.stringify(body)})
    assert.equal(response.status,status,`${path}: ${body.action}`)
    return response.json()
  }
  const login=async code=>{
    const user=await post('login',{provider:'apple',code})
    await post('profile',{nickname:code,revision:0},user)
    return user
  }
  const a=await login('a'), b=await login('b'), outsider=await login('c')
  const {profile}=await post('session',{},b)
  await post('friends',{action:'visibility',enabled:true},b)
  const request=()=>post('friends',{action:'request',number:profile.number},a)
  let {link}=(await request()).people[0]
  const act=async(user,action,round,status)=>(await post('friends',{link,action,round},user,status)).people?.[0]?.challenge
  await act(a,'invite',null,409)
  await act(b,'accept')
  await act(outsider,'invite',null,409)
  const old=await act(a,'invite')
  assert.equal(old.state,'sent')
  assert.equal((await act(b,'list')).state,'received')
  await act(b,'dismiss',old.round)
  const invite=await act(a,'invite')
  await act(b,'join',old.round,409)
  await act(a,'join',invite.round,409)
  await act(outsider,'join',invite.round,409)
  now+=3600000
  const game=await act(b,'join',invite.round)
  // Dec 24, 09:00 Beijing: the seventh day ends at the start of Dec 31.
  assert.equal(game.deadline*1000,Date.UTC(2026,11,30,16))
  assert.equal(game.state,'active')
  await act(a,'invite',null,409)
  await act(a,'dismiss',game.round,409)
  const workout=(count,offset)=>({id:crypto.randomUUID(),startedAt:(now+offset-Date.UTC(2001,0,1))/1000,duration:30,detected:count,count})
  const sync=(user,...workouts)=>post('sync',{goal:60,companion:'momo',workouts},user)
  const first=workout(20,0)
  await sync(a,workout(50,-1),first,first,workout(90,week))
  await sync(a,first)
  await sync(outsider,workout(30,0))
  now=game.deadline*1000-1
  await sync(b,workout(25,-60000))
  const dayOne=[20,0,0,0,0,0,0],daySeven=[0,0,0,0,0,0,25]
  assert.deepEqual(await act(a,'list'),{...game,mine:20,theirs:25,myDays:dayOne,theirDays:daySeven})
  now++
  await sync(a,workout(10,-3600000),workout(40,0))
  assert.deepEqual(await act(b,'list'),{...game,mine:25,theirs:20,state:'finished',myDays:daySeven,theirDays:dayOne})
  const next=await act(b,'invite')
  assert.equal(next.mine,0)
  now+=week
  assert.equal(await act(a,'list'),null)
  await act(a,'join',next.round,409)
  await act(a,'invite')
  await act(a,'remove')
  link=(await request()).people[0].link
  assert.equal(await act(b,'accept'),null)
})
