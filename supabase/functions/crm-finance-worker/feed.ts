// CRM customer feed client: pulls customer records saved in e-Demirtürk so they wait in Mobil for
// the customer's registration. Pure apart from the injected fetch; every record is validated and
// one invalid record rejects the whole page (the cursor then stays where it was).
import { boundedJson } from '../crm-finance/handler.ts'
import { crmExportEndpoint } from '../crm-finance/source.ts'

export type FeedDocument = { id: string; revision: number; name: string; contentType: string }
export type FeedRecord = { seq: number; recordId: string; deleted: true } | {
  seq: number; recordId: string; deleted: false; fullName: string; nationalId: string; phone: string;
  contractNumber: string; projectName: string; unitLabel: string; planIds: string[]; document: FeedDocument | null;
  /** CRM user id of the sales advisor; '' when nobody is chosen */
  advisorId: string;
}
export type FeedPage = { records: FeedRecord[]; hasMore: boolean }
export type FeedSummary = { pages: number; records: number; hasMore: boolean }
export type DownloadedFile = { bytes: Uint8Array<ArrayBuffer>; revision: number; contentType: string }

export class FeedError extends Error {
  code: string;
  status: number;
  constructor(code: string, status = 503) { super(code); this.code = code; this.status = status }
}

export const FEED_PAGE_LIMIT = 50
export const DOCUMENT_TYPES = ['application/pdf', 'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document']
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
// Kept in step with portal_private.crm_feed_record_valid in the database.
const invalid = () => new FeedError('crm_feed_invalid')
const text = (value: unknown, min: number, max: number): value is string =>
  typeof value === 'string' && value.trim().length >= min && value.length <= max

export function validateFeedRecord(value: any): FeedRecord {
  if (!value || typeof value !== 'object' || Array.isArray(value) || !Number.isSafeInteger(value.seq) || value.seq < 1
    || typeof value.recordId !== 'string' || !uuid.test(value.recordId) || typeof value.deleted !== 'boolean') throw invalid()
  const { seq, recordId } = value
  if (value.deleted) return { seq, recordId, deleted: true }
  if (!text(value.fullName, 1, 200)
    || typeof value.nationalId !== 'string' || !/^([0-9A-Z]{5,20})?$/.test(value.nationalId)
    || typeof value.phone !== 'string' || !/^(905\d{9}|(?!90)[1-9]\d{7,14})$/.test(value.phone)
    || !text(value.contractNumber, 0, 40) || !text(value.projectName, 0, 200) || !text(value.unitLabel, 0, 120)
    || (value.advisorId !== undefined && !text(value.advisorId, 0, 100))
    || !Array.isArray(value.planIds) || value.planIds.length > 50
    || !value.planIds.every((id: unknown) => typeof id === 'string' && uuid.test(id))) throw invalid()
  let document: FeedDocument | null = null
  if (value.document !== null) {
    const d = value.document
    if (!d || typeof d !== 'object' || typeof d.id !== 'string' || !uuid.test(d.id) || !Number.isSafeInteger(d.revision)
      || d.revision < 0 || d.revision > 999_999_999 || !text(d.name, 1, 160) || !DOCUMENT_TYPES.includes(d.contentType)) throw invalid()
    document = { id: d.id, revision: d.revision, name: d.name, contentType: d.contentType }
  }
  // Only allowlisted fields continue to the database.
  const { fullName, nationalId, phone, contractNumber, projectName, unitLabel, planIds } = value
  return { seq, recordId, deleted: false, fullName, nationalId, phone, contractNumber, projectName, unitLabel, planIds, document, advisorId: value.advisorId ?? '' }
}

export function validateFeedPage(value: any, after: number): FeedPage {
  if (!value || typeof value !== 'object' || Array.isArray(value) || !Array.isArray(value.records)
    || typeof value.hasMore !== 'boolean' || value.records.length > FEED_PAGE_LIMIT) throw invalid()
  const records: FeedRecord[] = value.records.map(validateFeedRecord)
  // An empty page that claims more data would loop forever.
  if (value.hasMore && !records.length) throw invalid()
  const seen = new Set<string>()
  let previous = after
  for (const record of records) {
    const id = record.recordId.toLowerCase()
    if (seen.has(id) || record.seq <= previous) throw invalid()
    seen.add(id)
    previous = record.seq
  }
  return { records, hasMore: value.hasMore }
}

