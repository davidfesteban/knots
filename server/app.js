import Fastify from 'fastify'
import { timingSafeEqual } from 'node:crypto'
import { z } from 'zod'
import { database, fields, group, id } from './database.js'
import { serveTools } from './mcp.js'

export function application({token, path}) {
  if (!token || token.length < 32 || /\s/.test(token)) throw new Error('Supply a random access token of at least 32 characters')
  if (!path) throw new Error('Set a database path')
  const db = database(path)
  const app = Fastify({bodyLimit: 4 * 1024 * 1024, logger:false})
  const expected = Buffer.from('Bearer ' + token)
  app.addHook('onClose', async () => db.close())
  app.addHook('onRequest', async (req,reply) => {
    reply.header('Cache-Control','no-store')
    if (req.url === '/health' && req.method === 'GET') return
    if (req.headers.origin !== undefined) return reply.code(403).send()
    const received = Buffer.from(req.headers.authorization ?? '')
    if (expected.length !== received.length || !timingSafeEqual(expected,received)) {
      return reply.code(401).header('WWW-Authenticate','Bearer').send()
    }
  })
  app.get('/health', async () => ({ok:true}))
  const input = z.strictObject(fields)
  const transition = z.strictObject({id,previous:z.string().uuid()})
  // Old clients always address main. Scope by route so a legacy server fails closed.
  for (const prefix of ['', '/groups/:group']) {
    app.register(async router => {
      router.addHook('preHandler', async (req,reply) => {
        if (!group.safeParse(req.params.group).success) return reply.code(400).send({error:'Invalid group'})
      })
      router.get('/documents', async req => db.all(req.params.group))
      if (prefix) {
        const snapshot = z.strictObject({revisions:z.record(z.string(),z.string().uuid())})
        router.delete('/documents', async (req,reply) => {
          const parsed = snapshot.safeParse(req.body)
          if (!parsed.success) return reply.code(400).send({error:'Missing group snapshot'})
          if (!db.erase(req.params.group,parsed.data.revisions)) return reply.code(409).send({error:'Group changed'})
          return {ok:true}
        })
      }
      router.get('/trash', async req => db.all(req.params.group,true))
      router.put('/documents', async (req,reply) => {
        const parsed = input.safeParse(req.body)
        if (!parsed.success) return reply.code(400).send({error:'Invalid document'})
        return db.save({...parsed.data,group:req.params.group}) ?? reply.code(409).send({error:'Revision mismatch'})
      })
      for (const action of ['trash','restore']) {
        router.post('/'+action, async (req,reply) => {
          const parsed = transition.safeParse(req.body)
          if (!parsed.success) return reply.code(400).send({error:'Invalid revision'})
          return db.setTrash(req.params.group ?? 'main',parsed.data,action==='trash') ??
            reply.code(409).send({error:'Revision mismatch'})
        })
      }
    }, {prefix})
  }
  app.post('/mcp',serveTools(db))
  app.route({method:['GET','DELETE'],url:'/mcp',handler:async (_,reply) => reply.code(405).header('Allow','POST').send()})
  return app
}
