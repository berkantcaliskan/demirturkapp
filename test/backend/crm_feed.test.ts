import { test } from 'node:test'
import assert from 'node:assert/strict'
import { FeedError, fetchFeedPage, syncCrmFeed, validateFeedPage, type FeedCursor, type FeedPage } from '../../supabase/functions/crm-finance-worker/feed.ts'
import { createFinanceWorker } from '../../supabase/functions/crm-finance-worker/handler.ts'

const endpoint = 'https://crmproject.supabase.co/functions/v1/mobile-finance-export'
const secret = 'k'.repeat(40)
const plan = (n: number) => `b2000000-0000-0000-0000-00000000000${n}`
const record = (n: number, overrides: Record<string, unknown> = {}) => ({
  planId: plan(n), revision: 1, updatedAt: `2026-12-08T10:00:0${n}.123456Z`, fullName: 'Test Müşteri', nationalId: '12345678901',
  phone: '905551112233', contractNumber: `CRM-${n}`, leadId: `lead-${n}`, projectName: 'Proje', unitLabel: 'A-1', ...overrides,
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
const rejects = async (promise: Promise<unknown>, code: string) =>
  assert.rejects(promise, (error: unknown) => error instanceof FeedError && error.code === code)

test('First page sends only the action; later pages send the exact cursor and the bridge key', async () => {
  const { impl, calls } = mockFetch([json({ records: [record(1)], hasMore: true }), json({ records: [record(2)], hasMore: false })])
  await fetchFeedPage(null, endpoint, secret, impl)
  const cursor = { afterTs: '2026-12-08T10:00:01.123456Z', afterId: plan(1) }
  await fetchFeedPage(cursor, endpoint, secret, impl)
  assert.deepEqual(JSON.parse(calls[0].init.body as string), { action: 'feed' })
  assert.deepEqual(JSON.parse(calls[1].init.body as string), { action: 'feed', ...cursor })
  assert.equal((calls[0].init.headers as Record<string, string>)['x-demirturk-bridge-key'], secret)
  assert.equal(calls[0].init.redirect, 'error')
})

test('Missing configuration never calls the CRM', async () => {
  const { impl, calls } = mockFetch([])
  await rejects(fetchFeedPage(null, 'https://evil.example/feed', secret, impl), 'crm_feed_setup_pending')
  await rejects(fetchFeedPage(null, endpoint, 'short', impl), 'crm_feed_setup_pending')
  assert.equal(calls.length, 0)
})

test('Error statuses map to fixed codes without upstream text', async () => {
  for (const [status, code] of [[401, 'crm_feed_unauthorized'], [400, 'crm_feed_rejected'], [503, 'crm_feed_unavailable'], [500, 'crm_feed_unavailable']] as const) {
    const { impl } = mockFetch([json({ error: 'secret upstream detail' }, status)])
    await assert.rejects(fetchFeedPage(null, endpoint, secret, impl), (error: unknown) =>
      error instanceof FeedError && error.code === code && error.status === status && !error.message.includes('upstream'))
  }
  const failing = (async () => { throw new TypeError('network down') }) as unknown as typeof fetch
  await rejects(fetchFeedPage(null, endpoint, secret, failing), 'crm_feed_unavailable')
  const { impl } = mockFetch([new Response('not json', { status: 200 })])
  await rejects(fetchFeedPage(null, endpoint, secret, impl), 'crm_feed_invalid')
})

test('Every record field is validated and one bad record rejects the whole page', () => {
  assert.equal(validateFeedPage({ records: [record(1), record(2)], hasMore: false }, null).records.length, 2)
  const bad: Record<string, unknown>[] = [
    { planId: 'not-a-uuid' }, { planId: 7 }, { revision: -1 }, { revision: 1.5 }, { revision: '1' },
    { updatedAt: 'yesterday' }, { updatedAt: '2026-12-08' }, { updatedAt: undefined },
    { fullName: '' }, { fullName: '   ' }, { fullName: 'x'.repeat(201) },
    { nationalId: '123456789' }, { nationalId: '123456789012' }, { nationalId: '1234567890a' }, { nationalId: 12345678901 },
    { phone: '+905551112233' }, { phone: '05551112233' }, { phone: '905551112' }, { phone: '904441112233' },
    { contractNumber: '' }, { contractNumber: 'x'.repeat(41) }, { contractNumber: null },
    { leadId: 5 }, { leadId: 'x'.repeat(101) }, { projectName: null }, { projectName: 'x'.repeat(201) },
    { unitLabel: undefined }, { unitLabel: 'x'.repeat(121) },
  ]
  for (const override of bad) {
    assert.throws(() => validateFeedPage({ records: [record(1), record(2, override)], hasMore: false }, null),
      (error: unknown) => error instanceof FeedError && error.code === 'crm_feed_invalid', JSON.stringify(override))
  }
})

test('Page shape, size, duplicates, ordering and cursor progress are enforced', () => {
  const invalid = (value: unknown, cursor: FeedCursor = null) =>
    assert.throws(() => validateFeedPage(value, cursor), (error: unknown) => error instanceof FeedError && error.code === 'crm_feed_invalid')
  invalid(null); invalid([]); invalid({ records: [] }); invalid({ records: {}, hasMore: false })
  invalid({ records: Array.from({ length: 51 }, (_, i) => record(1, { planId: `c2000000-0000-0000-0000-${String(i).padStart(12, '0')}` })), hasMore: true })
  invalid({ records: [], hasMore: true })
  invalid({ records: [record(1), record(1)], hasMore: false })
  invalid({ records: [record(2), record(1)], hasMore: false })
  invalid({ records: [record(1)], hasMore: false }, { afterTs: '2026-12-09T00:00:00Z', afterId: plan(9) })
  invalid({ records: [record(1)], hasMore: false }, { afterTs: record(1).updatedAt, afterId: plan(1) })
  const page = validateFeedPage({ records: [record(1, { extra: 'dropped' })], hasMore: false }, null)
  assert.equal('extra' in page.records[0], false)
  assert.deepEqual(validateFeedPage({ records: [], hasMore: false }, null), { records: [], hasMore: false })
})

function feedHarness(pages: FeedPage[]) {
  const requested: FeedCursor[] = [], ingested: { cursor: FeedCursor; count: number }[] = []
  return {
    requested, ingested,
    deps: {
      cursor: async () => null as FeedCursor,
      page: async (cursor: FeedCursor) => { requested.push(cursor); return pages.shift() ?? { records: [], hasMore: false } },
      ingest: async (cursor: FeedCursor, records: FeedPage['records']) => {
        ingested.push({ cursor, count: records.length })
        const last = records[records.length - 1]
        return { afterTs: last.updatedAt, afterId: last.planId }
      },
    },
  }
}

test('hasMore pages advance the cursor until the CRM reports no more data', async () => {
  const h = feedHarness([{ records: [record(1), record(2)], hasMore: true }, { records: [record(3)], hasMore: false }])
  assert.deepEqual(await syncCrmFeed(h.deps), { pages: 2, records: 3, hasMore: false })
  assert.deepEqual(h.requested, [null, { afterTs: record(2).updatedAt, afterId: plan(2) }])
  assert.deepEqual(h.ingested.map(i => i.cursor), h.requested)
})

test('Each run reads a bounded number of pages and an empty page ingests nothing', async () => {
  const many = feedHarness(Array.from({ length: 9 }, (_, i) => ({ records: [record(1, { planId: plan(i), updatedAt: `2026-12-08T10:00:0${i}Z` })], hasMore: true })))
  assert.deepEqual(await syncCrmFeed({ ...many.deps, maxPages: 3 }), { pages: 3, records: 3, hasMore: true })
  const empty = feedHarness([{ records: [], hasMore: false }])
  assert.deepEqual(await syncCrmFeed(empty.deps), { pages: 1, records: 0, hasMore: false })
  assert.equal(empty.ingested.length, 0)
})

test('A failed or non-advancing ingest stops the run', async () => {
  const failing = feedHarness([{ records: [record(1)], hasMore: true }, { records: [record(2)], hasMore: false }])
  await assert.rejects(syncCrmFeed({ ...failing.deps, ingest: async () => { throw new Error('db') } }))
  assert.equal(failing.requested.length, 1)
  const stuck = feedHarness([{ records: [record(1)], hasMore: true }])
  const cursor = { afterTs: 'x', afterId: plan(1) }
  await rejects(syncCrmFeed({ ...stuck.deps, cursor: async () => cursor, ingest: async () => cursor }), 'crm_feed_cursor_stuck')
})

test('Worker reports feed results without data and still refreshes linked customers when the feed fails', async () => {
  const secretKey = 'a'.repeat(40)
  const call = (feed: () => Promise<any>) => {
    let syncs = 0
    const handler = createFinanceWorker({ secret: secretKey, feed,
      claim: async () => [{ customer_id: 'private-id', plan_ids: [], version: 'v' }], sync: async () => { syncs++ } })
    return handler(new Request('https://example.invalid', { method: 'POST', headers: { 'x-cron-key': secretKey } }))
      .then(async response => ({ status: response.status, body: await response.json(), syncs }))
  }
  assert.deepEqual(await call(async () => ({ pages: 2, records: 51, hasMore: false })),
    { status: 200, body: { feed: { pages: 2, records: 51, hasMore: false }, completed: 1, failed: 0 }, syncs: 1 })
  assert.deepEqual(await call(async () => { throw new FeedError('crm_feed_unauthorized', 401) }),
    { status: 207, body: { feed: { error: 'crm_feed_unauthorized' }, completed: 1, failed: 0 }, syncs: 1 })
  const leaked = await call(async () => { throw new Error('private-upstream-detail') })
  assert.deepEqual(leaked.body.feed, { error: 'crm_feed_failed' })
  let feedCalls = 0
  const handler = createFinanceWorker({ secret: secretKey, feed: async () => { feedCalls++; return { pages: 0, records: 0, hasMore: false } },
    claim: async () => [], sync: async () => {} })
  assert.equal((await handler(new Request('https://example.invalid', { method: 'POST' }))).status, 401)
  assert.equal(feedCalls, 0)
})
