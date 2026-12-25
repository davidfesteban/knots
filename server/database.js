import { DatabaseSync } from 'node:sqlite'
import { randomUUID } from 'node:crypto'
import { z } from 'zod'

export const id = z.string().regex(/^[a-zA-Z0-9][a-zA-Z0-9 _.-]{0,184}\.md$/)
export const group = z.string().regex(/^[a-z0-9][a-z0-9_-]{0,47}$/).default('main')
export const fields = {
  id, content: z.string().max(512_000),
  previous: z.string().uuid().nullable().describe('null for creation, current revision for an edit')
}

function migrate(db) {
  const { user_version: version } = db.prepare('PRAGMA user_version').get()
  if (version === 1) return
  if (version !== 0) throw new Error('Unsupported Knots database version')
  db.exec('BEGIN IMMEDIATE')
  try {
    const legacy = db.prepare("SELECT 1 FROM sqlite_schema WHERE type='table' AND name='documents'").get()
    if (legacy) db.exec('ALTER TABLE documents RENAME TO documents_legacy')
    db.exec(`
      CREATE TABLE documents (
        space TEXT NOT NULL, id TEXT NOT NULL, content TEXT NOT NULL,
        revision TEXT NOT NULL, modified REAL NOT NULL, trashed INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (space,id)
      ) STRICT;
    `)
    if (legacy) db.exec(`
      INSERT INTO documents(space,id,content,revision,modified)
      SELECT 'main',id,content,revision,modified FROM documents_legacy;
      DROP TABLE documents_legacy;
    `)
    db.exec('PRAGMA user_version = 1; COMMIT')
  } catch (error) {
    db.exec('ROLLBACK')
    throw error
  }
}

export function database(path) {
  const db = new DatabaseSync(path)
  db.exec('PRAGMA journal_mode = WAL; PRAGMA synchronous = FULL;')
  try { migrate(db) } catch (error) { db.close(); throw error }
  const columns = 'id,content,revision,modified'
  const list = db.prepare(`SELECT ${columns} FROM documents WHERE space=? AND trashed=? ORDER BY modified DESC`)
  const read = db.prepare(`SELECT ${columns} FROM documents WHERE space=? AND id=? AND trashed=0`)
  const create = db.prepare(`INSERT INTO documents(space,id,content,revision,modified) VALUES (?,?,?,?,?)
    ON CONFLICT(space,id) DO NOTHING RETURNING ${columns}`)
  const update = db.prepare(`UPDATE documents SET content=?,revision=?,modified=?
    WHERE space=? AND id=? AND revision=? AND trashed=0 RETURNING ${columns}`)
  const change = db.prepare(`UPDATE documents SET trashed=?,revision=?,modified=?
    WHERE space=? AND id=? AND revision=? AND trashed<>? RETURNING ${columns}`)
  const wipe = db.prepare('DELETE FROM documents WHERE space=?')
  return {
    erase(space, expected) {
      db.exec('BEGIN IMMEDIATE')
      try {
        const entries = [0,1].flatMap(flag => list.all(space,flag).map(row =>
          [(flag ? 'trash/' : 'live/') + row.id, row.revision]))
        if (entries.length !== Object.keys(expected).length ||
            entries.some(([name,revision]) => expected[name] !== revision)) {
          db.exec('ROLLBACK')
          return false
        }
        wipe.run(space)
        db.exec('COMMIT')
        return true
      } catch (error) {
        db.exec('ROLLBACK')
        throw error
      }
    },
    close: () => db.close(),
    all: (space='main', trash=false) => list.all(space,Number(trash)),
    read: (key,space='main') => read.get(space,key),
    setTrash(space,{id,previous},trash) {
      return change.get(Number(trash),randomUUID(),Date.now()/1000,space,id,previous,Number(trash))
    },
    save({ id, content, previous, group:space='main' }) {
      const revision = randomUUID()
      const now = Date.now() / 1000
      return previous === null
        ? create.get(space,id,content,revision,now)
        : update.get(content,revision,now,space,id,previous)
    }
  }
}
