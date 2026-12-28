import { test } from 'node:test'
import assert from 'node:assert/strict'
import { service } from './server.js'

const day = 86400000
const epoch = Date.UTC(2001,0,1)
const workout = (time,count) => ({id:crypto.randomUUID(),startedAt:(time-epoch)/1000,duration:40,count,detected:count})

async function setup(t, clock) {
  const server = service(':memory:', async ({code})=>code, undefined,null,clock)
  await new Promise(resolve => server.listen(0,'127.0.0.1',resolve))
  t.after(()=>server.close())
  async function post(user,path,body,status=200) {
    const res = await fetch(`http://127.0.0.1:${server.address().port}/${path}`,{
      method:'POST',headers:{authorization:`Bearer ${user?.token}`},body:JSON.stringify(body)})
    assert.equal(res.status,status,body.action || path)
    return res.json()
  }
  const act = (user,action,fields,status) => post(user,'friends',{action,...fields},status)
  const sync = (user,...workouts) => post(user,'sync',{goal:60,workouts})
  async function login(code) {
    const user = await post(null,'login',{provider:'apple',code})
    const {number} = await post(user,'profile',{nickname:code,revision:0})
    await act(user,'visibility',{enabled:true})
    return {...user,number}
  }
  async function connect(from,to) {
    const {people} = await act(from,'request',{number:to.number})
    const link = people.find(p=>p.number===to.number).link
    await act(to,'accept',{link})
    return link
  }
  const [a,b,c,d] = await Promise.all(['阿信','小林','小舟','小云'].map(login))
  return {a,b,c,d,act,sync,connect,post}
}

test('private remarks and opt-in rankings respect friendship, calendar boundaries and revocation', async t=>{
  // Monday Jan 4 in China, Sunday UTC.
  let now = Date.UTC(2027,0,3,17)
  const {a,b,c,act,sync,connect} = await setup(t,()=>now)
  const link = await connect(a,b)
  await act(c,'remark',{link,remark:'越权'},409)
  await act(a,'remark',{link,remark:'林'.repeat(25)},400)
  assert.equal((await act(a,'remark',{link,remark:'  同桌 '})).people[0].remark,'同桌')
  assert.equal((await act(b,'list')).people[0].remark,null)
  assert.equal((await act(b,'remark',{link,remark:'队长'})).people[0].remark,'队长')
  assert.equal((await act(a,'remark',{link,remark:''})).people[0].remark,null)
  const first=workout(now-3600000,20)
  await sync(b,first,first,workout(now-3600001,30),workout(now-4*day,40),workout(now+1,50))
  for (const user of [b,c]) await act(user,'ranking',{enabled:true})
  assert.deepEqual((await act(a,'list')).board,[])
  const {myNumber,board} = await act(a,'ranking',{enabled:true})
  assert.equal(myNumber,a.number)
  assert.equal(board.length,2)
  assert.deepEqual(board.find(row=>row.number===b.number),{number:b.number,day:20,week:20,month:50})
  now+=day
  assert.deepEqual((await act(a,'list')).board.find(row=>row.number===b.number),{number:b.number,day:0,week:70,month:100})
  await act(b,'ranking',{enabled:false})
  assert.equal((await act(a,'list')).board.length,1)
  await act(b,'ranking',{enabled:true})
  await act(a,'remove',{link})
  assert.equal((await act(a,'list')).board.length,1)
  await connect(a,b)
  assert.equal((await act(b,'list')).people[0].remark,null)
})

test('host starts a shared clock, only accepted guests score and a removed friend loses access',async t=>{
  let now = Date.UTC(2026,11,28)
  const {a,b,c,d,act,sync,connect,post} = await setup(t,()=>now)
  const links = [await connect(a,b),await connect(a,c),await connect(a,d)]
  await act(b,'createRace',{links},409)
  await act(a,'createRace',{links:[links[0],links[0]]},400)
  await act(a,'remark',{link:links[0],remark:'私人备注'})
  const [invite]=(await act(a,'createRace',{links})).races
  const round={round:invite.round}
  assert.equal(invite.total,4)
  assert.ok(invite.members.some(m=>m.name==='私人备注'))
  assert.equal((await act(b,'list')).races[0].members.length,2)
  await act(a,'startRace',round,409)
  await act(b,'joinRace',round)
  await act(b,'startRace',round,409)
  const [waiting]=(await act(c,'joinRace',round)).races
  assert.equal(waiting.state,'waiting')
  assert.ok(waiting.members.some(m=>m.name==='小林'))
  assert.ok(!JSON.stringify(waiting).includes(b.number))
  await sync(b,workout(now,10))
  now+=day
  const [game]=(await act(a,'startRace',round)).races
  assert.equal(game.total,3)
  assert.equal(game.deadline*1000,now+7*day)
  assert.deepEqual((await act(d,'list')).races,[])
  await act(d,'joinRace',round,409)
  await act(b,'leaveRace',round,409)
  const first=workout(now,25)
  await sync(b,workout(now-1,70),first,first)
  await sync(a,workout(now,31))
  await sync(c,workout(now,31))
  now+=7*day
  await sync(b,workout(now-60,99))
  const [result]=(await act(c,'list')).races
  assert.equal(result.state,'finished')
  assert.deepEqual(result.members.map(m=>m.score),[31,25,31])
  await act(b,'remove',{link:links[0]})
  assert.deepEqual((await act(b,'list')).races,[])
  await post(a,'delete',{provider:'apple',code:'阿信'})
  assert.deepEqual((await act(c,'list')).races,[])
})

test('group invitations can be declined, withdrawn, cancelled and expire without starting',async t=>{
  let now=Date.now()
  const {a,b,c,act,connect} = await setup(t,()=>now)
  const links=[await connect(a,b),await connect(a,c)]
  const create=async()=>({round:(await act(a,'createRace',{links})).races[0].round})
  const round=await create()
  await act(b,'joinRace',round)
  await act(b,'leaveRace',round)
  await act(c,'leaveRace',round)
  assert.deepEqual((await act(a,'list')).races,[])
  await act(a,'leaveRace',await create())
  assert.deepEqual((await act(c,'list')).races,[])
  const expired=await create()
  now+=7*day
  await act(b,'joinRace',expired,409)
  assert.deepEqual((await act(a,'list')).races,[])
})

test('a host can start with one acceptance and the result expires seven days after the finish',async t=>{
  let now=Date.now()
  const {a,b,c,act,connect,sync} = await setup(t,()=>now)
  const links=[await connect(a,b),await connect(a,c)]
  const [invite]=(await act(a,'createRace',{links})).races
  const round={round:invite.round}
  await act(b,'joinRace',round)
  const [started]=(await act(a,'startRace',round)).races
  assert.equal(started.total,2)
  assert.equal(started.state,'active')
  await act(a,'startRace',round,409)
  await sync(c,workout(now,90))
  await sync(b,workout(now,42))
  now+=14*day-1
  const [finished]=(await act(a,'list')).races
  assert.equal(finished.state,'finished')
  assert.deepEqual(finished.members.map(m=>m.score),[0,42])
  now+=1
  assert.deepEqual((await act(b,'list')).races,[])
})
