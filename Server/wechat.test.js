import { test } from 'node:test'
import assert from 'node:assert/strict'
import { service } from './server.js'

test('WeChat exchange: reject errors, reuse account across codes and verify deletion', async t => {
  process.env.WX_APP_ID = 'wx0000000000000000'
  process.env.WX_APP_SECRET = '0'.repeat(32)
  const request = globalThis.fetch
  const exchanges = []
  t.mock.method(globalThis, 'fetch', async (url, options) => {
    const {origin, pathname, searchParams} = new URL(url)
    const code = searchParams.get('code')
    exchanges.push({origin, pathname, params: Object.fromEntries(searchParams), redirect: options.redirect})
    if (code === 'expired') return Response.json({errcode:40163, errmsg:'code been used'})
    return Response.json({access_token:'mock-token', openid:code === 'other' ? 'second' : 'first'})
  })
  const server = service(':memory:')
  await new Promise(resolve => server.listen(0,'127.0.0.1',resolve))
  t.after(() => server.close())
  async function post(path, code, token, status = 200) {
    const res = await request(`http://127.0.0.1:${server.address().port}/${path}`, {
      method:'POST', headers:token ? {authorization:`Bearer ${token}`} : {},
      body:JSON.stringify({provider:'wechat',code})
    })
    assert.equal(res.status,status)
    return res.json()
  }
  await post('login','expired',null,403)
  const first = await post('login','a+b&c')
  assert.deepEqual(exchanges[1], {
    origin:'https://api.weixin.qq.com', pathname:'/sns/oauth2/access_token', redirect:'error',
    params:{appid:'wx0000000000000000',secret:'0'.repeat(32),code:'a+b&c',grant_type:'authorization_code'}
  })
  assert.deepEqual(Object.keys(first).sort(),['id','provider','token'])
  const next = await post('login','fresh')
  assert.equal(first.id,next.id)
  assert.notEqual(first.token,next.token)
  await post('delete','other',first.token,403)
  await post('session',undefined,next.token)
  await post('delete','reauth',first.token)
  await post('session',undefined,next.token,401)
})
