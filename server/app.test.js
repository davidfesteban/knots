import test from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { randomUUID } from 'node:crypto'
import { Client } from '@modelcontextprotocol/sdk/client/index.js'
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js'
import { application } from './app.js'

const token = randomUUID()
const headers = {authorization:'Bearer ' + token}
const doc = { id:'trip.board.md',content:'# Trip\n\n## To do\n- Plan\n',previous:null }

test('authentication, origin checks and validation', async t => {
  assert.throws(() => application({token:'weak',path:':memory:'}))
  const app = application({token,path:':memory:'})
  t.after(() => app.close())
  for (const url of ['/documents','/mcp']) {
    assert.equal((await app.inject({url})).statusCode,401)
    assert.equal((await app.inject({url,headers:{...headers,origin:'https://example.org'}})).statusCode,403)
  }
  for (const payload of [{...doc,id:'../trip.md'},{id:'test.md',content:'hi'}]) {
    assert.equal((await app.inject({url:'/documents',method:'PUT',headers,payload})).statusCode,400)
  }
})

test('two writers, restart and a real MCP client share one consistent library', async t => {
  const dir = mkdtempSync(join(tmpdir(),'knots-'))
  const path = join(dir,'test.sqlite')
  let app = application({token,path})
  t.after(async () => { await app.close(); rmSync(dir,{recursive:true}) })
  const put = payload => app.inject({url:'/documents',method:'PUT',headers,payload})
  const first = (await put(doc)).json()
  assert.equal(first.content,doc.content)
  assert.equal((await put(doc)).statusCode,409)
  const writes = await Promise.all(['One','Two'].map(title => put({...doc,previous:first.revision,content:'# '+title+'\n\n## Ready\n- Buy fruit\n'})))
  assert.deepEqual(writes.map(r=>r.statusCode).sort(),[200,409])
  await app.close()
  app = application({token,path})
  const base = await app.listen({host:'127.0.0.1',port:0})
  const client = new Client({name:'knots-test',version:'1'})
  await client.connect(new StreamableHTTPClientTransport(new URL(base+'/mcp'),{requestInit:{headers}}))
  try {
    assert.equal((await client.listTools()).tools.length,3)
    const call = (name,args) => client.callTool({name,arguments:args})
    const data = async (name,args) => JSON.parse((await call(name,args)).content[0].text)
    assert.equal((await data('search_documents',{query:'FRUIT'})).total,1)
    const copy = await data('save_document',{...doc,group:'ideas',content:'apricot'})
    assert.ok(copy.revision)
    assert.equal((await data('read_document',{id:doc.id,group:'ideas'})).content,'apricot')
    assert.equal((await data('search_documents',{query:'apricot'})).total,0)
    const current = await data('read_document',{id:doc.id})
    assert.equal((await call('save_document',{...doc,previous:first.revision})).isError,true)
    const saved = await data('save_document',{...doc,previous:current.revision})
    const list = await (await fetch(base+'/documents',{headers})).json()
    assert.equal(list[0].revision,saved.revision)
    assert.equal(list[0].content,doc.content)
  } finally {await client.close()}
})

test('legacy migration, isolated groups and reversible trash', async t => {
  const {DatabaseSync} = await import('node:sqlite')
  const dir = mkdtempSync(join(tmpdir(),'knots-upgrade-'))
  const path = join(dir,'old.sqlite')
  const old = new DatabaseSync(path)
  old.exec('CREATE TABLE documents (id TEXT PRIMARY KEY, content TEXT, revision TEXT, modified REAL) STRICT')
  const previous = randomUUID()
  old.prepare('INSERT INTO documents VALUES (?,?,?,?)').run(doc.id,doc.content,previous,1)
  old.close()
  const app = application({token,path})
  t.after(async () => {await app.close();rmSync(dir,{recursive:true})})
  const request = (url,method='GET',payload) => app.inject({url,method,payload,headers})
  const get = async url => (await request(url)).json()
  assert.equal((await get('/groups/main/documents'))[0].revision,previous)
  assert.equal((await request('/groups/Bad/documents')).statusCode,400)
  const work = '/groups/work/'
  const other = (await request(work+'documents','PUT',{...doc,content:'Private'})).json()
  assert.equal((await request(work+'trash','POST',{id:doc.id,previous})).statusCode,409)
  const entry = (await request(work+'trash','POST',{id:doc.id,previous:other.revision})).json()
  assert.deepEqual(await get(work+'documents'),[])
  assert.equal((await get('/documents'))[0].content,doc.content)
  assert.equal((await get(work+'trash'))[0].revision,entry.revision)
  assert.equal((await request(work+'documents','PUT',doc)).statusCode,409)
  assert.equal((await request(work+'restore','POST',{id:doc.id,previous:entry.revision})).statusCode,200)
  assert.equal((await get(work+'documents'))[0].content,'Private')
  assert.deepEqual(await get(work+'trash'),[])
  assert.equal((await request(work+'documents','DELETE',{revisions:{}})).statusCode,409)
  const restored = (await get(work+'documents'))[0]
  const revisions = {['live/'+doc.id]:restored.revision}
  assert.equal((await request(work+'documents','DELETE',{revisions})).statusCode,200)
  assert.deepEqual(await get(work+'documents'),[])
  assert.equal((await get('/documents'))[0].revision,previous)
})
