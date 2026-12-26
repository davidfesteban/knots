import http from 'node:http'
import { writeFileSync } from 'node:fs'

const mock = http.createServer(async (req, res) => {
  function json(status, body) {
    res.writeHead(status, { 'content-type': 'application/json' })
    res.end(JSON.stringify(body))
  }
  if (req.method === 'GET' && req.url === '/v1/models') {
    return json(200, { data: [{ id: 'cold' }, { id: 'test', loaded: true }] })
  }
  const answer = { choices: [{ message: { content: 'Short version' } }] }
  if (req.url === '/redirected') return json(200, answer)
  if (req.method !== 'POST' || req.url !== '/v1/chat/completions') return json(404, {})

  let payload = ''
  for await (const part of req) payload += part
  const { model, messages } = JSON.parse(payload)
  if (model === 'redirect') {
    res.writeHead(307, { location: '/redirected' })
    return res.end()
  }
  const valid = model === 'test' && !req.headers.authorization && messages.length === 2 &&
    messages[1].content.includes('Shorten') && messages[1].content.endsWith('Test document')
  json(valid ? 200 : 400, answer)
})
mock.listen(0, '127.0.0.1', () => {
  writeFileSync(process.argv[2], String(mock.address().port))
})
