import { test } from 'node:test'
import assert from 'node:assert/strict'
import { FeedError, fetchDocument, fetchFeedPage, syncCrmFeed, syncDocuments, validateFeedPage, type FeedPage } from '../../supabase/functions/crm-finance-worker/feed.ts'
import { createFinanceWorker } from '../../supabase/functions/crm-finance-worker/handler.ts'

const endpoint = 'https://crmproject.supabase.co/functions/v1/mobile-finance-export'
const secret = 'k'.repeat(40)
const id = (n: number) => `b2000000-0000-0000-0000-00000000000${n}`
const document = { id: id(9), revision: 3, name: 'Sözleşme S-2026000001.pdf', contentType: 'application/pdf' }
const record = (n: number, overrides: Record<string, unknown> = {}) => ({
  seq: n, recordId: id(n), deleted: false, fullName: 'Test Müşteri', nationalId: '12345678901', phone: '905551112233',
  contractNumber: `CRM-${n}`, projectName: 'Proje', unitLabel: 'A-1', planIds: [id(8)], document, advisorId: 'auth-advisor', ...overrides,
})
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
function mockFetch(responses: Response[]) {
  const calls: { url: string; init: RequestInit }[] = []
  const impl = (async (url: string, init: RequestInit) => {
    calls.push({ url, init })
    const next = responses.shift()
    if (!next) throw new Error('unexpected request')
    return next
  }) as unknown as typeof fetch
  return { impl, calls }
}
const isFeedError = (code: string) => (error: unknown) => error instanceof FeedError && error.code === code
const rejects = async (promise: Promise<unknown>, code: string) => assert.rejects(promise, isFeedError(code))

test('Each page is requested with the last sequence and the bridge key', async () => {
  const { impl, calls } = mockFetch([json({ records: [record(1)], hasMore: true }), json({ records: [record(2)], hasMore: false })])
  await fetchFeedPage(0, endpoint, secret, impl)
  await fetchFeedPage(1, endpoint, secret, impl)
  assert.deepEqual(calls.map(call => JSON.parse(call.init.body as string)), [{ action: 'feed', after: 0 }, { action: 'feed', after: 1 }])
  assert.equal((calls[0].init.headers as Record<string, string>)['x-demirturk-bridge-key'], secret)
  assert.equal(calls[0].init.redirect, 'error')
})

test('Missing configuration never calls the CRM', async () => {
  const { impl, calls } = mockFetch([])
  await rejects(fetchFeedPage(0, 'https://evil.example/feed', secret, impl), 'crm_feed_setup_pending')
  await rejects(fetchFeedPage(0, endpoint, 'short', impl), 'crm_feed_setup_pending')
  await rejects(fetchDocument(document, 'https://evil.example/feed', secret, impl), 'crm_feed_setup_pending')
  assert.equal(calls.length, 0)
})

test('Error statuses map to fixed codes without upstream text', async () => {
  for (const [status, code] of [[401, 'crm_feed_unauthorized'], [400, 'crm_feed_rejected'], [503, 'crm_feed_unavailable'], [500, 'crm_feed_unavailable']] as const) {
    const { impl } = mockFetch([json({ error: 'secret upstream detail' }, status)])
    await assert.rejects(fetchFeedPage(0, endpoint, secret, impl), (error: unknown) =>
      error instanceof FeedError && error.code === code && error.status === status && !error.message.includes('upstream'))
  }
  const failing = (async () => { throw new TypeError('network down') }) as unknown as typeof fetch
  await rejects(fetchFeedPage(0, endpoint, secret, failing), 'crm_feed_unavailable')
  const { impl } = mockFetch([new Response('not json', { status: 200 })])
  await rejects(fetchFeedPage(0, endpoint, secret, impl), 'crm_feed_invalid')
})

test('Incomplete CRM records are valid: no T.C., contract, plan or file yet', () => {
  const bare = record(1, { nationalId: '', contractNumber: '', projectName: '', unitLabel: '', planIds: [], document: null, advisorId: '' })
  assert.deepEqual(validateFeedPage({ records: [bare, { seq: 2, recordId: id(2), deleted: true }], hasMore: false }, 0).records,
    [bare, { seq: 2, recordId: id(2), deleted: true }])
})

