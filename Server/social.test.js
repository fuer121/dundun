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
    const user = await post(null,'login',{provider:'apple',code,rankingByDefault:true})
    const {number} = await post(user,'profile',{nickname:code,revision:0})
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

test('private remarks and automatic rankings respect friendship, calendar boundaries and revocation', async t=>{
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
  const pending = await act(c,'request',{number:a.number})
  assert.deepEqual(pending.board,[{number:c.number,day:0,week:0,month:0}])
  const {myNumber,ranking,board} = await act(a,'list')
  assert.equal(ranking,true)
  assert.equal(myNumber,a.number)
  assert.equal(board.length,2)
  assert.deepEqual(board.find(row=>row.number===b.number),{number:b.number,day:20,week:20,month:50})
  now+=day
  assert.deepEqual((await act(a,'list')).board.find(row=>row.number===b.number),{number:b.number,day:0,week:70,month:100})
  for (const enabled of [undefined,null,0,'false']) await act(b,'ranking',{enabled},400)
  for (let i=0;i<2;i++) {
    const hidden = await act(b,'ranking',{enabled:false})
    assert.equal(hidden.ranking,false)
    assert.deepEqual(hidden.board,[])
    assert.deepEqual((await act(a,'list')).board.map(row=>row.number),[a.number])
  }
  await act(a,'remove',{link})
  assert.equal((await act(a,'list')).board.length,1)
  await connect(a,b)
  assert.equal((await act(b,'list')).people[0].remark,null)
  assert.deepEqual((await act(b,'list')).board,[])
  assert.equal((await act(a,'list')).board.length,1)
  assert.equal((await act(b,'ranking',{enabled:true})).board.length,2)
  assert.equal((await act(b,'ranking',{enabled:true})).ranking,true)
  assert.equal((await act(a,'list')).board.find(row=>row.number===b.number).month,100)
  await act(a,'remove',{link:(await act(b,'list')).people[0].link})
  assert.equal((await act(b,'list')).board.length,1)
})

async function startBothCompetitions({a,b,c,act,connect}) {
  const link=await connect(a,b)
  const links=[link,await connect(a,c)]
  const invite=(await act(a,'invite',{link})).people.find(p=>p.link===link).challenge
  await act(b,'join',{link,round:invite.round})
  const [race]=(await act(a,'createRace',{links})).races
  await act(b,'joinRace',{round:race.round})
  const [game]=(await act(a,'startRace',{round:race.round})).races
  return {link,game}
}

test('two offline sessions replayed after reconnect score only once in each competition', async t=>{
  let now=Date.UTC(2026,11,28)
  const clients=await setup(t,()=>now)
  const {a,act,sync}=clients
  const {link}=await startBothCompetitions(clients)
  const sessions=[workout(now,10),workout(now+60000,10)]
  now+=120000
  await sync(a,...sessions)
  const replay=await sync(a,...sessions.toReversed())
  assert.equal(replay.workouts.length,2)
  const {people,races}=await act(a,'list')
  const duel=people.find(p=>p.link===link).challenge
  assert.equal(duel.mine,20)
  assert.equal(duel.myDays[0],20)
  assert.equal(races[0].members.find(m=>m.mine).score,20)
})

test('incremental sync rolls back conflicts and backs up late sessions without changing final scores',async t=>{
  let now=Date.UTC(2026,11,28)
  const clients=await setup(t,()=>now)
  const {a,act,post}=clients
  const {link,game}=await startBothCompetitions(clients)
  const sessions=[workout(now,10),workout(now+60000,10)]
  const delta=(cursor,workouts,status)=>post(a,'sync',{syncVersion:2,goal:60,cursor,workouts},status)
  now=game.deadline*1000-1
  const {nextCursor}=await delta(null,sessions)
  const conflict={...sessions[0],count:99}
  await delta(nextCursor,[workout(now,50),conflict],409)
  const replay=await delta(nextCursor,sessions.toReversed())
  assert.deepEqual(replay.changes,[])
  assert.deepEqual(replay.confirmedIDs,sessions.toReversed().map(w=>w.id.toUpperCase()))
  now++
  const late=workout(now-60000,80)
  const final=await delta(nextCursor,[late,...sessions])
  assert.deepEqual(final.changes,[{...late,id:late.id.toUpperCase()}])
  const {people,races}=await act(a,'list')
  const friend=people.find(p=>p.link===link)
  assert.equal(friend.challenge.mine,20)
  assert.equal(friend.challenge.myDays[0],20)
  assert.equal(races[0].state,'finished')
  assert.equal(races[0].members.find(m=>m.mine).score,20)
  assert.equal(friend.history.wins,2)
})

