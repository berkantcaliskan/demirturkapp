// CRM customer feed client: pulls plans saved in e-Demirtürk so the customer can be
// transferred to Mobil. Pure apart from the injected fetch; every record is validated
// and one invalid record rejects the whole page (the cursor then stays where it was).
import { boundedJson } from '../crm-finance/handler.ts'
import { crmExportEndpoint } from '../crm-finance/source.ts'

export type FeedCursor = { afterTs: string; afterId: string } | null
export type FeedRecord = {
  planId: string; revision: number; updatedAt: string; fullName: string; nationalId: string; phone: string;
  contractNumber: string; leadId: string; projectName: string; unitLabel: string;
}
export type FeedPage = { records: FeedRecord[]; hasMore: boolean }
export type FeedSummary = { pages: number; records: number; hasMore: boolean }

export class FeedError extends Error {
  code: string;
  status: number;
  constructor(code: string, status = 503) { super(code); this.code = code; this.status = status }
}

export const FEED_PAGE_LIMIT = 50
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
// Kept in step with portal_private.crm_feed_record_valid in the database.
const isoTimestamp = /^\d{4}-\d{2}-\d{2}T[\d:.]+(Z|[+-]\d{2}:?\d{2})$/
const invalid = () => new FeedError('crm_feed_invalid')
const text = (value: unknown, min: number, max: number): value is string =>
  typeof value === 'string' && value.trim().length >= min && value.length <= max

export function feedRequestBody(cursor: FeedCursor): Record<string, string> {
  return cursor ? { action: 'feed', afterTs: cursor.afterTs, afterId: cursor.afterId } : { action: 'feed' }
}

export function validateFeedRecord(value: any): FeedRecord {
  if (!value || typeof value !== 'object' || Array.isArray(value)
    || typeof value.planId !== 'string' || !uuid.test(value.planId)
    || !Number.isSafeInteger(value.revision) || value.revision < 0 || value.revision > 999_999_999
    || typeof value.updatedAt !== 'string' || value.updatedAt.length > 40 || !isoTimestamp.test(value.updatedAt)
    || !Number.isFinite(Date.parse(value.updatedAt))
    || !text(value.fullName, 1, 200)
    || typeof value.nationalId !== 'string' || !/^\d{10,11}$/.test(value.nationalId)
    || typeof value.phone !== 'string' || !/^905\d{9}$/.test(value.phone)
    || !text(value.contractNumber, 1, 40)
    || !text(value.leadId, 0, 100) || !text(value.projectName, 0, 200) || !text(value.unitLabel, 0, 120)) throw invalid()
  // Only allowlisted fields continue to the database.
  const { planId, revision, updatedAt, fullName, nationalId, phone, contractNumber, leadId, projectName, unitLabel } = value
  return { planId, revision, updatedAt, fullName, nationalId, phone, contractNumber, leadId, projectName, unitLabel }
}

export function validateFeedPage(value: any, cursor: FeedCursor): FeedPage {
  if (!value || typeof value !== 'object' || Array.isArray(value) || !Array.isArray(value.records)
    || typeof value.hasMore !== 'boolean' || value.records.length > FEED_PAGE_LIMIT) throw invalid()
  const records = value.records.map(validateFeedRecord)
  // An empty page that claims more data would loop forever.
  if (value.hasMore && !records.length) throw invalid()
  const seen = new Set<string>()
  let previous = cursor ? Date.parse(cursor.afterTs) : -Infinity
  for (const record of records) {
    const id = record.planId.toLowerCase()
    if (seen.has(id)) throw invalid()
    seen.add(id)
    const at = Date.parse(record.updatedAt)
    if (at < previous) throw invalid() // pages are ordered by (updatedAt, planId)
    previous = at
  }
  const first = records[0]
  if (cursor && first && first.updatedAt === cursor.afterTs && first.planId.toLowerCase() === cursor.afterId.toLowerCase()) throw invalid()
  return { records, hasMore: value.hasMore }
}

export async function fetchFeedPage(cursor: FeedCursor, endpoint: string, secret: string, fetchImpl: typeof fetch = fetch): Promise<FeedPage> {
  if (!crmExportEndpoint.test(endpoint) || secret.length < 32) throw new FeedError('crm_feed_setup_pending')
  let response: Response
  try {
    response = await fetchImpl(endpoint, {
      method: 'POST', headers: { 'Content-Type': 'application/json', 'x-demirturk-bridge-key': secret },
      body: JSON.stringify(feedRequestBody(cursor)), signal: AbortSignal.timeout(12_000), redirect: 'error',
    })
  } catch { throw new FeedError('crm_feed_unavailable') }
  if (!response.ok) {
    // Upstream error text is never forwarded.
    await response.body?.cancel().catch(() => {})
    throw new FeedError(response.status === 401 ? 'crm_feed_unauthorized' : response.status === 400 ? 'crm_feed_rejected' : 'crm_feed_unavailable', response.status)
  }
  let body: unknown
  try { body = await boundedJson(response, 512_000) } catch { throw invalid() }
  return validateFeedPage(body, cursor)
}

export async function syncCrmFeed(deps: {
  cursor: () => Promise<FeedCursor>;
  page: (cursor: FeedCursor) => Promise<FeedPage>;
  ingest: (cursor: FeedCursor, records: FeedRecord[]) => Promise<FeedCursor>;
  maxPages?: number;
}): Promise<FeedSummary> {
  const maxPages = deps.maxPages ?? 5
  let cursor = await deps.cursor(), pages = 0, records = 0, hasMore = false
  while (pages < maxPages) {
    const page = await deps.page(cursor)
    pages++
    hasMore = page.hasMore
    if (!page.records.length) break
    const next = await deps.ingest(cursor, page.records)
    if (!next || (cursor && next.afterTs === cursor.afterTs && next.afterId === cursor.afterId)) throw new FeedError('crm_feed_cursor_stuck')
    cursor = next
    records += page.records.length
    if (!page.hasMore) break
  }
  return { pages, records, hasMore }
}
