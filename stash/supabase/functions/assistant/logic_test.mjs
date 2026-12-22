// node --experimental-strip-types --test supabase/functions/assistant/logic_test.mjs
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { askGroq, buildPrompt, pickItems, readAnswer, readTurns } from './logic.ts'

const item = (id, title, day, more = {}) => ({
  id, title, url: 'https://a.com/' + id, source: 'web', type: 'link', notes: '',
  tags: [], collection_id: 'c1', is_favorite: false, created_at: `2026-01-${day}T00:00:00Z`, ...more,
})
const items = [item('x', 'Flutter docs', '03'), item('y', 'Dosa recipe', '01'), item('z', 'News', '02')]
const collections = [{ id: 'c1', name: 'Dev' }, { id: 'c2', name: 'Food' }]
const action = { type: 'none', items: [], collection: 0, name: '' }

test('rejects malformed requests', () => {
  for (const body of [null, {}, { messages: 'x' }, { messages: [] },
    { messages: [{ role: 'system', content: 'hi' }] },
    { messages: [{ role: 'user', content: 'a' }, { role: 'assistant', content: 'b' }] }]) {
    assert.throws(() => readTurns(body), { message: 'bad_request' })
  }
})

test('puts matching items first, then the newest', () => {
  assert.deepEqual(pickItems('any recipes?', items, new Map()).map((i) => i.id), ['y', 'x', 'z'])
})

test('a full vault stays within the free token limit', () => {
  const many = Array.from({ length: 500 }, (_, i) =>
    item('i' + i, 'word '.repeat(60), '05', { notes: 'note '.repeat(80), tags: ['aaaa', 'bbbb', 'cccc'] }))
  const prompt = buildPrompt(pickItems('x', many, new Map()), collections, 500, '2026-01-05')
  assert.ok(prompt.length / 4 < 5500, `about ${prompt.length / 4} tokens`)
})

test('drops made-up items and incomplete actions', () => {
  const read = (a, list = []) =>
    readAnswer(JSON.stringify({ message: 'ok', items: list, action: { ...action, ...a } }), items, collections)
  assert.deepEqual(read({}, [1, 1, 99, 0, -1]).itemIds, ['x'])
  assert.equal(read({ type: 'delete', items: [42] }).action, null)
  assert.equal(read({ type: 'move', items: [1], collection: 9 }).action, null)
  assert.equal(read({ type: 'move', items: [2], collection: 2 }).action.collectionId, 'c2')
  assert.throws(() => readAnswer('not json', items, collections), { message: 'bad_answer' })
})

test('sends one request and hides provider errors', async () => {
  const call = (status, body) => askGroq({
    apiKey: 'k', model: 'm', turns: [{ role: 'user', content: 'dosa?' }], items, collections, today: '2026-01-05',
    fetch: async (_url, init) => {
      const sent = JSON.parse(init.body)
      assert.equal(sent.response_format.json_schema.strict, true)
      return new Response(JSON.stringify(body), { status })
    },
  })
  const good = await call(200, { choices: [{ message: { content: JSON.stringify({ message: 'Here', items: [1], action }) } }] })
  assert.deepEqual(good, { message: 'Here', itemIds: ['y'], action: null })
  console.error = () => {}
  await assert.rejects(call(429, {}), { message: 'ai_busy', status: 429 })
  await assert.rejects(call(401, { error: 'secret detail' }), { message: 'ai_key_rejected' })
})
