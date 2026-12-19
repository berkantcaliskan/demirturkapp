import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createReceiptHandler, receiptRpcError, ReceiptError, type DecideArgs, type ReceiptDependencies } from '../../supabase/functions/crm-receipts/handler.ts'

const secret = 's'.repeat(40)
const id = 'd1000000-0000-0000-0000-00000000000A'
const request = (body: unknown, key: string | null = secret, contentType = 'application/json', method = 'POST') =>
  new Request('https://example.invalid', {
    method, headers: { ...(key === null ? {} : { 'x-demirturk-bridge-key': key }), 'Content-Type': contentType },
    body: method === 'GET' ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
  })
function setup(overrides: Partial<ReceiptDependencies> = {}) {
  const calls: string[] = [], decisions: DecideArgs[] = []
  const deps: ReceiptDependencies = {
    secret,
    list: async () => { calls.push('list'); return { records: [{ id }], hasMore: false } },
    receipt: async receiptId => { calls.push('receipt:' + receiptId); return { path: 'customer/r.pdf', contentType: 'application/pdf' } },
    sign: async path => { calls.push('sign:' + path); return 'https://signed.example/r.pdf?token=t' },
    decide: async args => { decisions.push(args); return args.decision },
    ...overrides,
  }
  return { handler: createReceiptHandler(deps), calls, decisions }
}
const json = async (response: Response) => ({ status: response.status, body: await response.json() })

test('Only the bridge key authorises access, before any data is read', async () => {
  const { handler, calls } = setup()
  for (const key of [null, '', 'wrong', secret + 'x']) assert.equal((await handler(request({ action: 'list' }, key))).status, 401)
  assert.equal((await handler(request({ action: 'list' }, secret, 'application/json', 'GET'))).status, 405)
  const short = createReceiptHandler({ secret: 'short', list: async () => ({ records: [], hasMore: false }),
    receipt: async () => null, sign: async () => '', decide: async () => 'approved' })
  assert.deepEqual(await json(await short(request({ action: 'list' }, 'short'))), { status: 503, body: { error: 'receipts_not_configured' } })
  assert.equal(calls.length, 0)
})

test('Requests must be small JSON objects with known fields', async () => {
  const { handler, calls } = setup()
  assert.equal((await handler(request({ action: 'list' }, secret, 'text/plain'))).status, 415)
  assert.equal((await handler(request('{not json'))).status, 400)
  assert.equal((await handler(request([]))).status, 400)
  assert.equal((await handler(request({ action: 'export' }))).status, 400)
  assert.equal((await handler(request({ action: 'list', extra: 1 }))).status, 400)
  assert.deepEqual(await json(await handler(request({ action: 'list', pad: 'x'.repeat(5000) }))), { status: 413, body: { error: 'request_too_large' } })
  assert.equal(calls.length, 0)
})

test('list returns the RPC page unchanged', async () => {
  const { handler } = setup()
  assert.deepEqual(await json(await handler(request({ action: 'list' }))), { status: 200, body: { records: [{ id }], hasMore: false } })
})

test('receipt signs only eligible submissions and returns 404 otherwise', async () => {
  const { handler, calls } = setup()
  assert.deepEqual(await json(await handler(request({ action: 'receipt', id }))),
    { status: 200, body: { url: 'https://signed.example/r.pdf?token=t', contentType: 'application/pdf' } })
  assert.deepEqual(calls, ['receipt:' + id.toLowerCase(), 'sign:customer/r.pdf'])
  const missing = setup({ receipt: async () => null })
  assert.deepEqual(await json(await missing.handler(request({ action: 'receipt', id }))), { status: 404, body: { error: 'not_found' } })
  assert.equal(missing.calls.some(call => call.startsWith('sign')), false)
  assert.equal((await handler(request({ action: 'receipt', id: 'nope' }))).status, 400)
  assert.equal((await handler(request({ action: 'receipt' }))).status, 400)
})

test('decide validates each decision and passes trimmed values', async () => {
  const { handler, decisions } = setup()
  assert.deepEqual(await json(await handler(request({ action: 'decide', id, decision: 'approved', crmCollectionId: ' COL-1 ', reviewer: ' Ayşe Muhasebe ' }))),
    { status: 200, body: { status: 'approved' } })
  assert.deepEqual(decisions[0], { id: id.toLowerCase(), decision: 'approved', reason: null, crmCollectionId: 'COL-1', reviewer: 'Ayşe Muhasebe' })
  assert.deepEqual(await json(await handler(request({ action: 'decide', id, decision: 'rejected', reason: 'Okunmuyor', reviewer: 'Ayşe' }))),
    { status: 200, body: { status: 'rejected' } })
  assert.deepEqual(decisions[1], { id: id.toLowerCase(), decision: 'rejected', reason: 'Okunmuyor', crmCollectionId: null, reviewer: 'Ayşe' })
  const invalid = [
    { decision: 'paid', crmCollectionId: 'C', reviewer: 'A' },
    { decision: 'approved', reviewer: 'A' },
    { decision: 'approved', crmCollectionId: '   ', reviewer: 'A' },
    { decision: 'approved', crmCollectionId: 'x'.repeat(101), reviewer: 'A' },
    { decision: 'approved', crmCollectionId: 'C' },
    { decision: 'approved', crmCollectionId: 'C', reviewer: 'x'.repeat(121) },
    { decision: 'approved', crmCollectionId: 'C', reviewer: 'A', reason: 5 },
    { decision: 'rejected', reviewer: 'A' },
    { decision: 'rejected', reason: '', reviewer: 'A' },
    { decision: 'rejected', reason: 'x'.repeat(301), reviewer: 'A' },
    { decision: 'rejected', reason: 'R', reviewer: 'A', crmCollectionId: 7 },
  ]
  for (const body of invalid) assert.equal((await handler(request({ action: 'decide', id, ...body }))).status, 400, JSON.stringify(body))
  assert.equal(decisions.length, 2)
})

test('RPC errors map to fixed codes without database text', async () => {
  assert.deepEqual([receiptRpcError('P0002'), receiptRpcError('55000'), receiptRpcError('22023'), receiptRpcError('XX000')].map(e => [e.code, e.status]),
    [['not_found', 404], ['already_decided', 409], ['invalid_request', 400], ['receipts_unavailable', 503]])
  const conflict = setup({ decide: async () => { throw receiptRpcError('55000') } })
  assert.deepEqual(await json(await conflict.handler(request({ action: 'decide', id, decision: 'rejected', reason: 'R', reviewer: 'A' }))),
    { status: 409, body: { error: 'already_decided' } })
  const broken = setup({ list: async () => { throw new Error('relation "secret_table" does not exist') } })
  assert.deepEqual(await json(await broken.handler(request({ action: 'list' }))), { status: 503, body: { error: 'receipts_unavailable' } })
  const signing = setup({ sign: async () => { throw new ReceiptError('receipts_unavailable') } })
  assert.equal((await signing.handler(request({ action: 'receipt', id }))).status, 503)
})
