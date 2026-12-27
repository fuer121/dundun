import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { generateKeyPair, exportPKCS8, exportJWK, SignJWT, jwtVerify } from 'jose'
import { service } from './server.js'
import { productionConfig } from './providers.js'

test('Apple-only login, repeat authorization and revocation', async t => {
  const directory = mkdtempSync(join(tmpdir(),'dundun-apple-'))
  t.after(()=>rmSync(directory,{recursive:true,force:true}))
  const client = await generateKeyPair('ES256',{extractable:true})
  const apple = await generateKeyPair('RS256')
  const origin = 'https://appleid.apple.com'
  const audience = 'app.dundun.test'
  const nonce = crypto.randomUUID()
  const keyFile = join(directory,'test.p8')
  writeFileSync(keyFile, await exportPKCS8(client.privateKey), {mode:0o600})
  Object.assign(process.env,{WX_APP_ID:'',WX_APP_SECRET:'',APPLE_CLIENT_ID:audience,APPLE_TEAM_ID:'ABCDEFGHIJ',
    APPLE_KEY_ID:'ABCDEF1234',APPLE_KEY_FILE:keyFile,DB_FILE:':memory:'})
  const request = globalThis.fetch
  const revoked = []
  t.mock.method(globalThis,'fetch',async (url,options)=>{
    if (String(url) === `${origin}/auth/keys`) {
      return Response.json({keys:[{...await exportJWK(apple.publicKey),kid:'test',alg:'RS256'}]})
    }
    const form = options.body
    await jwtVerify(form.get('client_secret'),client.publicKey,{
      algorithms:['ES256'],issuer:'ABCDEFGHIJ',audience:origin,subject:audience
    })
    assert.equal(form.get('client_id'),audience)
    if (url === `${origin}/auth/revoke`) {
      revoked.push(form.get('token'))
      return new Response()
    }
    assert.equal(url,`${origin}/auth/token`)
    const subject = form.get('code') === 'different' ? 'other' : 'same'
    const token = await new SignJWT({nonce}).setProtectedHeader({alg:'RS256',kid:'test'})
      .setIssuer(origin).setSubject(subject).setAudience(audience).setIssuedAt().setExpirationTime('5m').sign(apple.privateKey)
    return Response.json({id_token:token,refresh_token:'test-refresh'})
  })
  const server = service(':memory:',undefined,await productionConfig())
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
  t.after(()=>server.close())
  async function post(path,fields,token,status=200) {
    const res = await request(`http://127.0.0.1:${server.address().port}/${path}`,{
      method:'POST',headers:token ? {authorization:`Bearer ${token}`} : {},
      body:JSON.stringify({provider:'apple',nonce,...fields})
    })
    assert.equal(res.status,status)
    return res.json()
  }
  await post('login',{provider:'wechat',code:'disabled'},null,403)
  await post('login',{nonce:crypto.randomUUID(),code:'mismatch'},null,403)
  const first = await post('login',{code:'first'})
  const second = await post('login',{code:'second'})
  assert.equal(first.provider,'apple')
  assert.equal(first.id,second.id)
  await post('delete',{code:'different'},first.token,403)
  assert.deepEqual(revoked,[])
  await post('delete',{code:'again'},first.token)
  assert.deepEqual(revoked,['test-refresh'])
  await post('session',{},second.token,401)
})