test('four players can join, score and settle on the same clock',async t=>{
  let now=Date.UTC(2027,0,1)
  const {a,b,c,d,act,sync,connect}=await setup(t,()=>now)
  const links=[await connect(a,b),await connect(a,c),await connect(a,d)]
  await act(d,'ranking',{enabled:false})
  const [invite]=(await act(a,'createRace',{links})).races
  assert.equal(invite.total,4)
  const round={round:invite.round}
  for (const guest of [b,c,d]) await act(guest,'joinRace',round)
  const [game]=(await act(a,'startRace',round)).races
  assert.equal(game.members.length,4)
  for (const [i,user] of [a,b,c,d].entries()) await sync(user,workout(now,10+i))
  now=game.deadline*1000
  const [result]=(await act(d,'list')).races
  assert.equal(result.state,'finished')
  assert.deepEqual(result.members.map(m=>[m.score,m.days[0]]),[[10,10],[11,11],[12,12],[13,13]])
  assert.deepEqual((await act(a,'list')).people.map(p=>p.history.losses),[1,1,1])
})

test('host starts a shared clock, only accepted guests score and a removed friend loses access',async t=>{
  let now = Date.UTC(2026,11,28)
  const {a,b,c,d,act,sync,connect,post} = await setup(t,()=>now)
  const links = [await connect(a,b),await connect(a,c)]
  await act(a,'createRace',{links:[...links,await connect(a,d),crypto.randomUUID()]},400)
  await act(b,'createRace',{links},409)
  await act(a,'createRace',{links:[links[0],links[0]]},400)
  await act(a,'remark',{link:links[0],remark:'私人备注'})
  const [invite]=(await act(a,'createRace',{links})).races
  const round={round:invite.round}
  assert.equal(invite.total,3)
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
  assert.equal(game.deadline*1000,Date.UTC(2027,0,4,16))
  assert.deepEqual((await act(d,'list')).races,[])
  await act(d,'joinRace',round,409)
  await act(b,'leaveRace',round,409)
  const first=workout(now,25)
  await sync(b,workout(now-1,70),first,first)
  await sync(a,workout(now,31))
  await sync(c,workout(now,31))
  const midnight=Date.UTC(2026,11,29,16)
  now=game.deadline*1000-1
  await sync(b,workout(midnight-1,1),workout(midnight,2),workout(now,1))
  now=game.deadline*1000
  await sync(b,workout(now-60,99))
  const [result]=(await act(c,'list')).races
  assert.equal(result.state,'finished')
  assert.deepEqual(result.members.map(m=>m.score),[31,29,31])
  assert.deepEqual(result.members[1].days,[26,2,0,0,0,0,1])
  const {people} = await act(a,'list')
  assert.deepEqual(people.find(f=>f.number===b.number).history,{wins:1,losses:0,draws:0})
  assert.deepEqual(people.find(f=>f.number===c.number).history,{wins:0,losses:0,draws:1})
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
  assert.deepEqual((await act(c,'list')).races,[])
  await act(c,'joinRace',round,409)
  await sync(c,workout(now,90))
  await sync(b,workout(now,42))
  now=started.deadline*1000+7*day-1
  const [finished]=(await act(a,'list')).races
  assert.equal(finished.state,'finished')
  assert.deepEqual(finished.members.map(m=>m.score),[0,42])
  now+=1
  const {races,people}=await act(b,'list')
  assert.deepEqual(races,[])
  assert.deepEqual(people[0].history,{wins:1,losses:0,draws:0})
})

