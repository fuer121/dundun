import { test } from 'node:test'
import assert from 'node:assert/strict'
import { service } from './server.js'

test('friends: default exact search, updated avatars, legacy opt-out, directional requests and limits', async t=>{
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
  const a=await login('a'), c=await login('c')
  const b=await post('login',{provider:'apple',code:'b'})
  const {number}=(await post('session',{},b)).profile
  const target={number}
  await act(null,'list',{},401)
  await act(a,'search',{number:'123'},400)
  // Older builds can copy a number before saving a nickname.
  await act(b,'list',{},403)
  await act(b,'search',{number:a.number},403)
  assert.equal((await act(a,'search',target)).match,null)
  await act(a,'request',target,409)
  await post('profile',{number,nickname:'b',revision:0},b)
  assert.equal((await act(b,'list')).discoverable,true)
  assert.equal((await act(b,'search',target)).match,null)
  await act(b,'request',target,409)
  assert.deepEqual((await act(a,'search',target)).match,{...target,nickname:'b',avatar:'momo'})
  const updated=await post('profile',{nickname:'b',avatar:'penguin',revision:1},b)
  assert.equal(updated.revision,2)
  assert.deepEqual((await act(a,'search',target)).match,{...target,nickname:'b',avatar:'penguin'})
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
  assert.equal((await act(a,'list')).people[0].avatar,'penguin')
  assert.equal((await act(b,'visibility',{enabled:false})).discoverable,false)
  for (const u of [a,b]) assert.equal((await act(u,'list')).people[0].state,'friend')
  await act(c,'remove',current,409)
  await act(a,'remove',current)
  assert.deepEqual((await act(b,'list')).people,[])
  assert.equal((await act(a,'search',target)).match,null)
  await act(a,'request',target,409)
  assert.equal((await act(b,'visibility',{enabled:true})).discoverable,true)
  await act(b,'accept',await request())
  await post('delete',{provider:'apple',code:'a'},a)
  assert.deepEqual((await act(b,'list')).people,[])
  for(let i=0;i<20;i++) await act(c,'search',target)
  await act(c,'search',target,429)
})
