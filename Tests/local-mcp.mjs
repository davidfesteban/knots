import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { mkdtempSync, mkdirSync, symlinkSync, writeFileSync, rmSync, existsSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { resolve, join } from 'node:path'
import { randomUUID } from 'node:crypto'
import { Client } from '@modelcontextprotocol/sdk/client/index.js'
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js'

// Sign a disposable bundle to keep integration tests out of real preferences.
const root = mkdtempSync(join(tmpdir(), 'knots-'))
const domain = 'local.knots.test.' + randomUUID()
const app = join(root, 'Test Knots.app')
const client = new Client({ name: 'knots-test', version: '1' })
const preferences = (...args) => execFileSync('/usr/bin/defaults', args)
const toggle = value => preferences('write', domain, 'localMCPEnabled', '-bool', String(value))
const run = async (name, args = {}, failed = false) => {
  const result = await client.callTool({ name, arguments: args })
  assert.equal(!!result.isError, failed, result.content[0].text)
  if (!failed) return JSON.parse(result.content[0].text)
}
try {
  execFileSync('ditto', [resolve(process.argv[2]), app])
  execFileSync('plutil', ['-replace','CFBundleIdentifier','-string',domain,join(app,'Contents/Info.plist')])
  execFileSync('codesign', ['--force','--sign','-',app])
  const executable = join(app,'Contents/MacOS/Knots')
  const folders = ['Personal','Work'].map(name => {
    const path = join(root,name)
    mkdirSync(path)
    return path
  })
  const save = () => execFileSync(executable,['--fixture',...folders])
  save()
  await client.connect(new StdioClientTransport({command:executable,args:['--mcp']}))
  assert.equal((await client.listTools()).tools.length, 7)
  await run('list_groups',{},true)
  toggle(true)
  const groups = await run('list_groups')
  assert.deepEqual(groups.map(g => g.name),['Personal','Work'])
  const group = groups[1].group
  for (const [kind, markdown] of [['note', '# \n\n  '], ['list', '# \n\n'], ['board', '# \n\n## To do\n\n## Doing\n\n## Done\n\n']]) {
    await run('create_document', {group, kind, markdown}, true)
  }
  assert.deepEqual(await run('list_documents', {group}), [])
  const note = await run('create_document',{group,kind:'note',markdown:'# Hello\n\nA great start.'})
  const ref = { group, id: note.id }
  assert.equal((await run('list_documents',{group:groups[0].group})).length,0)
  assert.equal((await run('list_documents',{group,query:'great'}))[0].id,note.id)
  const markdown = '# New\n\nUpdated.'
  const update = { ...ref, revision:note.revision, markdown }
  const changed = await run('update_document',update)
  await run('update_document',update,true)
  assert.equal((await run('read_document',ref)).markdown,markdown)
  await run('delete_document',{...ref,revision:note.revision},true)
  const current = {...ref,revision:changed.revision}
  await run('delete_document',current)
  assert.equal((await run('list_documents',{group})).length,0)
  assert.equal((await run('list_documents',{group,trash:true}))[0].id,note.id)
  await run('restore_document',current)
  assert.ok(existsSync(join(root,'Work',note.id)))
  await run('create_document',{group,kind:'list',markdown:'# Tasks\n\n- [ ] Write\n'})
  await run('create_document',{group,kind:'board',markdown:'# Tasks\n\n## Today\n- Write\n'})
  await run('create_document',{group,kind:'board',markdown:'bad format'},true)
  writeFileSync(join(root,'outside.md'),'outside')
  symlinkSync(join(root,'outside.md'),join(root,'Work','link.md'))
  for (const id of ['../outside.md','link.md','.hidden.md','../Work/'+note.id]) {
    await run('read_document',{group,id},true)
  }
  folders.pop()
  save()
  assert.equal((await run('list_groups')).length,1)
  await run('read_document',ref,true)
  toggle(false)
  await run('list_groups',{},true)
  await run('create_document',{group:groups[0].group,kind:'note',markdown},true)
  console.log('Packaged Mac MCP passed: folders, search, CRUD, conflicts, Trash, symlinks, disconnect and revocation')
} finally {
  await client.close()
  try { preferences('delete',domain) } catch {}
  rmSync(root,{recursive:true,force:true})
}