test('seven Beijing dates begin on the start day; history survives an unseen rematch',async t=>{
  let now=Date.UTC(2026,11,28,15,10)
  const {a,b,act,sync,connect}=await setup(t,()=>now)
  const link=await connect(a,b)
  const game=async()=>{
    const {round}=(await act(a,'invite',{link})).people[0].challenge
    await act(b,'join',{link,round})
  }
  await game()
  const start=now
  const midnight=Date.UTC(2026,11,28,16)
  now=midnight+6*day-1
  const first=workout(midnight-1,10)
  await sync(a,workout(start-1,30),first,first,...[1,2,3,4,5,6].map(n=>workout(midnight+(n-1)*day,n)))
  await sync(b,workout(start,12))
  const [active]=(await act(a,'list')).people
  assert.equal(active.challenge.deadline*1000,Date.UTC(2027,0,3,16))
  assert.deepEqual(active.challenge.myDays,[10,1,2,3,4,5,6])
  assert.equal(active.challenge.mine,31)
  assert.deepEqual(active.history,{wins:0,losses:0,draws:0})
  now++
  await sync(a,workout(now-1,21))
  assert.equal((await act(a,'list')).people[0].challenge.mine,31)
  await game()
  await sync(b,workout(now,5))
  now+=7*day
  await game()
  now+=7*day
  for (const u of [a,b,b]) assert.deepEqual((await act(u,'list')).people[0].history,{wins:1,losses:1,draws:1})
})

test('only joined racers can request each other; requests stay private until accepted',async t=>{
  let now=Date.now()
  const {a,b,c,d,act,sync,connect,post}=await setup(t,()=>now)
  await post(c,'profile',{nickname:'小舟',avatar:'penguin',revision:1})
  const links=[await connect(a,b),await connect(a,c)]
  await act(c,'visibility',{enabled:false})
  const [invite]=(await act(a,'createRace',{links})).races
  const round={round:invite.round}
  const [waiting]=(await act(b,'joinRace',round)).races
  assert.ok(waiting.members.every(m=>!m.contact))
  assert.equal(waiting.members.find(m=>m.host).friendLink,links[0])
  await act(c,'joinRace',round)
  const peer=list=>list.races[0].members.find(m=>!m.mine && !m.host).contact
  const {ticket,state}=peer(await act(b,'list'))
  assert.equal(state,'available')
  const args={...round,ticket}
  await act(d,'requestRacer',args,409)
  await act(c,'requestRacer',args,409)
  await act(b,'requestRacer',{...args,round:crypto.randomUUID()},409)
  await act(a,'startRace',round)
  const sent=await act(b,'requestRacer',args)
  assert.equal(peer(sent).state,'outgoing')
  assert.equal(sent.races[0].members.find(m=>m.contact).friendLink,undefined)
  assert.ok(!JSON.stringify(sent).includes(c.number))
  assert.ok(!JSON.stringify(sent).includes(c.id))
  assert.ok(!JSON.stringify(sent).includes('penguin'))
  await act(b,'requestRacer',args,409)
  const inbox=await act(c,'list')
  const received=peer(inbox)
  assert.equal(received.state,'incoming')
  assert.equal(inbox.people.find(p=>p.number===b.number).avatar,'momo')
  await act(c,'reject',{link:received.link})
  assert.equal(peer(await act(b,'list')).state,'available')
  await sync(b,workout(now,11))
  now+=7*day
  await act(b,'requestRacer',args)
  const {link}=peer(await act(c,'list'))
  await act(c,'accept',{link})
  const result=await act(b,'list')
  assert.equal(peer(result),undefined)
  assert.equal(result.races[0].members.find(m=>!m.mine && !m.host).friendLink,link)
  assert.equal(result.people.find(p=>p.number===c.number).avatar,'penguin')
  assert.deepEqual(result.people.find(p=>p.number===c.number).history,{wins:1,losses:0,draws:0})
  await act(b,'remove',{link})
  now+=7*day
  await act(b,'requestRacer',args,409)
})
