import { test } from 'node:test'
import assert from 'node:assert/strict'
import { service } from './server.js'

test('friends: consent, exact search, directional requests, stale actions, deletion and limits', async t=>{
  const server = service(':memory:',async ({code})=>code)
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
  t.after(()=>server.close())
  async function post(path,body,account,status=200) {
    const r = await fetch(`http://127.0.0.1:${server.address().port}/${path}`,{
      method:'POST',headers:{authorization:`Bearer ${account?.token}`},body:JSON.stringify(body)})
    assert.equal(r.status,status,`${path} ${body.action}`)
    return r.json()
  }
  const act = (user,action,fields={},status)=>post('friends',{action,...fields},user,status)
  const login = async code=>{
    const session = await post('login',{provider:'apple',code})
    const {number} = await post('profile',{nickname:code,avatar:'frog',revision:0},session)
    return {...session,number}
  }
  const a=await login('a'), b=await login('b'), c=await login('c')
  const target={number:b.number}
  await act(null,'list',{},401)
  await act(a,'search',{number:'123'},400)
  assert.equal((await act(a,'search',target)).match,null)
  await act(a,'request',target,409)
  for (const u of [a,b]) await act(u,'visibility',{enabled:true})
  await act(b,'request',target,409)
  const found=await act(a,'search',target)
  assert.equal(found.match.avatar,'frog')
  assert.deepEqual(Object.keys(found.match).sort(),['avatar','nickname','number'])
  const request=async()=>({link:(await act(a,'request',target)).people[0].link})
  const old=await request()
  await act(a,'request',target,409)
  await act(b,'request',{number:a.number},409)
  await act(a,'accept',old,409)
  await act(c,'accept',old,409)
  await act(b,'reject',old)
  assert.deepEqual((await act(a,'list')).people,[])
  await act(a,'cancel',await request())
  const current=await request()
  await act(b,'accept',old,409)
  assert.equal((await act(b,'list')).people[0].state,'incoming')
  assert.equal((await act(a,'list')).people[0].state,'outgoing')
  await act(b,'accept',current)
  await act(b,'visibility',{enabled:false})
  for (const u of [a,b]) assert.equal((await act(u,'list')).people[0].state,'friend')
  await act(c,'remove',current,409)
  await act(a,'remove',current)
  assert.deepEqual((await act(b,'list')).people,[])
  await act(b,'visibility',{enabled:true})
  await act(b,'accept',await request())
  await post('delete',{provider:'apple',code:'a'},a)
  assert.deepEqual((await act(b,'list')).people,[])
  for(let i=0;i<20;i++) await act(c,'search',target)
  await act(c,'search',target,429)
})
