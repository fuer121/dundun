import { SignJWT, importPKCS8, createRemoteJWKSet, jwtVerify } from 'jose'
import { readFileSync } from 'node:fs'

const apple = 'https://appleid.apple.com'
const keys = createRemoteJWKSet(new URL(`${apple}/auth/keys`))
const env = process.env
function required(name) {
  if (!env[name]?.trim()) throw new Error(`Missing configuration: ${name}`)
  return env[name]
}

export function associationConfig() {
  if (!/^[A-Z0-9]{10}$/.test(required('APPLE_TEAM_ID')) || !/^[\w-]+(\.[\w-]+)+$/.test(required('APPLE_CLIENT_ID'))) throw new Error('Check Apple identifiers')
  const path = env.WX_LINK_PATH || '/wechat/'
  if (!/^\/([a-zA-Z0-9_-]+\/)+$/.test(path)) throw new Error('Check WX_LINK_PATH')
  return {applinks:{details:[{
    appIDs:[`${env.APPLE_TEAM_ID}.${env.APPLE_CLIENT_ID}`], components:[{'/':path+'*'}]
  }]}}
}

export async function productionConfig() {
  for (const name of ['APPLE_KEY_ID','APPLE_KEY_FILE','DB_FILE']) required(name)
  if ((env.WX_APP_ID || env.WX_APP_SECRET) &&
      (!/^wx[a-zA-Z0-9]{16}$/.test(env.WX_APP_ID) || !/^[a-f\d]{32}$/i.test(env.WX_APP_SECRET))) {
    throw new Error('Check WX_APP_ID and WX_APP_SECRET')
  }
  if (!/^[A-Z0-9]{10}$/.test(env.APPLE_KEY_ID)) throw new Error('Check APPLE_KEY_ID')
  try {
    await importPKCS8(readFileSync(env.APPLE_KEY_FILE, 'utf8'), 'ES256')
  } catch { throw new Error('Cannot load Apple signing key') }
  return associationConfig()
}

async function appleRequest(path, fields) {
  const client_id = required('APPLE_CLIENT_ID')
  const key = await importPKCS8(readFileSync(required('APPLE_KEY_FILE'), 'utf8'), 'ES256')
  const client_secret = await new SignJWT({}).setProtectedHeader({alg:'ES256', kid:required('APPLE_KEY_ID')})
    .setIssuer(required('APPLE_TEAM_ID')).setSubject(client_id).setAudience(apple)
    .setIssuedAt().setExpirationTime('5m').sign(key)
  const response = await fetch(`${apple}/auth/${path}`, {
    method:'POST', redirect:'error', body:new URLSearchParams({client_id, client_secret, ...fields}), signal:AbortSignal.timeout(10000)
  })
  if (!response.ok) throw new Error('Apple authorization failed')
  return response
}

export async function identify({provider, code, nonce}, deletingSubject) {
  if (provider === 'wechat') {
    if (!env.WX_APP_ID || !env.WX_APP_SECRET) return
    const query = new URLSearchParams({appid:required('WX_APP_ID'), secret:required('WX_APP_SECRET'),
      code, grant_type:'authorization_code'})
    const response = await fetch(`https://api.weixin.qq.com/sns/oauth2/access_token?${query}`, {
      signal:AbortSignal.timeout(10000), redirect:'error'
    })
    const data = await response.json()
    if (response.ok && data.access_token && !data.errcode) return data.openid
  } else if (provider === 'apple' && typeof nonce === 'string' && nonce.length >= 32) {
    const tokens = await (await appleRequest('token', {code, grant_type:'authorization_code'})).json()
    const {payload} = await jwtVerify(tokens.id_token, keys, {
      algorithms:['RS256'], issuer:apple, audience:required('APPLE_CLIENT_ID'), requiredClaims:['sub','exp','iat','nonce']
    })
    if (payload.nonce !== nonce) return
    if (deletingSubject && payload.sub === deletingSubject) {
      await appleRequest('revoke', {token:tokens.refresh_token || tokens.access_token,
        token_type_hint:tokens.refresh_token ? 'refresh_token' : 'access_token'})
    }
    return payload.sub
  }
}
