import { createClient } from 'npm:@supabase/supabase-js@2.119.2'
import { validateSnapshot } from '../crm-finance/handler.ts'
import { requestCrmFinance } from '../crm-finance/source.ts'
import { fetchDocument, fetchFeedPage, syncCrmFeed, syncDocuments } from './feed.ts'
import { createFinanceWorker } from './handler.ts'
const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false, autoRefreshToken: false } })
const endpoint = () => Deno.env.get('CRM_FINANCE_EXPORT_URL') ?? ''
const bridgeKey = () => Deno.env.get('CRM_MOBILE_BRIDGE_KEY') ?? ''
Deno.serve(createFinanceWorker({
  secret: Deno.env.get('CRM_FINANCE_WORKER_SECRET') ?? '',
  // At most five feed pages (250 customer records) per run; the rest continue on the next run.
  feed: () => syncCrmFeed({
    maxPages: 5,
    cursor: async () => {
      const { data, error } = await admin.rpc('portal_crm_transfer_cursor')
      if (error) throw Error('cursor_failed')
      return Number(data ?? 0)
    },
    page: after => fetchFeedPage(after, endpoint(), bridgeKey()),
    ingest: async (after, records) => {
      const { data, error } = await admin.rpc('portal_crm_ingest_transfers', { p_after: after, p_records: records })
      if (error) throw Error('ingest_failed')
      return Number(data.after)
    },
  }),
  documents: () => syncDocuments({
    pending: async () => {
      const { data, error } = await admin.rpc('portal_crm_pending_documents')
      if (error) throw Error('documents_failed')
      return data ?? []
    },
    download: document => fetchDocument(document, endpoint(), bridgeKey()),
    upload: async (path, bytes, contentType) => {
      const { error } = await admin.storage.from('customer-contracts').upload(path, bytes, { contentType, upsert: true })
      if (error) throw Error('upload_failed')
    },
    publish: async args => {
      const { data, error } = await admin.rpc('portal_crm_store_document', {
        p_customer_id: args.customerId, p_key: args.key, p_path: args.path, p_name: args.name, p_content_type: args.contentType,
      })
      if (error) throw Error('publish_failed')
      return data ?? null
    },
    remove: async path => { await admin.storage.from('customer-contracts').remove([path]) },
  }),
  claim: async () => {
    const { data, error } = await admin.rpc('portal_crm_sync_candidates')
    if (error) throw Error('claim_failed')
    return data
  },
  sync: async candidate => {
    const source = await requestCrmFinance({ action: 'snapshot', planIds: candidate.plan_ids }, endpoint(), bridgeKey())
    const snapshot = validateSnapshot(source, candidate.plan_ids)
    const { error } = await admin.rpc('portal_crm_apply_finance', {
      p_actor: null, p_customer_id: candidate.customer_id, p_plan_ids: candidate.plan_ids,
      p_expected_version: candidate.version, p_snapshot: snapshot, p_relink: false,
    })
    if (error) throw Error('sync_failed')
  },
}))
