-- The sales advisor chosen in e-Demirtürk reaches the customer in Mobil.
-- The feed sends only the CRM user id (advisorId, '' when nobody is chosen). It is matched to a Mobil staff account
-- through an explicit table, never by name: an assigned advisor can open the customer's record and contract.
BEGIN;

ALTER TABLE public.crm_customer_transfers ADD COLUMN advisor_id text NOT NULL DEFAULT '' CHECK (char_length(advisor_id) <= 100);

-- Filled by an operator at rollout and whenever an advisor joins (docs/crm-finance.md).
CREATE TABLE portal_private.crm_advisor_accounts (
 crm_user_id text PRIMARY KEY CHECK (char_length(btrim(crm_user_id)) BETWEEN 1 AND 100 AND crm_user_id = btrim(crm_user_id)),
 profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE
);
CREATE INDEX crm_advisor_accounts_profile ON portal_private.crm_advisor_accounts(profile_id);
ALTER TABLE portal_private.crm_advisor_accounts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON portal_private.crm_advisor_accounts FROM PUBLIC, anon, authenticated;

-- Same as 20261208130000 plus the optional advisorId.
CREATE OR REPLACE FUNCTION portal_private.crm_feed_record_valid(r jsonb) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
DECLARE uuid_format constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'; d jsonb;
BEGIN
 IF jsonb_typeof(r) IS DISTINCT FROM 'object' OR jsonb_typeof(r->'seq') IS DISTINCT FROM 'number' OR (r->>'seq') !~ '^[1-9][0-9]{0,15}$'
  OR jsonb_typeof(r->'recordId') IS DISTINCT FROM 'string' OR (r->>'recordId') !~* uuid_format
  OR jsonb_typeof(r->'deleted') IS DISTINCT FROM 'boolean' THEN RETURN false; END IF;
 IF (r->>'deleted')::boolean THEN RETURN true; END IF;
 IF jsonb_typeof(r->'fullName') IS DISTINCT FROM 'string' OR char_length(btrim(r->>'fullName')) NOT BETWEEN 1 AND 200
  OR jsonb_typeof(r->'nationalId') IS DISTINCT FROM 'string' OR (r->>'nationalId') !~ '^([0-9]{10,11})?$'
  OR jsonb_typeof(r->'phone') IS DISTINCT FROM 'string' OR (r->>'phone') !~ '^905[0-9]{9}$'
  OR jsonb_typeof(r->'contractNumber') IS DISTINCT FROM 'string' OR char_length(r->>'contractNumber') > 40
  OR jsonb_typeof(r->'projectName') IS DISTINCT FROM 'string' OR char_length(r->>'projectName') > 200
  OR jsonb_typeof(r->'unitLabel') IS DISTINCT FROM 'string' OR char_length(r->>'unitLabel') > 120
  OR (r ? 'advisorId' AND (jsonb_typeof(r->'advisorId') <> 'string' OR char_length(r->>'advisorId') > 100))
  OR jsonb_typeof(r->'planIds') IS DISTINCT FROM 'array' THEN RETURN false; END IF;
 IF jsonb_array_length(r->'planIds') > 50
  OR EXISTS (SELECT 1 FROM jsonb_array_elements(r->'planIds') x WHERE jsonb_typeof(x) <> 'string' OR (x #>> '{}') !~* uuid_format) THEN RETURN false; END IF;
 d := r->'document';
 RETURN d IS NOT NULL AND (jsonb_typeof(d) = 'null' OR coalesce(jsonb_typeof(d) = 'object' AND (d->>'id') ~* uuid_format
  AND jsonb_typeof(d->'revision') = 'number' AND (d->>'revision') ~ '^[0-9]{1,9}$' AND char_length(btrim(d->>'name')) BETWEEN 1 AND 160
  AND (d->>'contentType') IN ('application/pdf', 'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'), false));
END $$;
REVOKE ALL ON FUNCTION portal_private.crm_feed_record_valid(jsonb) FROM PUBLIC, anon, authenticated;

-- Same as 20261208130000 plus the sales advisor.
CREATE OR REPLACE FUNCTION portal_private.crm_apply_customer(p_customer_id uuid, p_actor uuid, p_source text, p_released uuid[])
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE c public.customers%ROWTYPE; main public.crm_customer_transfers%ROWTYPE; wanted uuid[]; existing uuid[]; merged uuid[]; number text; nid text;
 crm_advisor text; advisor uuid;
BEGIN
 SELECT * INTO c FROM public.customers WHERE id = p_customer_id FOR UPDATE;
 wanted := ARRAY(SELECT DISTINCT x FROM public.crm_customer_transfers t, unnest(t.plan_ids) x WHERE t.customer_id = p_customer_id AND NOT t.removed ORDER BY x);
 -- Ownership is permanent: a plan once mapped to a customer never moves to another live account here.
 IF EXISTS (SELECT 1 FROM portal_private.crm_plan_owners WHERE plan_id = ANY(wanted) AND customer_id <> p_customer_id) THEN RETURN 'plan_owned'; END IF;
 SELECT plan_ids INTO existing FROM public.crm_finance_links WHERE customer_id = p_customer_id FOR UPDATE;
 existing := coalesce(existing, '{}'::uuid[]);
 merged := ARRAY(SELECT x FROM unnest(existing) WITH ORDINALITY e(x, i) WHERE x = ANY(wanted) OR NOT x = ANY(coalesce(p_released, '{}'::uuid[])) ORDER BY i);
 merged := merged || ARRAY(SELECT x FROM unnest(wanted) x WHERE NOT x = ANY(merged) ORDER BY x);
 IF cardinality(merged) > 10 THEN RETURN 'too_many_plans'; END IF;

 SELECT * INTO main FROM public.crm_customer_transfers WHERE customer_id = p_customer_id AND NOT removed
  ORDER BY (contract_number = ''), (contract_number IS DISTINCT FROM c.contract_number), seq LIMIT 1;
 IF NOT FOUND THEN RETURN 'linked'; END IF;
 number := coalesce(nullif(main.contract_number, ''), c.contract_number);
 IF number IS DISTINCT FROM c.contract_number THEN
  -- Never take over a number that already belongs to another Mobil customer or pending contract.
  IF EXISTS (SELECT 1 FROM public.customers WHERE contract_number = number AND id <> c.id)
   OR EXISTS (SELECT 1 FROM public.pending_contract_records WHERE contract_number = number) THEN RETURN 'contract_number_conflict'; END IF;
  -- validate_contract_auth_link requires a confirmed auth phone equal to customers.phone.
  IF NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id = c.auth_user_id AND u.phone_confirmed_at IS NOT NULL
   AND public.normalize_tr_phone(u.phone) = public.normalize_tr_phone(c.phone)) THEN RETURN 'account_phone_mismatch'; END IF;
 END IF;
 nid := nullif(main.national_id, '');
 -- The advisor comes from the same record as the contract, or from another record of this customer that names one.
 SELECT advisor_id INTO crm_advisor FROM public.crm_customer_transfers WHERE customer_id = p_customer_id AND NOT removed AND advisor_id <> ''
  ORDER BY (record_id <> main.record_id), (contract_number = ''), seq LIMIT 1;
 SELECT a.profile_id INTO advisor FROM portal_private.crm_advisor_accounts a JOIN public.profiles p ON p.id = a.profile_id
  WHERE a.crm_user_id = crm_advisor AND p.staff_role = 'sales_advisor';
 PERFORM set_config('portal.crm_transfer_link', 'on', true);
 UPDATE public.customers SET contract_number = number, full_name = main.full_name, national_or_tax_id = coalesce(nid, national_or_tax_id),
  project_name = coalesce(nullif(main.project_name, ''), project_name), unit_label = coalesce(nullif(main.unit_label, ''), unit_label),
  contract_status = 'approved',
  -- No advisor in the CRM: an advisor chosen in Mobil stays. An advisor without a Mobil account: nobody else keeps access.
  assigned_advisor_id = CASE WHEN crm_advisor IS NULL THEN assigned_advisor_id ELSE advisor END WHERE id = c.id;
 PERFORM set_config('portal.crm_transfer_link', 'off', true);

 IF merged IS DISTINCT FROM existing THEN
  IF cardinality(merged) = 0 THEN
   PERFORM set_config('portal.crm_finance_sync', 'on', true);
   UPDATE public.promissory_notes SET crm_archived = true WHERE customer_id = c.id AND crm_plan_id IS NOT NULL;
   PERFORM set_config('portal.crm_finance_sync', 'off', true);
   DELETE FROM public.customer_finance_snapshots WHERE customer_id = c.id;
   DELETE FROM public.crm_finance_links WHERE customer_id = c.id;
  ELSE
   INSERT INTO portal_private.crm_plan_owners(plan_id, customer_id) SELECT x, c.id FROM unnest(merged) x ON CONFLICT (plan_id) DO NOTHING;
   -- A new version + cleared attempt makes the worker import the snapshot on its next run.
   INSERT INTO public.crm_finance_links(customer_id, plan_ids, linked_by) VALUES (c.id, merged, coalesce(p_actor, c.auth_user_id))
    ON CONFLICT (customer_id) DO UPDATE SET plan_ids = excluded.plan_ids, linked_by = excluded.linked_by,
     linked_at = now(), version = gen_random_uuid(), last_attempt_at = NULL;
  END IF;
  INSERT INTO portal_private.crm_finance_link_audit(actor_id, customer_id, plan_ids, source) VALUES (coalesce(p_actor, c.auth_user_id), c.id, merged, p_source);
 END IF;
 RETURN 'linked';
END $$;
REVOKE ALL ON FUNCTION portal_private.crm_apply_customer(uuid, uuid, text, uuid[]) FROM PUBLIC, anon, authenticated;

-- Same as 20261208130000 plus advisor_id.
CREATE OR REPLACE FUNCTION public.portal_crm_ingest_transfers(p_after bigint, p_records jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
 current_seq bigint; previous_seq bigint := p_after; rec jsonb; rid uuid; old public.crm_customer_transfers%ROWTYPE; t public.crm_customer_transfers%ROWTYPE;
 owners uuid[]; outcome text; stored integer := 0; removed_count integer := 0; linked integer := 0;
BEGIN
 SELECT last_seq INTO current_seq FROM portal_private.crm_transfer_feed_cursor WHERE singleton FOR UPDATE;
 IF current_seq IS DISTINCT FROM p_after THEN RAISE EXCEPTION 'crm_feed_cursor_changed' USING ERRCODE = '40001'; END IF;
 IF jsonb_typeof(p_records) IS DISTINCT FROM 'array' OR jsonb_array_length(p_records) NOT BETWEEN 1 AND 50
  OR EXISTS (SELECT 1 FROM jsonb_array_elements(p_records) r WHERE NOT portal_private.crm_feed_record_valid(r))
  OR (SELECT count(DISTINCT lower(r->>'recordId')) FROM jsonb_array_elements(p_records) r) <> jsonb_array_length(p_records)
 THEN RAISE EXCEPTION 'crm_feed_invalid' USING ERRCODE = '22023'; END IF;

 FOR rec IN SELECT r FROM jsonb_array_elements(p_records) WITH ORDINALITY AS e(r, i) ORDER BY i LOOP
  IF (rec->>'seq')::bigint <= previous_seq THEN RAISE EXCEPTION 'crm_feed_invalid' USING ERRCODE = '22023'; END IF;
  previous_seq := (rec->>'seq')::bigint;
  rid := (rec->>'recordId')::uuid;
  SELECT * INTO old FROM public.crm_customer_transfers WHERE record_id = rid FOR UPDATE;
  IF (rec->>'deleted')::boolean THEN
   IF old.record_id IS NULL THEN CONTINUE; END IF;
   removed_count := removed_count + 1;
   IF old.customer_id IS NULL THEN DELETE FROM public.crm_customer_transfers WHERE record_id = rid;
   ELSE UPDATE public.crm_customer_transfers SET removed = true, seq = previous_seq WHERE record_id = rid; END IF;
   CONTINUE;
  END IF;
  INSERT INTO public.crm_customer_transfers AS x(record_id, seq, full_name, national_id, phone, contract_number, project_name, unit_label, plan_ids, document, review_reason, advisor_id)
  VALUES (rid, previous_seq, btrim(rec->>'fullName'), rec->>'nationalId', '+' || (rec->>'phone'), btrim(rec->>'contractNumber'),
   btrim(rec->>'projectName'), btrim(rec->>'unitLabel'), ARRAY(SELECT DISTINCT v::uuid FROM jsonb_array_elements_text(rec->'planIds') v ORDER BY 1),
   nullif(rec->'document', 'null'::jsonb), CASE WHEN rec->>'nationalId' = '' THEN 'identity_missing' END,
   btrim(coalesce(rec->>'advisorId', '')))
  ON CONFLICT (record_id) DO UPDATE SET seq = excluded.seq, full_name = excluded.full_name, national_id = excluded.national_id, phone = excluded.phone,
   contract_number = excluded.contract_number, project_name = excluded.project_name, unit_label = excluded.unit_label, plan_ids = excluded.plan_ids,
   advisor_id = excluded.advisor_id, document = excluded.document, document_attempt_at = CASE WHEN x.document IS DISTINCT FROM excluded.document THEN NULL ELSE x.document_attempt_at END,
   removed = false, received_at = now(), review_reason = CASE WHEN x.customer_id IS NULL THEN excluded.review_reason END;
  stored := stored + 1;
  SELECT * INTO t FROM public.crm_customer_transfers WHERE record_id = rid;

  IF t.customer_id IS NOT NULL THEN
   -- Linked: changes in the CRM (new plan, contract, project, name) reach the customer directly.
   IF portal_private.crm_transfer_open(t.customer_id) THEN CONTINUE; END IF;
   outcome := portal_private.crm_apply_customer(t.customer_id, NULL, 'crm_auto_attach',
    ARRAY(SELECT x FROM unnest(old.plan_ids) x WHERE NOT x = ANY(t.plan_ids)));
   IF outcome <> 'linked' THEN UPDATE public.crm_customer_transfers SET review_reason = outcome WHERE record_id = rid; END IF;
   CONTINUE;
  END IF;
  -- Plans already mapped by staff, or another record of the same person (phone + T.C.), decide the owner.
  owners := ARRAY(SELECT DISTINCT o.customer_id FROM portal_private.crm_plan_owners o WHERE o.plan_id = ANY(t.plan_ids));
  IF cardinality(owners) = 0 AND t.national_id <> '' THEN
   owners := ARRAY(SELECT DISTINCT customer_id FROM public.crm_customer_transfers
    WHERE phone = t.phone AND national_id = t.national_id AND customer_id IS NOT NULL);
  END IF;
  IF cardinality(owners) = 1 AND NOT portal_private.crm_transfer_open(owners[1]) THEN
   outcome := portal_private.crm_attach_transfers(owners[1], ARRAY[rid], NULL, 'auto', 'crm_auto_attach');
   IF outcome = 'linked' THEN linked := linked + 1;
   ELSE UPDATE public.crm_customer_transfers SET review_reason = outcome WHERE record_id = rid; END IF;
  END IF;
 END LOOP;

 UPDATE portal_private.crm_transfer_feed_cursor SET last_seq = previous_seq, updated_at = now() WHERE singleton;
 RETURN jsonb_build_object('after', previous_seq, 'stored', stored, 'removed', removed_count, 'linked', linked);
END $$;
REVOKE ALL ON FUNCTION public.portal_crm_ingest_transfers(bigint, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.portal_crm_ingest_transfers(bigint, jsonb) TO service_role;

NOTIFY pgrst, 'reload schema';
COMMIT;
