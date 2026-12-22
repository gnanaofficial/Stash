// Creates the Stash tables in your Supabase project.
//   node supabase/setup.mjs
// Asks for the connection string. Nothing you type is shown, saved or logged.
import { execSync } from 'node:child_process'
import { existsSync, mkdirSync, readFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { createInterface } from 'node:readline'
import { Writable } from 'node:stream'
import { fileURLToPath, pathToFileURL } from 'node:url'

const here = fileURLToPath(new URL('.', import.meta.url))
const TABLES = ['collections', 'resources', 'ai_usage']
const CA = 'https://supabase-downloads.s3-ap-southeast-1.amazonaws.com/prod/ssl/prod-ca-2021.crt'

/** Checks the string and returns connection settings, or throws a clear message. */
export function readConnection(text, projectRef, password) {
  // Not parsed with URL: passwords often hold characters that break it.
  const match = text
    .trim()
    .replace(/^["']|["']$/g, '')
    .match(/^postgres(?:ql)?:\/\/([^:@/]+)(?::(.*))?@([^:@/]+)(?::(\d+))?\/([^?\s]+)/)
  if (!match) {
    throw new Error('That is not a connection string. It starts with postgresql://')
  }
  const [, user, inline = '', host, port = '5432', database] = match
  if (!`${user}@${host}`.includes(projectRef)) {
    throw new Error(`That string is for a different project. Expected ${projectRef}.`)
  }
  const missing = !inline || /^\[.*\]$/.test(inline)
  let secret = password
  if (!secret && !missing) {
    try {
      secret = decodeURIComponent(inline)
    } catch {
      secret = inline
    }
  }
  return { user, host, port: Number(port), database, password: secret, needsPassword: !secret }
}

/** Creates the tables once, all or nothing, then checks the access rules. */
export async function setUp(query, sql) {
  const existing = await query(
    `select relname from pg_class where relnamespace = 'public'::regnamespace
     and relkind = 'r' and relname in ('collections', 'resources', 'ai_usage')`,
  )
  if (existing.rows.length === TABLES.length) return 'already'
  if (existing.rows.length > 0) {
    throw new Error(
      `This project already has: ${existing.rows.map((r) => r.relname).join(', ')}. ` +
        'Nothing was changed, so your data is safe.',
    )
  }
  await query('begin')
  try {
    await query(sql)
    const check = await query(
      `select c.relname, c.relrowsecurity as protected,
              has_table_privilege('anon', c.oid, 'select, insert, update, delete') as open
       from pg_class c where c.relnamespace = 'public'::regnamespace
       and c.relkind = 'r' and c.relname in ('collections', 'resources', 'ai_usage')`,
    )
    if (check.rows.length !== TABLES.length || check.rows.some((r) => !r.protected || r.open)) {
      throw new Error('The access rules did not apply correctly.')
    }
    await query('commit')
  } catch (error) {
    await query('rollback')
    throw error
  }
  await query(`notify pgrst, 'reload schema'`)
  return 'created'
}

function ask(question) {
  return new Promise((resolve) => {
    process.stdout.write(question)
    const silent = new Writable({ write: (_chunk, _encoding, done) => done() })
    const input = createInterface({ input: process.stdin, output: silent, terminal: process.stdin.isTTY })
    input.question('', (answer) => {
      input.close()
      process.stdout.write('\n')
      resolve(answer)
    })
    input.on('SIGINT', () => process.exit(1))
  })
}

async function loadPg() {
  // Kept out of the app folder; Stash itself does not need it.
  const dir = join(tmpdir(), 'stash-setup')
  if (!existsSync(join(dir, 'node_modules', 'pg'))) {
    console.log('Getting ready (first time only)...')
    mkdirSync(dir, { recursive: true })
    execSync('npm install --no-save --ignore-scripts --silent --prefix . pg@8.23.1', {
      cwd: dir,
      stdio: 'inherit',
    })
  }
  return createRequire(join(dir, 'x.js'))('pg')
}

function explain(error, host) {
  if (['ENOTFOUND', 'ENETUNREACH', 'EHOSTUNREACH', 'ETIMEDOUT', 'ECONNREFUSED'].includes(error.code) ||
      /timeout/i.test(error.message)) {
    return host.startsWith('db.')
      ? 'Your internet cannot reach the direct address. In Supabase click Connect and copy the "Session pooler" string instead.'
      : 'Could not reach the database. Check your internet and try again.'
  }
  if (error.code === '28P01' || /password authentication|SASL/i.test(error.message)) {
    return 'Wrong database password. You can reset it in Supabase under Database > Settings.'
  }
  return error.message
}

async function main() {
  const { SUPABASE_URL } = JSON.parse(readFileSync(join(here, '..', 'env.json'), 'utf8'))
  const ref = new URL(SUPABASE_URL).hostname.split('.')[0]
  console.log(`Setting up Stash in project ${ref}`)
  console.log('In Supabase click Connect, choose "Session pooler" and copy the string.')

  let host = ''
  let client
  try {
    const text = await ask('Paste it here (it stays hidden), then press Enter: ')
    let settings = readConnection(text, ref)
    if (settings.needsPassword) {
      settings = readConnection(text, ref, await ask('Database password (hidden): '))
      if (settings.needsPassword) throw new Error('A password is needed.')
    }
    host = settings.host
    const { Client } = await loadPg()
    const ca = await (await fetch(CA)).text()
    const { needsPassword: _, ...connection } = settings
    client = new Client({ ...connection, ssl: { ca }, connectionTimeoutMillis: 15000 })
    await client.connect()
    const sql = readFileSync(join(here, 'migrations', '20261222120000_init.sql'), 'utf8')
    const result = await setUp((q) => client.query(q), sql)
    console.log(
      result === 'already'
        ? 'The tables are already there. Nothing was changed.'
        : 'Done. The tables are ready and only their owners can read them.',
    )
  } catch (error) {
    console.error(`\nStopped: ${explain(error, host)}`)
    process.exitCode = 1
  } finally {
    await client?.end().catch(() => {})
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main()