async function request(body: Record<string, unknown>, limit: number, timeout: number, endpoint: string, secret: string, fetchImpl: typeof fetch): Promise<any> {
  if (!crmExportEndpoint.test(endpoint) || secret.length < 32) throw new FeedError('crm_feed_setup_pending')
  let response: Response
  try {
    response = await fetchImpl(endpoint, {
      method: 'POST', headers: { 'Content-Type': 'application/json', 'x-demirturk-bridge-key': secret },
      body: JSON.stringify(body), signal: AbortSignal.timeout(timeout), redirect: 'error',
    })
  } catch { throw new FeedError('crm_feed_unavailable') }
  if (!response.ok) {
    // Upstream error text is never forwarded.
    await response.body?.cancel().catch(() => {})
    throw new FeedError(response.status === 401 ? 'crm_feed_unauthorized' : response.status === 400 ? 'crm_feed_rejected' : 'crm_feed_unavailable', response.status)
  }
  try { return await boundedJson(response, limit) } catch { throw invalid() }
}

export async function fetchFeedPage(after: number, endpoint: string, secret: string, fetchImpl: typeof fetch = fetch): Promise<FeedPage> {
  return validateFeedPage(await request({ action: 'feed', after }, 512_000, 12_000, endpoint, secret, fetchImpl), after)
}

/** Downloads one contract file. The content must be what its type says; nothing else is stored. */
export async function fetchDocument(wanted: FeedDocument, endpoint: string, secret: string, fetchImpl: typeof fetch = fetch): Promise<DownloadedFile> {
  const value = await request({ action: 'document', id: wanted.id }, 12_000_000, 30_000, endpoint, secret, fetchImpl)
  if (!value || value.id !== wanted.id || !Number.isSafeInteger(value.revision) || !DOCUMENT_TYPES.includes(value.contentType) || typeof value.file !== 'string') throw invalid()
  let bytes: Uint8Array<ArrayBuffer>
  try { bytes = Uint8Array.from(atob(value.file), c => c.charCodeAt(0)) } catch { throw invalid() }
  const starts = (...head: number[]) => head.every((byte, i) => bytes[i] === byte)
  const genuine = value.contentType === 'application/pdf' ? starts(0x25, 0x50, 0x44, 0x46, 0x2d)
    : value.contentType === 'application/msword' ? starts(0xd0, 0xcf, 0x11, 0xe0) : starts(0x50, 0x4b, 0x03, 0x04)
  if (!genuine || bytes.length > 8_388_608) throw invalid()
  return { bytes, revision: value.revision, contentType: value.contentType }
}

export async function syncCrmFeed(deps: {
  cursor: () => Promise<number>;
  page: (after: number) => Promise<FeedPage>;
  ingest: (after: number, records: FeedRecord[]) => Promise<number>;
  maxPages?: number;
}): Promise<FeedSummary> {
  const maxPages = deps.maxPages ?? 5
  let after = await deps.cursor(), pages = 0, records = 0, hasMore = false
  while (pages < maxPages) {
    const page = await deps.page(after)
    pages++
    hasMore = page.hasMore
    if (!page.records.length) break
    const next = await deps.ingest(after, page.records)
    if (!Number.isSafeInteger(next) || next <= after) throw new FeedError('crm_feed_cursor_stuck')
    after = next
    records += page.records.length
    if (!page.hasMore) break
  }
  return { pages, records, hasMore }
}

/** Copies contract files of linked customers into Mobil's private storage. One failure does not stop the others. */
export async function syncDocuments(deps: {
  pending: () => Promise<{ customerId: string; document: FeedDocument }[]>;
  download: (document: FeedDocument) => Promise<DownloadedFile>;
  upload: (path: string, bytes: Uint8Array<ArrayBuffer>, contentType: string) => Promise<void>;
  /** Returns the storage path of the CRM file it replaces, if any */
  publish: (args: { customerId: string; key: string; path: string; name: string; contentType: string }) => Promise<string | null>;
  remove: (path: string) => Promise<void>;
}): Promise<{ stored: number; failed: number }> {
  let stored = 0, failed = 0
  for (const { customerId, document } of await deps.pending()) {
    try {
      const file = await deps.download(document)
      const extension = file.contentType === 'application/pdf' ? 'pdf' : file.contentType === 'application/msword' ? 'doc' : 'docx'
      const path = `crm/${customerId}/${document.id}-${file.revision}.${extension}`
      await deps.upload(path, file.bytes, file.contentType)
      const old = await deps.publish({ customerId, key: `${document.id}:${file.revision}`, path, name: document.name, contentType: file.contentType })
      stored++
      if (old) await deps.remove(old).catch(() => {})
    } catch { failed++ }
  }
  return { stored, failed }
}
