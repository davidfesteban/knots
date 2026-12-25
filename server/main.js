import { readFileSync } from 'node:fs'
import { application } from './app.js'

process.umask(0o077)
const token = readFileSync(process.env.TOKEN_FILE ?? '/run/secrets/knots_token','utf8').trim()
const app = application({ token, path: process.env.DATABASE ?? '/db/knots.sqlite' })
for (const signal of ['SIGINT','SIGTERM']) process.once(signal, () => { void app.close() })
await app.listen({host:process.env.HOST ?? '127.0.0.1', port:Number(process.env.PORT ?? 8080)})
