import { createHmac, randomUUID } from 'node:crypto'

function requireThat(ok, status) {
  if (!ok) throw Object.assign(new Error(), {status})
}

// Only keyed identifiers and send metadata are persisted. The provider owns the codes.
export function phoneAuth(db, {key, send, verify, pilot}, now = Date.now) {
  const digest = value => createHmac('sha256', key).update(value).digest('hex')
  db.exec(`CREATE TABLE IF NOT EXISTS sms_requests(
    id TEXT PRIMARY KEY, subject TEXT NOT NULL, purpose TEXT NOT NULL,
    created INTEGER NOT NULL, attempts INTEGER DEFAULT 0, ready INTEGER DEFAULT 0)`)
  const sql = text => db.prepare(text)
  function subjectOf(phone) {
    requireThat(typeof phone === 'string' && /^1[3-9][0-9]{9}$/.test(phone),400)
    const subject = digest('+86' + phone)
    if (pilot) requireThat(subject === pilot.subject && now() < pilot.until,403)
    return subject
  }
  return {
    async request(phone, expected) {
      const subject = subjectOf(phone)
      const purpose = expected ? 'delete' : 'login'
      requireThat(!expected || expected === subject,403)
      if (pilot) requireThat(purpose === 'login',403)
      const time = now()
      sql('DELETE FROM sms_requests WHERE created<=?').run(time-86400000)
      const {latest, total} = sql('SELECT MAX(created) latest, COUNT(*) total FROM sms_requests WHERE subject=?').get(subject)
      requireThat((latest == null || time-latest >= 60000) && total < 5 &&
        sql('SELECT COUNT(*) n FROM sms_requests').get().n < 100,429)
      const id = randomUUID()
      if (!pilot) sql('UPDATE sms_requests SET ready=0 WHERE subject=?').run(subject)
      // Reserve the pilot's single send before contacting the provider, even across restarts.
      const reserved = sql(`INSERT INTO sms_requests(id,subject,purpose,created)
        SELECT ?,?,?,? WHERE ?=0 OR NOT EXISTS (SELECT 1 FROM sms_requests WHERE subject=?)`)
        .run(id,subject,purpose,time,pilot ? 1 : 0,subject)
      requireThat(reserved.changes === 1,429)
      const sent = await send(phone,purpose,id).catch(()=>false)
      requireThat(sent === true,503)
      sql('UPDATE sms_requests SET ready=1 WHERE id=? AND NOT EXISTS (SELECT 1 FROM sms_requests WHERE subject=? AND created>?)').run(id,subject,time)
      return {challenge:id}
    },
    async confirm({phone,code,challenge}, expected) {
      const subject = subjectOf(phone)
      if (pilot) requireThat(!expected,403)
      requireThat(typeof challenge === 'string' && typeof code === 'string' && /^\d{6}$/.test(code),400)
      requireThat(!expected || subject === expected,403)
      const purpose = expected ? 'delete' : 'login'
      const attempt = sql(`UPDATE sms_requests SET attempts=attempts+1 WHERE id=? AND subject=? AND purpose=?
        AND ready=1 AND attempts<5 AND created>?`).run(challenge,subject,purpose,now()-300000)
      requireThat(attempt.changes === 1,403)
      const valid = await verify(phone,purpose,challenge,code).catch(()=>{requireThat(false,503)})
      requireThat(valid === true && sql('UPDATE sms_requests SET ready=0 WHERE id=? AND ready=1 AND created>?').run(challenge,now()-300000).changes === 1,403)
      return subject
    }
  }
}

export async function smsConfig(env = process.env) {
  if (!['1','pilot'].includes(env.SMS_ENABLED)) return null
  let pilot
  if (env.SMS_ENABLED === 'pilot') {
    const until = Number(env.SMS_PILOT_UNTIL)
    if (!/^[a-f0-9]{64}$/.test(env.SMS_PILOT_SUBJECT ?? '') ||
        !Number.isSafeInteger(until) || until > Date.now()+600000) throw new Error('Invalid SMS pilot')
    if (until <= Date.now()) return null
    pilot = {subject:env.SMS_PILOT_SUBJECT,until}
  } else if (env.SMS_PILOT_SUBJECT || env.SMS_PILOT_UNTIL) throw new Error('Remove SMS pilot settings first')
  for (const name of ['SMS_ROLE','SMS_SIGN','SMS_LOGIN_TEMPLATE','SMS_DELETE_TEMPLATE','SMS_ID_KEY']) {
    if (!env[name]?.trim()) throw new Error(`Missing ${name}`)
  }
  if (!/^[a-f0-9]{64}$/.test(env.SMS_ID_KEY)) throw new Error('Invalid SMS_ID_KEY')
  const {default: SDK, SendSmsVerifyCodeRequest, CheckSmsVerifyCodeRequest} = await import('@alicloud/dypnsapi20170525')
  const {default: Credentials, Config} = await import('@alicloud/credentials')
  const {$OpenApiUtil} = await import('@alicloud/openapi-core')
  const credential = new Credentials.default(new Config({type:'ecs_ram_role',roleName:env.SMS_ROLE,disableIMDSv1:true}))
  const client = new SDK.default(new $OpenApiUtil.Config({credential,endpoint:'dypnsapi.aliyuncs.com',
    protocol:'HTTPS',connectTimeout:4000,readTimeout:8000}))
  const fields = (phoneNumber,purpose,outId) => ({phoneNumber, countryCode:'86',schemeName:'dundun-'+purpose,outId})
  return {
    pilot,
    key: Buffer.from(env.SMS_ID_KEY,'hex'),
    async send(phone,purpose,id) {
      const {body} = await client.sendSmsVerifyCode(new SendSmsVerifyCodeRequest({
        ...fields(phone,purpose,id),signName:env.SMS_SIGN,autoRetry:0,
        templateCode:purpose === 'delete' ? env.SMS_DELETE_TEMPLATE : env.SMS_LOGIN_TEMPLATE,
        templateParam:JSON.stringify({code:'##code##',min:'5'}),codeLength:6,codeType:1,
        interval:60,validTime:300,duplicatePolicy:1,returnVerifyCode:false
      }))
      return body.code === 'OK' && body.success === true
    },
    async verify(phone,purpose,id,verifyCode) {
      const {body} = await client.checkSmsVerifyCode(new CheckSmsVerifyCodeRequest({...fields(phone,purpose,id),verifyCode}))
      return body.code === 'OK' && body.model?.verifyResult === 'PASS'
    }
  }
}
