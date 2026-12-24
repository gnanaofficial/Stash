// Sets up Stash in your Supabase project. For the owner only.
//   node supabase/setup.mjs                      creates the tables
//   node supabase/setup.mjs admins a@x.com ...   makes exactly these accounts admins
//   node supabase/setup.mjs code                 sets the secret admin code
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
const STEPS = [
  { file: '20261222120000_init.sql', closed: ['collections', 'resources', 'ai_usage'], readable: [] },
  {
    file: '20261223120000_admins.sql',
    closed: ['admins', 'admin_changes', 'admin_approvals'],
    readable: ['app_settings', 'featured_places'],
  },
  {
    file: '20261224120000_shared.sql',
    closed: ['shared_collections', 'shared_members', 'shared_items', 'shared_votes'],
    readable: [],
  },
]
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

/** Creates what is missing, all or nothing per step, then checks the access rules. */
export async function setUp(query, readSql) {
  const created = []
  for (const step of STEPS) {
    const tables = [...step.closed, ...step.readable]
    const names = tables.map((t) => `'${t}'`).join(', ')
    const existing = await query(
      `select relname from pg_class where relnamespace = 'public'::regnamespace
       and relkind = 'r' and relname in (${names})`,
    )
    if (existing.rows.length === tables.length) continue
    if (existing.rows.length > 0) {
      throw new Error(
        `This project already has: ${existing.rows.map((r) => r.relname).join(', ')}. ` +
          'Nothing was changed, so your data is safe.',
      )
    }
    await query('begin')
    try {
      await query(readSql(step.file))
      const check = await query(
        `select c.relname, c.relrowsecurity as protected,
                has_table_privilege('anon', c.oid, 'select') as reads,
                has_table_privilege('anon', c.oid, 'insert, update, delete') as writes
         from pg_class c where c.relnamespace = 'public'::regnamespace
         and c.relkind = 'r' and c.relname in (${names})`,
      )
      const wrong = check.rows.some(
        (r) => !r.protected || r.writes || (r.reads && !step.readable.includes(r.relname)),
      )
      if (check.rows.length !== tables.length || wrong) {
        throw new Error('The access rules did not apply correctly.')
      }
      await query('commit')
    } catch (error) {
      await query('rollback')
      throw error
    }
    created.push(step.file)
  }
  if (created.length > 0) await query(`notify pgrst, 'reload schema'`)
  return created
}

/** Makes exactly these accounts admins. Changes nothing if one has no account. */
export async function setAdmins(query, emails) {
  const wanted = [...new Set(emails.map((e) => e.trim().toLowerCase()).filter(Boolean))]
  if (wanted.length === 0) throw new Error('Name at least one email.')
  const found = await query(
    'select id, email from auth.users where lower(email) = any($1::text[])', [wanted])
  const missing = wanted.filter((e) => !found.rows.some((r) => r.email.toLowerCase() === e))
  if (missing.length > 0) {
    throw new Error(`No Stash account yet for: ${missing.join(', ')}. ` +
      'They must sign up in the app first. Nothing was changed.')
  }
  await query('begin')
  try {
    await query('delete from public.admins where user_id <> all($1::uuid[])',
      [found.rows.map((r) => r.id)])
    for (const r of found.rows) {
      await query(
        `insert into public.admins (user_id, name) values ($1, $2)
         on conflict (user_id) do update set name = excluded.name`, [r.id, r.email])
    }
    await query('commit')
  } catch (error) {
    await query('rollback')
    throw error
  }
  return wanted
}

/** Stores only a scrambled form of the code, which cannot be read back. */
export async function setCode(query, code) {
  if (code.length < 8) throw new Error('Use at least 8 characters.')
  await query(
    `insert into private.admin_code (hash)
     values (extensions.crypt($1, extensions.gen_salt('bf', 10)))
     on conflict (only_row) do update set hash = excluded.hash`, [code])
  await query('delete from private.code_attempts')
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
  const [command, ...rest] = process.argv.slice(2)
  if (command && !['admins', 'code'].includes(command)) {
    console.error('Use it with nothing, with: admins a@x.com b@y.com, or with: code')
    process.exitCode = 1
    return
  }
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
    const query = (text, values) => client.query(text, values)
    const created = await setUp(query, (file) =>
      readFileSync(join(here, 'migrations', file), 'utf8'))
    if (created.length > 0) console.log('The tables are ready.')
    if (command === 'admins') {
      const admins = await setAdmins(query, rest)
      console.log(`Done. Admins are now: ${admins.join(', ')}`)
      if (admins.length === 1) console.log('With one admin, every change needs the secret code.')
    } else if (command === 'code') {
      const code = await ask('New admin code, at least 8 characters (hidden): ')
      if (code !== (await ask('Type it again: '))) throw new Error('The two codes are not the same.')
      await setCode(query, code)
      console.log('Done. The new code works now.')
    } else {
      console.log(created.length > 0 ? 'Done.' : 'Everything was already there. Nothing was changed.')
    }
  } catch (error) {
    console.error(`\nStopped: ${explain(error, host)}`)
    process.exitCode = 1
  } finally {
    await client?.end().catch(() => {})
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main()