test('Foreign phones, passports and foreign identity numbers are valid', () => {
  const foreign = [record(1, { phone: '4915123456789', nationalId: 'C01X00T47' }), record(2, { phone: '5351234567', nationalId: '99123456789' })]
  assert.deepEqual(validateFeedPage({ records: foreign, hasMore: false }, 0).records, foreign)
})

test('The sales advisor is passed on; a CRM that does not send it yet is still accepted', () => {
  const read = (overrides: Record<string, unknown>) => {
    const [value] = validateFeedPage({ records: [record(1, overrides)], hasMore: false }, 0).records
    return value.deleted ? null : value.advisorId
  }
  assert.equal(read({}), 'auth-advisor')
  assert.equal(read({ advisorId: undefined }), '')
})

test('Every record field is validated and one bad record rejects the whole page', () => {
  const bad: Record<string, unknown>[] = [
    { recordId: 'not-a-uuid' }, { recordId: 7 }, { seq: 0 }, { seq: 1.5 }, { seq: '2' }, { deleted: undefined },
    { fullName: '' }, { fullName: '   ' }, { fullName: 'x'.repeat(201) },
    { nationalId: '1234' }, { nationalId: '1'.repeat(21) }, { nationalId: '1234567890a' }, { nationalId: 'U 1234567' }, { nationalId: 12345678901 }, { nationalId: null },
    { phone: '+905551112233' }, { phone: '05551112233' }, { phone: '' }, { phone: '904441112233' }, { phone: '1234567' }, { phone: '1'.repeat(16) },
    { contractNumber: 'x'.repeat(41) }, { contractNumber: null }, { projectName: null }, { projectName: 'x'.repeat(201) },
    { unitLabel: undefined }, { unitLabel: 'x'.repeat(121) }, { planIds: null }, { planIds: ['x'] }, { planIds: Array(51).fill(id(1)) },
    { advisorId: null }, { advisorId: 7 }, { advisorId: 'x'.repeat(101) },
    { document: undefined }, { document: { ...document, id: 'x' } }, { document: { ...document, contentType: 'text/html' } },
    { document: { ...document, name: '' } }, { document: { ...document, revision: -1 } },
  ]
  for (const override of bad) {
    assert.throws(() => validateFeedPage({ records: [record(1), record(2, override)], hasMore: false }, 0),
      isFeedError('crm_feed_invalid'), JSON.stringify(override))
  }
})

test('Page shape, size, duplicates, ordering and cursor progress are enforced', () => {
  const invalid = (value: unknown, after = 0) => assert.throws(() => validateFeedPage(value, after), isFeedError('crm_feed_invalid'))
  invalid(null); invalid([]); invalid({ records: [] }); invalid({ records: {}, hasMore: false })
  invalid({ records: Array.from({ length: 51 }, (_, i) => record(1, { seq: i + 1, recordId: `c2000000-0000-0000-0000-${String(i).padStart(12, '0')}` })), hasMore: true })
  invalid({ records: [], hasMore: true })
  invalid({ records: [record(1), record(2, { recordId: id(1) })], hasMore: false })
  invalid({ records: [record(2), record(1)], hasMore: false })
  invalid({ records: [record(1)], hasMore: false }, 1)
  const page = validateFeedPage({ records: [record(1, { extra: 'dropped' })], hasMore: false }, 0)
  assert.equal('extra' in page.records[0], false)
})

function feedHarness(pages: FeedPage[]) {
  const requested: number[] = []
  return {
    requested,
    deps: {
      cursor: async () => 0,
      page: async (after: number) => { requested.push(after); return pages.shift() ?? { records: [], hasMore: false } },
      ingest: async (_after: number, records: FeedPage['records']) => records[records.length - 1].seq,
    },
  }
}
const page = (numbers: number[], hasMore: boolean) => ({ records: numbers.map(n => record(n)), hasMore }) as FeedPage

