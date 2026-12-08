// e-Demirtürk reviews receipts (dekont) of CRM-linked notes through this endpoint.
// Server-to-server only: authenticated with the shared bridge key, never a user JWT.
import { boundedJson, BridgeError } from '../crm-finance/handler.ts'

export type Decision = 'approved' | 'rejected'
export type DecideArgs = { id: string; decision: Decision; reason: string | null; crmCollectionId: string | null; reviewer: string }
export type ReceiptDependencies = {
  secret: string;
  list: () => Promise<{ records: unknown[]; hasMore: boolean }>;
  receipt: (id: string) => Promise<{ path: string; contentType: string } | null>;
  sign: (path: string) => Promise<string>;
  decide: (args: DecideArgs) => Promise<Decision>;
}
export class ReceiptError extends Error {
  code: string;
  status: number;
  constructor(code: string, status = 503) { super(code); this.code = code; this.status = status }
}

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const headers = { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }
const reply = (value: unknown, status = 200) => new Response(JSON.stringify(value), { status, headers })
const keys: Record<string, string[]> = {
  list: ['action'],
  receipt: ['action', 'id'],
  decide: ['action', 'id', 'decision', 'reason', 'crmCollectionId', 'reviewer'],
}
const text = (value: unknown, max: number): value is string =>
  typeof value === 'string' && value.trim().length >= 1 && value.trim().length <= max

/** Constant-time comparison of two secrets via fixed-length digests. */
export async function secretMatches(expected: string, provided: string) {
  const hash = async (value: string) => new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value)))
  const [a, b] = await Promise.all([hash(expected), hash(provided)])
  let mismatch = 0
  for (let i = 0; i < a.length; i++) mismatch |= a[i] ^ b[i]
  return mismatch === 0
}

export function createReceiptHandler(deps: ReceiptDependencies) {
  return async (req: Request): Promise<Response> => {
    if (req.method !== 'POST') return reply({ error: 'method_not_allowed' }, 405)
    if (deps.secret.length < 32) return reply({ error: 'receipts_not_configured' }, 503)
    if (!await secretMatches(deps.secret, req.headers.get('x-demirturk-bridge-key') ?? '')) return reply({ error: 'unauthorized' }, 401)
    if (!(req.headers.get('Content-Type') ?? '').toLowerCase().startsWith('application/json')) return reply({ error: 'unsupported_media_type' }, 415)
    try {
      const body = await boundedJson(req, 4096)
      if (!body || typeof body !== 'object' || Array.isArray(body) || typeof body.action !== 'string' || !keys[body.action]
        || Object.keys(body).some(key => !keys[body.action].includes(key))) return reply({ error: 'invalid_request' }, 400)
      if (body.action === 'list') return reply(await deps.list())
      if (typeof body.id !== 'string' || !uuid.test(body.id)) return reply({ error: 'invalid_request' }, 400)
      const id = body.id.toLowerCase()
      if (body.action === 'receipt') {
        const receipt = await deps.receipt(id)
        if (!receipt) return reply({ error: 'not_found' }, 404)
        return reply({ url: await deps.sign(receipt.path), contentType: receipt.contentType })
      }
      const decision = body.decision
      if ((decision !== 'approved' && decision !== 'rejected') || !text(body.reviewer, 120)
        // The field the decision does not use may be sent but must still be well-formed; it is not stored.
        || (body.reason !== undefined && !text(body.reason, 300))
        || (body.crmCollectionId !== undefined && !text(body.crmCollectionId, 100))
        || (decision === 'approved' && body.crmCollectionId === undefined)
        || (decision === 'rejected' && body.reason === undefined)) return reply({ error: 'invalid_request' }, 400)
      const status = await deps.decide({
        id, decision, reviewer: body.reviewer.trim(),
        reason: decision === 'rejected' ? body.reason.trim() : null,
        crmCollectionId: decision === 'approved' ? body.crmCollectionId.trim() : null,
      })
      return reply({ status })
    } catch (error) {
      if (error instanceof ReceiptError) return reply({ error: error.code }, error.status)
      if (error instanceof BridgeError) return reply({ error: error.status === 413 ? 'request_too_large' : 'invalid_request' }, error.status === 413 ? 413 : 400)
      if (error instanceof SyntaxError) return reply({ error: 'invalid_request' }, 400)
      // No storage paths, customer data or database text in error responses.
      return reply({ error: 'receipts_unavailable' }, 503)
    }
  }
}

/** Maps the RPC error codes of portal_crm_decide_receipt / the receipt RPCs. */
export function receiptRpcError(code: string | undefined): ReceiptError {
  if (code === 'P0002') return new ReceiptError('not_found', 404)
  if (code === '55000') return new ReceiptError('already_decided', 409)
  if (code === '22023') return new ReceiptError('invalid_request', 400)
  return new ReceiptError('receipts_unavailable', 503)
}
