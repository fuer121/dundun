// Run from a machine outside the server after DNS and TLS are configured.
import assert from 'node:assert/strict'
const args = process.argv.slice(2)
const [origin, link, identifier = '4669854YF9.app.dundun.squats'] = args.filter(arg => arg !== '--release')
const api = new URL(origin)
const callback = new URL(link)
assert(api.protocol === 'https:' && callback.protocol === 'https:' && callback.pathname.endsWith('/'))
async function request(url, method = 'GET', status = 200) {
  const res = await fetch(url,{method,redirect:'error',signal:AbortSignal.timeout(10000),body:method==='POST'?'{}':undefined})
  assert.equal(res.status,status,`${url.pathname}: HTTP ${res.status}`)
  assert.match(res.headers.get('content-type') || '',/^application\/json\b/)
  return res.json()
}
const health = await request(new URL('/healthz',api))
assert.equal(health.ok,true)
if (args.includes('--release')) {
  assert.equal(health.accountsEnabled,true,'Production accounts must be enabled')
  assert.equal(health.smsEnabled,false,'Unexpected SMS rollout')
}
const {applinks} = await request(new URL('/.well-known/apple-app-site-association',callback))
assert(applinks.details.some(d=>d.appIDs?.includes(identifier) && d.components?.some(c=>c['/']===callback.pathname+'*' && !c.exclude)), 'Check app identifier and callback path')
await request(new URL('/session',api),'POST',health.accountsEnabled ? 401 : 503)
console.log('HTTPS, database and Universal Link association passed.',health.accountsEnabled ? 'Accounts enabled.' : 'Accounts disabled.')
