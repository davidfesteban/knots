import { spawn, execFileSync } from 'node:child_process'
import { once } from 'node:events'
import { createInterface } from 'node:readline'
import { createRequire } from 'node:module'
import assert from 'node:assert/strict'
const require = createRequire(new URL('../server/package.json', import.meta.url))
const { Client } = require('@modelcontextprotocol/sdk/client/index.js')
const { StreamableHTTPClientTransport } = require('@modelcontextprotocol/sdk/client/streamableHttp.js')
const server = spawn(process.argv[2], [], {stdio:['ignore','pipe','inherit']})
const exit = once(server,'exit')
try {
  const lines=createInterface({input:server.stdout})
  const [line]=await Promise.race([once(lines,'line'),exit.then(()=>{throw Error('Local endpoint failed to start')})])
  const {address,token}=JSON.parse(line)
  const url = new URL(address)
  const listeners=execFileSync('/usr/sbin/lsof',['-nP','-a','-p',String(server.pid),'-iTCP','-sTCP:LISTEN'],{encoding:'utf8'}).trim().split('\n')
  assert.equal(listeners.length,2)
  assert.ok(listeners[1].includes('127.0.0.1:'+url.port+' (LISTEN)'))
  assert.equal((await fetch(url)).status,401)
  const headers={authorization:'Bearer '+token}
  assert.equal((await fetch(url,{headers:{...headers,origin:'https://example.org'}})).status,403)
  const client = new Client({name:'test',version:'1.0'})
  await client.connect(new StreamableHTTPClientTransport(url,{requestInit:{headers}}))
  assert.deepEqual((await client.listTools()).tools.map(t=>t.name),['read_note','propose_edit'])
  const read=async()=>JSON.parse((await client.callTool({name:'read_note',arguments:{}})).content[0].text)
  const doc=await read()
  assert.equal(doc.markdown,'# Test\n\nLocal text')
  const propose=revision=>client.callTool({name:'propose_edit',arguments:{revision,markdown:'# Test\n\nNew text'}})
  assert.equal((await propose('stale')).isError,true)
  assert.equal((await propose(doc.revision)).isError,false)
  assert.equal((await propose(doc.revision)).isError,true)
  assert.deepEqual(await read(),doc)
  await client.close()
  assert.equal((await exit)[0],0)
  await assert.rejects(fetch(url))
  console.log('Local MCP loopback, authentication, SDK discovery, revision and proposal checks passed')
} finally {
  if (server.exitCode===null) server.kill()
}
