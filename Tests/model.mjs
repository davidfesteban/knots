import http from 'node:http'
import { writeFileSync } from 'node:fs'

const mock = http.createServer(async (req,res) => {
  let payload = ''
  for await (const part of req) payload += part
  const { model, messages } = JSON.parse(payload)
  const valid = req.method === 'POST' && req.url === '/v1/chat/completions' &&
    model === 'test' && !req.headers.authorization && messages.length === 2 &&
    messages[1].content.includes('Shorten') && messages[1].content.endsWith('Test document')
  res.writeHead(valid ? 200 : 400, {'content-type':'application/json'})
  res.end(JSON.stringify({choices:[{message:{content:'Short version'}}]}))
})
mock.listen(0,'127.0.0.1',() => {
  writeFileSync(process.argv[2], 'http://127.0.0.1:'+mock.address().port+'/v1')
})
