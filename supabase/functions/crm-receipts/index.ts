import { createClient } from 'npm:@supabase/supabase-js@2.119.2'
import { createReceiptHandler, receiptRpcError } from './handler.ts'
const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false, autoRefreshToken: false } })
Deno.serve(createReceiptHandler({
  secret: Deno.env.get('CRM_MOBILE_BRIDGE_KEY') ?? '',
  list: async () => {
    const { data, error } = await admin.rpc('portal_crm_receipt_list', { p_limit: 100 })
    if (error) throw receiptRpcError(error.code)
    return data
  },
  receipt: async id => {
    const { data, error } = await admin.rpc('portal_crm_receipt_object', { p_id: id })
    if (error) throw receiptRpcError(error.code)
    return data ?? null
  },
  sign: async path => {
    const { data, error } = await admin.storage.from('payment-receipts').createSignedUrl(path, 300)
    if (error || !data?.signedUrl) throw receiptRpcError(undefined)
    return data.signedUrl
  },
  decide: async args => {
    const { data, error } = await admin.rpc('portal_crm_decide_receipt', {
      p_id: args.id, p_decision: args.decision, p_reason: args.reason,
      p_collection_id: args.crmCollectionId, p_reviewer: args.reviewer,
    })
    if (error) throw receiptRpcError(error.code)
    return data
  },
}))
