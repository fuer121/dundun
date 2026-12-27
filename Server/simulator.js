// Local-only test double. No test credentials are accepted by server.js.
import { randomBytes } from 'node:crypto'
import { service } from './server.js'
const sms = {
  key: randomBytes(32),
  send: async () => true,
  verify: async (_phone,_purpose,_challenge,code) => code === '246810'
}
service(':memory:', async ({provider,code}) => provider === 'wechat' && code === 'simulator' ? 'local' : null,undefined,sms)
  .listen(8787,'127.0.0.1')