test('hasMore pages advance the cursor until the CRM reports no more data; runs are bounded', async () => {
  const h = feedHarness([page([1, 2], true), page([3], false)])
  assert.deepEqual(await syncCrmFeed(h.deps), { pages: 2, records: 3, hasMore: false })
  assert.deepEqual(h.requested, [0, 2])
  const many = feedHarness(Array.from({ length: 9 }, (_, i) => page([i + 1], true)))
  assert.deepEqual(await syncCrmFeed({ ...many.deps, maxPages: 3 }), { pages: 3, records: 3, hasMore: true })
  assert.deepEqual(await syncCrmFeed(feedHarness([page([], false)]).deps), { pages: 1, records: 0, hasMore: false })
})

test('A failed or non-advancing ingest stops the run', async () => {
  const failing = feedHarness([page([1], true), page([2], false)])
  await assert.rejects(syncCrmFeed({ ...failing.deps, ingest: async () => { throw new Error('db') } }))
  assert.equal(failing.requested.length, 1)
  await rejects(syncCrmFeed({ ...feedHarness([page([1], true)]).deps, ingest: async () => 0 }), 'crm_feed_cursor_stuck')
})

test('A contract file is accepted only when its content matches its type', async () => {
  const get = (value: Record<string, unknown>) => fetchDocument(document, endpoint, secret, mockFetch([json(value)]).impl)
  const good = { id: document.id, revision: 4, contentType: 'application/pdf', file: btoa('%PDF-1.7 test') }
  const file = await get(good)
  assert.equal(new TextDecoder().decode(file.bytes), '%PDF-1.7 test')
  assert.equal(file.revision, 4)
  for (const bad of [{ ...good, file: btoa('<html>') }, { ...good, file: '***' }, { ...good, id: id(1) }, { ...good, contentType: 'text/html' }, { ...good, revision: '4' }])
    await rejects(get(bad), 'crm_feed_invalid')
})

test('Contract files are uploaded before they are published; one failure does not stop the others', async () => {
  const log: string[] = []
  const result = await syncDocuments({
    pending: async () => [1, 2].map(n => ({ customerId: `customer-${n}`, document: { ...document, id: id(n) } })),
    download: async wanted => {
      if (wanted.id === id(1)) throw new Error('private upstream detail')
      return { bytes: new Uint8Array(1), revision: 5, contentType: 'application/pdf' }
    },
    upload: async path => { log.push('upload ' + path) },
    publish: async args => { log.push('publish ' + args.key); return 'crm/customer-2/old.pdf' },
    remove: async path => { log.push('remove ' + path) },
  })
  assert.deepEqual(result, { stored: 1, failed: 1 })
  assert.deepEqual(log, [`upload crm/customer-2/${id(2)}-5.pdf`, `publish ${id(2)}:5`, 'remove crm/customer-2/old.pdf'])
})

test('Worker reports results without data and keeps refreshing customers when the feed or files fail', async () => {
  const secretKey = 'a'.repeat(40)
  const call = async (feed: () => Promise<any>, documents: () => Promise<any>) => {
    let syncs = 0
    const handler = createFinanceWorker({ secret: secretKey, feed, documents,
      claim: async () => [{ customer_id: 'private-id', plan_ids: [], version: 'v' }], sync: async () => { syncs++ } })
    const response = await handler(new Request('https://example.invalid', { method: 'POST', headers: { 'x-cron-key': secretKey } }))
    return { status: response.status, body: await response.json(), syncs }
  }
  const feed = { pages: 2, records: 51, hasMore: false }, documents = { stored: 1, failed: 0 }
  assert.deepEqual(await call(async () => feed, async () => documents), { status: 200, body: { feed, documents, completed: 1, failed: 0 }, syncs: 1 })
  assert.deepEqual(await call(async () => { throw new FeedError('crm_feed_unauthorized', 401) }, async () => { throw new Error('private') }),
    { status: 207, body: { feed: { error: 'crm_feed_unauthorized' }, documents: { stored: 0, failed: 1 }, completed: 1, failed: 0 }, syncs: 1 })
  let feedCalls = 0
  const handler = createFinanceWorker({ secret: secretKey, feed: async () => { feedCalls++; return feed }, claim: async () => [], sync: async () => {} })
  assert.equal((await handler(new Request('https://example.invalid', { method: 'POST' }))).status, 401)
  assert.equal(feedCalls, 0)
})
