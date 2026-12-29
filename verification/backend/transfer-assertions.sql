-- CRM -> Mobil automatic customer transfer (20261208130000_crm_customer_transfers.sql).
-- Synthetic data only. Runs after finance-assertions.sql (customer_one owns test.finance.plan).
-- Records are 61..n, payment plans 60..n.
RESET ROLE;
CREATE FUNCTION pg_temp.rec(p_seq integer, p_n integer, p_name text, p_nid text, p_phone text, p_contract text, p_plans text[] DEFAULT '{}', p_unit text DEFAULT 'A-1', p_doc integer DEFAULT NULL)
RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
 SELECT jsonb_build_object('seq', p_seq, 'recordId', '61000000-0000-0000-0000-' || lpad(p_n::text, 12, '0'), 'deleted', false, 'fullName', p_name,
  'nationalId', p_nid, 'phone', p_phone, 'contractNumber', p_contract, 'projectName', 'Test projesi', 'unitLabel', p_unit, 'planIds', to_jsonb(p_plans),
  'document', CASE WHEN p_doc IS NOT NULL THEN jsonb_build_object('id', '62000000-0000-0000-0000-' || lpad(p_n::text, 12, '0'), 'revision', p_doc, 'name', 'Sözleşme.pdf', 'contentType', 'application/pdf') END)
$$;
CREATE FUNCTION pg_temp.rid(p_n integer) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('61000000-0000-0000-0000-' || lpad(p_n::text, 12, '0'))::uuid $$;
CREATE FUNCTION pg_temp.plan(p_n integer) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT '60000000-0000-0000-0000-' || lpad(p_n::text, 12, '0') $$;

INSERT INTO auth.users(id, phone, phone_confirmed_at, raw_user_meta_data)
SELECT ('50000000-0000-0000-0000-00000000000' || n)::uuid, '90599100000' || n, now(), jsonb_build_object('full_name', 'Transfer ' || n) FROM generate_series(1, 7) n;
SET ROLE authenticated;
DO $$ BEGIN
 FOR n IN 1..7 LOOP
  PERFORM set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-00000000000' || n, false);
  PERFORM set_config('tr.' || substr('abcdefg', n, 1), public.ensure_my_customer_record('Transfer ' || n)::text, false);
 END LOOP;
END $$;
RESET ROLE;
-- Existing Mobil contract number that a CRM record will collide with.
UPDATE public.customers SET contract_number = 'CRM-CONFLICT' WHERE id = current_setting('audit.customer_two')::uuid;

DO $$ DECLARE f text; BEGIN
 IF has_table_privilege('authenticated', 'public.crm_customer_transfers', 'SELECT') OR has_table_privilege('anon', 'public.crm_customer_transfers', 'SELECT')
 THEN RAISE EXCEPTION 'Transfers readable'; END IF;
 FOREACH f IN ARRAY ARRAY['public.portal_crm_ingest_transfers(bigint,jsonb)', 'public.portal_crm_transfer_cursor()', 'public.portal_crm_pending_documents()',
  'public.portal_crm_store_document(uuid,text,text,text,text)', 'portal_private.crm_attach_transfers(uuid,uuid[],uuid,text,text)',
  'portal_private.crm_apply_customer(uuid,uuid,text,uuid[])', 'portal_private.crm_move_customer(uuid,uuid)', 'portal_private.crm_transfer_open(uuid)'] LOOP
  IF has_function_privilege('authenticated', f, 'EXECUTE') OR has_function_privilege('anon', f, 'EXECUTE') THEN RAISE EXCEPTION 'Exposed: %', f; END IF;
 END LOOP;
 FOREACH f IN ARRAY ARRAY['public.claim_crm_contract(text)', 'public.my_crm_claim_status()', 'public.staff_list_crm_transfers()', 'public.staff_link_crm_transfer(uuid,uuid)'] LOOP
  IF has_function_privilege('anon', f, 'EXECUTE') OR NOT has_function_privilege('authenticated', f, 'EXECUTE') THEN RAISE EXCEPTION 'Wrong privilege: %', f; END IF;
 END LOOP;
END $$;

SET ROLE service_role;
DO $$ DECLARE result jsonb; BEGIN
 IF public.portal_crm_transfer_cursor() <> 0 THEN RAISE EXCEPTION 'Feed cursor should start at zero'; END IF;
 -- Any invalid record rejects the whole page and leaves the cursor untouched.
 BEGIN
  PERFORM public.portal_crm_ingest_transfers(0, jsonb_build_array(pg_temp.rec(1, 1, 'Ayşe Aktarım', '12345678901', '905991000001', 'CRM-0001'),
   pg_temp.rec(2, 9, 'Bozuk', '12345678901', '+905991000001', 'CRM-0009')));
  RAISE EXCEPTION 'Invalid feed page accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 -- 1: A with plan 1. 2: plan already owned by customer_one. 3: C. 4: D, colliding number. 5: E. 6: F, no T.C. yet. 7: deleted before anyone saw it.
 result := public.portal_crm_ingest_transfers(0, jsonb_build_array(
  pg_temp.rec(1, 1, 'Ayşe Aktarım', '12345678901', '905991000001', 'CRM-0001', ARRAY[pg_temp.plan(1)], 'A-1', 1),
  pg_temp.rec(2, 2, 'Eski Sahip', '33333333333', '905991000002', 'CRM-0002', ARRAY[current_setting('test.finance.plan')]),
  pg_temp.rec(3, 3, 'Cem Kilit', '11111111111', '905991000003', 'CRM-0003'),
  pg_temp.rec(4, 4, 'Deniz Çakışma', '22222222222', '905991000004', 'CRM-CONFLICT'),
  pg_temp.rec(5, 5, 'Ece Personel', '44444444444', '905991000005', 'CRM-0005'),
  pg_temp.rec(6, 6, 'Fatih Eksik', '', '905991000006', ''),
  jsonb_build_object('seq', 7, 'recordId', pg_temp.rid(7), 'deleted', true)));
 IF result <> '{"after":7,"stored":6,"removed":0,"linked":0}'::jsonb OR public.portal_crm_transfer_cursor() <> 7
 THEN RAISE EXCEPTION 'First feed page import failed: %', result; END IF;
 -- A stale cursor (overlapping worker run) is rejected.
 BEGIN
  PERFORM public.portal_crm_ingest_transfers(0, jsonb_build_array(pg_temp.rec(1, 1, 'Yarış', '12345678901', '905991000001', 'CRM-0001')));
  RAISE EXCEPTION 'Stale feed cursor accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 result := public.portal_crm_ingest_transfers(7, jsonb_build_array(pg_temp.rec(8, 3, 'Cem Kilit', '11111111111', '905991000003', 'CRM-0003', '{}', 'B-2')));
 IF jsonb_array_length(public.portal_crm_pending_documents()) <> 0 THEN RAISE EXCEPTION 'File requested for an unlinked record'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT unit_label FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(3)) <> 'B-2'
 OR (SELECT phone FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(1)) <> '+905991000001'
 -- customer_one already has a Mobil contract of its own, so the pre-owned plan's record is left to staff.
 OR (SELECT review_reason FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(2)) IS NULL
 OR (SELECT review_reason FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(6)) <> 'identity_missing'
 OR EXISTS (SELECT 1 FROM public.customers WHERE contract_number = 'CRM-0001')
 THEN RAISE EXCEPTION 'Stored transfer data is wrong'; END IF;
END $$;

-- Customers cannot read transfers directly, use staff functions or take over somebody else's record.
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000002', false);
DO $$ BEGIN
 BEGIN PERFORM 1 FROM public.crm_customer_transfers; RAISE EXCEPTION 'Customer read transfers';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.staff_list_crm_transfers(); RAISE EXCEPTION 'Customer listed transfers';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.staff_link_crm_transfer(pg_temp.rid(1), current_setting('tr.b')::uuid); RAISE EXCEPTION 'Customer used staff link';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 -- B's phone matches a record whose plan is owned by another live customer: never moved.
 IF public.claim_crm_contract('33333333333') <> 'review' THEN RAISE EXCEPTION 'Owned plan claimed by another account'; END IF;
 -- Right national id but another person's phone: refused.
 IF public.claim_crm_contract('12345678901') <> 'not_found' THEN RAISE EXCEPTION 'Claim matched by national id only'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT customer_id FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(1)) IS NOT NULL
 OR (SELECT failed_claims FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(1)) <> 0
 OR (SELECT review_reason FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(2)) <> 'plan_owned'
 OR (SELECT customer_id FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(2)) IS NOT NULL
 OR (SELECT contract_status FROM public.customers WHERE id = current_setting('tr.b')::uuid) <> 'pending'
 OR (SELECT customer_id FROM portal_private.crm_plan_owners WHERE plan_id = current_setting('test.finance.plan')::uuid) <> current_setting('audit.customer_one')::uuid
 THEN RAISE EXCEPTION 'Foreign claim changed data'; END IF;
END $$;

-- A: phone + national id match -> everything is there immediately.
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000001', false);
DO $$ DECLARE status jsonb; BEGIN
 status := public.my_crm_claim_status();
 IF status <> '{"claimable": true, "locked": false, "review": false}'::jsonb THEN RAISE EXCEPTION 'A claim status wrong: %', status; END IF;
 IF public.claim_crm_contract(' 12345678901 ') <> 'linked' THEN RAISE EXCEPTION 'Matching claim failed'; END IF;
 IF (public.my_crm_claim_status()->>'claimable')::boolean THEN RAISE EXCEPTION 'Linked customer still claimable'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.customers WHERE id = current_setting('tr.a')::uuid AND contract_number = 'CRM-0001'
  AND contract_status = 'approved' AND full_name = 'Ayşe Aktarım' AND national_or_tax_id = '12345678901' AND unit_label = 'A-1')
 THEN RAISE EXCEPTION 'Customer row not updated from CRM'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.crm_finance_links WHERE customer_id = current_setting('tr.a')::uuid AND plan_ids = ARRAY[pg_temp.plan(1)::uuid])
 THEN RAISE EXCEPTION 'Linked customer cannot see its finance link'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE customer_id = current_setting('tr.a')::uuid AND type = 'contract' AND title = 'Sözleşmeniz hesabınızda')
 THEN RAISE EXCEPTION 'Contract notification missing'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(1)
  AND customer_id = current_setting('tr.a')::uuid AND link_method = 'auto' AND linked_by IS NULL)
 OR NOT EXISTS (SELECT 1 FROM portal_private.crm_plan_owners WHERE plan_id = pg_temp.plan(1)::uuid AND customer_id = current_setting('tr.a')::uuid)
 OR NOT EXISTS (SELECT 1 FROM portal_private.crm_finance_link_audit WHERE customer_id = current_setting('tr.a')::uuid AND source = 'crm_auto_claim')
 THEN RAISE EXCEPTION 'Automatic link bookkeeping missing'; END IF;
 -- The CRM contract number cannot be overwritten outside the transfer functions.
 BEGIN UPDATE public.customers SET contract_number = 'S/2026999999' WHERE id = current_setting('tr.a')::uuid;
  RAISE EXCEPTION 'CRM contract number overwritten';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

-- Contract file: requested once for the linked customer, published only after the upload, replaced on a new revision.
DO $$ DECLARE pending jsonb; path text; old text; BEGIN
 pending := public.portal_crm_pending_documents();
 IF jsonb_array_length(pending) <> 1 OR pending->0->>'customerId' <> current_setting('tr.a') OR pending->0->'document'->>'revision' <> '1'
 THEN RAISE EXCEPTION 'Pending contract file wrong: %', pending; END IF;
 IF jsonb_array_length(public.portal_crm_pending_documents()) <> 0 THEN RAISE EXCEPTION 'A file being copied was handed out twice'; END IF;
 path := 'crm/' || current_setting('tr.a') || '/v1.pdf';
 BEGIN PERFORM public.portal_crm_store_document(current_setting('tr.a')::uuid, '62000000-0000-0000-0000-000000000001:1', path, 'Sözleşme.pdf', 'application/pdf');
  RAISE EXCEPTION 'Published a file that was not uploaded';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 INSERT INTO storage.objects(bucket_id, name) VALUES ('customer-contracts', path), ('customer-contracts', 'crm/' || current_setting('tr.a') || '/v2.pdf');
 BEGIN PERFORM public.portal_crm_store_document(current_setting('tr.c')::uuid, 'x:1', path, 'Sözleşme.pdf', 'application/pdf');
  RAISE EXCEPTION 'File published for another customer';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 old := public.portal_crm_store_document(current_setting('tr.a')::uuid, '62000000-0000-0000-0000-000000000001:1', path, 'Sözleşme.pdf', 'application/pdf');
 IF old IS NOT NULL THEN RAISE EXCEPTION 'First file reported a predecessor'; END IF;
 UPDATE public.crm_customer_transfers SET document_attempt_at = NULL;
 IF jsonb_array_length(public.portal_crm_pending_documents()) <> 0 THEN RAISE EXCEPTION 'Stored file requested again'; END IF;
END $$;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000001', false);
DO $$ BEGIN
 IF (SELECT count(*) FROM public.customer_contract_documents) <> 1 OR (SELECT count(*) FROM storage.objects WHERE bucket_id = 'customer-contracts') <> 1
 THEN RAISE EXCEPTION 'Customer cannot open exactly their own contract'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000003', false);
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.customer_contract_documents) OR EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'customer-contracts')
 THEN RAISE EXCEPTION 'Another customer can open the contract'; END IF;
END $$;

-- C: wrong national id five times -> locked for 24 hours, even for the right number.
DO $$ BEGIN
 FOR i IN 1..4 LOOP
  IF public.claim_crm_contract('99999999999') <> 'not_found' THEN RAISE EXCEPTION 'Wrong national id accepted'; END IF;
 END LOOP;
 IF public.claim_crm_contract('abc') <> 'locked' THEN RAISE EXCEPTION 'Fifth failure did not lock'; END IF;
 IF public.claim_crm_contract('11111111111') <> 'locked' THEN RAISE EXCEPTION 'Locked claim accepted the right number'; END IF;
 IF public.my_crm_claim_status() <> '{"claimable": false, "locked": true, "review": false}'::jsonb THEN RAISE EXCEPTION 'Locked status wrong'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(3) AND customer_id IS NULL AND failed_claims = 5 AND locked_until > now() + interval '23 hours')
 THEN RAISE EXCEPTION 'Lock not recorded'; END IF;
 UPDATE public.crm_customer_transfers SET locked_until = now() - interval '1 second' WHERE record_id = pg_temp.rid(3);
END $$;
SET ROLE authenticated;
DO $$ BEGIN
 IF public.claim_crm_contract('99999999999') <> 'not_found' THEN RAISE EXCEPTION 'Expired lock not released'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(3) AND failed_claims = 1 AND locked_until IS NULL)
 THEN RAISE EXCEPTION 'Expired lock did not restart the count'; END IF;
 UPDATE public.crm_customer_transfers SET failed_claims = 5, locked_until = now() + interval '24 hours' WHERE record_id = pg_temp.rid(3);
END $$;

-- D: correct identity, but the CRM number already belongs to another Mobil customer -> left for staff, nothing half-written.
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000004', false);
DO $$ BEGIN
 IF public.claim_crm_contract('22222222222') <> 'review' THEN RAISE EXCEPTION 'Contract number conflict was auto-linked'; END IF;
 IF public.my_crm_claim_status() <> '{"claimable": false, "locked": false, "review": true}'::jsonb THEN RAISE EXCEPTION 'Review status wrong'; END IF;
END $$;
-- F: the CRM record has no T.C. yet. The customer is not punished; once accounting adds it, the claim works.
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000006', false);
DO $$ BEGIN
 IF public.claim_crm_contract('66666666660') <> 'review' THEN RAISE EXCEPTION 'Record without T.C. was claimed or counted'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(4) AND customer_id IS NULL AND review_reason = 'contract_number_conflict' AND failed_claims = 0)
 OR (SELECT contract_status FROM public.customers WHERE id = current_setting('tr.d')::uuid) <> 'pending'
 OR (SELECT failed_claims FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(6)) <> 0
 THEN RAISE EXCEPTION 'Conflict not left for staff'; END IF;
END $$;
SET ROLE service_role;
SELECT public.portal_crm_ingest_transfers(8, jsonb_build_array(pg_temp.rec(9, 6, 'Fatih Eksik', '66666666660', '905991000006', '')));
SET ROLE authenticated;
DO $$ BEGIN
 -- No contract and no plan in the CRM yet: the customer is still recognised.
 IF public.claim_crm_contract('66666666660') <> 'linked' THEN RAISE EXCEPTION 'Completed record could not be claimed'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.customers WHERE id = current_setting('tr.f')::uuid AND contract_status = 'approved' AND contract_number IS NULL AND full_name = 'Fatih Eksik')
 OR EXISTS (SELECT 1 FROM public.crm_finance_links WHERE customer_id = current_setting('tr.f')::uuid) THEN RAISE EXCEPTION 'Customer without contract wrong'; END IF;
END $$;

-- Staff: list open records (locked first) and link manually.
SELECT set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000005', false);
DO $$ DECLARE list jsonb; BEGIN
 list := public.staff_list_crm_transfers();
 IF jsonb_array_length(list) <> 4 OR list->0->>'recordId' <> pg_temp.rid(3)::text OR list->0->>'locked' <> 'true' OR list::text LIKE '%44444444444%'
 OR (SELECT count(*) FROM jsonb_array_elements(list) x WHERE x->>'recordId' = pg_temp.rid(5)::text
   AND x->'candidates'->0->>'customerId' = current_setting('tr.e') AND x->>'nationalIdSuffix' = '4444') <> 1
 THEN RAISE EXCEPTION 'Staff transfer list wrong: %', list; END IF;
 BEGIN PERFORM public.staff_link_crm_transfer(pg_temp.rid(4), current_setting('tr.d')::uuid); RAISE EXCEPTION 'Staff link ignored contract number conflict';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM public.staff_link_crm_transfer(pg_temp.rid(2), current_setting('tr.b')::uuid); RAISE EXCEPTION 'Staff re-owned a linked plan';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF public.staff_link_crm_transfer(pg_temp.rid(5), current_setting('tr.e')::uuid) <> 'linked' THEN RAISE EXCEPTION 'Staff link failed'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(5) AND customer_id = current_setting('tr.e')::uuid
  AND link_method = 'staff' AND linked_by = '10000000-0000-0000-0000-000000000005')
 OR NOT EXISTS (SELECT 1 FROM public.customers WHERE id = current_setting('tr.e')::uuid AND contract_number = 'CRM-0005' AND contract_status = 'approved')
 THEN RAISE EXCEPTION 'Staff link bookkeeping missing'; END IF;
END $$;

-- Later CRM changes reach linked customers: A gets a new plan on the same record plus a second record of the same
-- person, E's contract number and unit change, F gets the first contract. Another phone with A's T.C. does not attach.
SET ROLE service_role;
DO $$ DECLARE result jsonb; BEGIN
 result := public.portal_crm_ingest_transfers(9, jsonb_build_array(
  pg_temp.rec(10, 1, 'Ayşe Aktarım Yeni', '12345678901', '905991000001', 'CRM-0001', ARRAY[pg_temp.plan(1), pg_temp.plan(6)], 'A-1', 2),
  pg_temp.rec(11, 8, 'Ayşe Aktarım', '12345678901', '905991000001', 'CRM-0008', ARRAY[pg_temp.plan(8)], 'A-2'),
  pg_temp.rec(12, 9, 'Ayşe Aktarım', '12345678901', '905991000077', 'CRM-0009', ARRAY[pg_temp.plan(9)]),
  pg_temp.rec(13, 5, 'Ece Personel', '44444444444', '905991000005', 'CRM-0055', '{}', 'C-9'),
  pg_temp.rec(14, 6, 'Fatih Eksik', '66666666660', '905991000006', 'CRM-0006', ARRAY[pg_temp.plan(16)]),
  pg_temp.rec(15, 10, 'Numara Rezerv', '55555555555', '905991000099', 'S/2027000001')));
 IF (result->>'linked')::int <> 1 THEN RAISE EXCEPTION 'Second record auto-attach failed: %', result; END IF;
END $$;
RESET ROLE;
DO $$ DECLARE old text; BEGIN
 IF (SELECT plan_ids FROM public.crm_finance_links WHERE customer_id = current_setting('tr.a')::uuid)
  <> ARRAY[pg_temp.plan(1)::uuid, pg_temp.plan(6)::uuid, pg_temp.plan(8)::uuid]
 OR (SELECT contract_number || '/' || full_name FROM public.customers WHERE id = current_setting('tr.a')::uuid) <> 'CRM-0001/Ayşe Aktarım Yeni'
 OR EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(9) AND customer_id IS NOT NULL)
 OR (SELECT contract_number || '/' || unit_label FROM public.customers WHERE id = current_setting('tr.e')::uuid) <> 'CRM-0055/C-9'
 OR (SELECT contract_number FROM public.customers WHERE id = current_setting('tr.f')::uuid) <> 'CRM-0006'
 OR NOT EXISTS (SELECT 1 FROM public.crm_finance_links WHERE customer_id = current_setting('tr.f')::uuid AND plan_ids = ARRAY[pg_temp.plan(16)::uuid])
 THEN RAISE EXCEPTION 'CRM changes did not reach linked customers'; END IF;
 IF public.portal_crm_pending_documents()->0->'document'->>'revision' <> '2' THEN RAISE EXCEPTION 'New contract revision not requested'; END IF;
 old := public.portal_crm_store_document(current_setting('tr.a')::uuid, '62000000-0000-0000-0000-000000000001:2', 'crm/' || current_setting('tr.a') || '/v2.pdf', 'Sözleşme.pdf', 'application/pdf');
 IF old <> 'crm/' || current_setting('tr.a') || '/v1.pdf' THEN RAISE EXCEPTION 'Replaced file not reported: %', old; END IF;
END $$;

-- A plan taken off the record disappears from the customer; a deleted unlinked record goes away; a deleted linked one keeps its customer.
SET ROLE service_role;
SELECT public.portal_crm_ingest_transfers(15, jsonb_build_array(
 pg_temp.rec(16, 1, 'Ayşe Aktarım', '12345678901', '905991000001', 'CRM-0001', ARRAY[pg_temp.plan(1)], 'A-1', 2),
 pg_temp.rec(17, 6, 'Fatih Eksik', '66666666660', '905991000006', 'CRM-0006'),
 jsonb_build_object('seq', 18, 'recordId', pg_temp.rid(9), 'deleted', true),
 jsonb_build_object('seq', 19, 'recordId', pg_temp.rid(5), 'deleted', true)));
RESET ROLE;
DO $$ BEGIN
 IF (SELECT plan_ids FROM public.crm_finance_links WHERE customer_id = current_setting('tr.a')::uuid) <> ARRAY[pg_temp.plan(1)::uuid, pg_temp.plan(8)::uuid]
 OR EXISTS (SELECT 1 FROM public.crm_finance_links WHERE customer_id = current_setting('tr.f')::uuid)
 OR EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(9))
 OR NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE record_id = pg_temp.rid(5) AND removed AND customer_id = current_setting('tr.e')::uuid)
 THEN RAISE EXCEPTION 'Removal handling wrong'; END IF;
END $$;

-- G deletes the account and registers again with the same phone: the same T.C. brings everything back, including paid notes.
SET ROLE service_role;
SELECT public.portal_crm_ingest_transfers(19, jsonb_build_array(pg_temp.rec(20, 11, 'Gül Dönen', '77777777770', '905991000007', 'CRM-0011', ARRAY[pg_temp.plan(11)])));
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000007', false);
DO $$ BEGIN IF public.claim_crm_contract('77777777770') <> 'linked' THEN RAISE EXCEPTION 'G claim failed'; END IF; END $$;
RESET ROLE;
SELECT set_config('portal.crm_finance_sync', 'on', false);
INSERT INTO public.promissory_notes(id, customer_id, note_number, installment_index, total_installments, amount, due_date, status, crm_plan_id, crm_note_id, crm_paid_amount)
VALUES ('70000000-0000-0000-0000-000000000011', current_setting('tr.g')::uuid, 'CRM-11-1', 1, 1, 1000, '2027-01-10', 'paid', pg_temp.plan(11)::uuid, '1', 1000);
SELECT set_config('portal.crm_finance_sync', 'off', false);
SELECT public.portal_delete_account('50000000-0000-0000-0000-000000000007');
INSERT INTO auth.users(id, phone, phone_confirmed_at, raw_user_meta_data) VALUES ('50000000-0000-0000-0000-000000000008', '905991000007', now(), '{"full_name":"Gül"}');
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000008', false);
SELECT set_config('tr.g2', public.ensure_my_customer_record('Gül')::text, false);
DO $$ BEGIN
 IF (public.my_crm_claim_status()->>'claimable') <> 'true' THEN RAISE EXCEPTION 'Returning customer not recognised'; END IF;
 IF public.claim_crm_contract('77777777771') <> 'not_found' THEN RAISE EXCEPTION 'Returning customer linked with a wrong T.C.'; END IF;
 IF public.claim_crm_contract('77777777770') <> 'linked' THEN RAISE EXCEPTION 'Returning customer could not claim again'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.customers WHERE id = current_setting('tr.g2')::uuid AND contract_number = 'CRM-0011' AND contract_status = 'approved')
 OR NOT EXISTS (SELECT 1 FROM public.promissory_notes WHERE id = '70000000-0000-0000-0000-000000000011' AND status = 'paid')
 THEN RAISE EXCEPTION 'Returning customer lost data'; END IF;
END $$;
RESET ROLE;

-- Mobil-issued contract numbers skip numbers reserved by CRM records.
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000005', false);
DO $$ DECLARE issued text; BEGIN
 issued := public.create_portal_contract('Mobil Müşteri', '66666666666', '05991000088', '10000000-0000-0000-0000-000000000003',
  DATE '2027-01-05', 'Mobil projesi', 'C-3', NULL, NULL, NULL);
 IF issued <> 'S/2027000002' THEN RAISE EXCEPTION 'Mobil issued a CRM-reserved number: %', issued; END IF;
END $$;
RESET ROLE;

-- Sales advisor: comes from the CRM record, matched through the explicit account table only.
DO $$ BEGIN
 IF has_table_privilege('authenticated', 'portal_private.crm_advisor_accounts', 'SELECT') OR has_table_privilege('anon', 'portal_private.crm_advisor_accounts', 'SELECT')
 THEN RAISE EXCEPTION 'Advisor accounts readable'; END IF;
END $$;
INSERT INTO portal_private.crm_advisor_accounts(crm_user_id, profile_id) VALUES
 ('auth-first', '10000000-0000-0000-0000-000000000003'), ('auth-second', '10000000-0000-0000-0000-000000000006'), ('auth-accounting', '10000000-0000-0000-0000-000000000004');
DO $$
DECLARE cursor_now bigint; step record; got uuid; customer uuid := current_setting('tr.a')::uuid;
 base jsonb := pg_temp.rec(1, 1, 'Ayşe Aktarım', '12345678901', '905991000001', 'CRM-0001', ARRAY[pg_temp.plan(1)], 'A-1', 2);
 other jsonb := pg_temp.rec(1, 8, 'Ayşe Aktarım', '12345678901', '905991000001', 'CRM-0008', ARRAY[pg_temp.plan(8)], 'A-2');
BEGIN
 FOR step IN SELECT * FROM (VALUES
  (1, base || '{"advisorId":"auth-first"}', '10000000-0000-0000-0000-000000000003'::uuid, 'advisor assigned'),
  (2, base || '{"advisorId":""}', '10000000-0000-0000-0000-000000000003'::uuid, 'empty advisor keeps the current one'),
  (3, base || '{"advisorId":"auth-second"}', '10000000-0000-0000-0000-000000000006'::uuid, 'advisor changed'),
  (4, base || '{"advisorId":"auth-unknown"}', NULL::uuid, 'advisor without a Mobil account'),
  (5, base || '{"advisorId":"auth-accounting"}', NULL::uuid, 'account that is not a sales advisor'),
  (6, base, NULL::uuid, 'CRM that does not send the field'),
  (7, other || '{"advisorId":"auth-first"}', '10000000-0000-0000-0000-000000000003'::uuid, 'advisor only on the second record'),
  (8, base || '{"advisorId":"auth-second"}', '10000000-0000-0000-0000-000000000006'::uuid, 'contract record wins')) v(n, record, expected, label) ORDER BY n
 LOOP
  cursor_now := public.portal_crm_transfer_cursor();
  PERFORM public.portal_crm_ingest_transfers(cursor_now, jsonb_build_array(step.record || jsonb_build_object('seq', cursor_now + 1)));
  SELECT assigned_advisor_id INTO got FROM public.customers WHERE id = customer;
  IF got IS DISTINCT FROM step.expected THEN RAISE EXCEPTION 'Sales advisor wrong (%): %', step.label, got; END IF;
 END LOOP;
 cursor_now := public.portal_crm_transfer_cursor();
 BEGIN
  PERFORM public.portal_crm_ingest_transfers(cursor_now, jsonb_build_array(base || jsonb_build_object('seq', cursor_now + 1, 'advisorId', 7)));
  RAISE EXCEPTION 'Invalid advisor accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;

-- Foreign phone, passport and foreign identity number. Also: a ten-digit foreign phone (Cuba, +53 1234 5678)
-- never reads as the Turkish number with the same digits, in either direction.
INSERT INTO auth.users(id, phone, phone_confirmed_at, raw_user_meta_data) VALUES
 ('50000000-0000-0000-0000-000000000021', '4915123456789', now(), '{"full_name":"Yabancı Müşteri"}'),
 ('50000000-0000-0000-0000-000000000022', '5312345678', now(), '{"full_name":"Kübalı Müşteri"}'),
 ('50000000-0000-0000-0000-000000000023', '905312345678', now(), '{"full_name":"Türk Müşteri"}');
DO $$ DECLARE cursor_now bigint := public.portal_crm_transfer_cursor(); BEGIN
 PERFORM public.portal_crm_ingest_transfers(cursor_now, jsonb_build_array(
  pg_temp.rec((cursor_now + 1)::integer, 21, 'Yabancı Müşteri', 'C01X00T47', '4915123456789', 'CRM-0021'),
  pg_temp.rec((cursor_now + 2)::integer, 22, 'Türk Müşteri', '99123456789', '905312345678', 'CRM-0022')));
END $$;
SET ROLE authenticated;
DO $$ DECLARE got text; BEGIN
 PERFORM set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000022', false);
 PERFORM public.ensure_my_customer_record('Kübalı Müşteri');
 IF (public.my_crm_claim_status()->>'claimable')::boolean OR public.claim_crm_contract('99123456789') <> 'not_found'
 THEN RAISE EXCEPTION 'A foreign phone reached a Turkish customer record'; END IF;
 PERFORM set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000023', false);
 PERFORM public.ensure_my_customer_record('Türk Müşteri');
 IF public.claim_crm_contract('99 123 456 789') <> 'linked' THEN RAISE EXCEPTION 'Foreign identity number not accepted'; END IF;
 PERFORM set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000021', false);
 PERFORM public.ensure_my_customer_record('Yabancı Müşteri');
 IF NOT (public.my_crm_claim_status()->>'claimable')::boolean THEN RAISE EXCEPTION 'Foreign phone cannot see its waiting record'; END IF;
 IF public.claim_crm_contract('C01X00T48') <> 'not_found' THEN RAISE EXCEPTION 'Wrong passport accepted'; END IF;
 got := public.claim_crm_contract('c01x-00t47');
 IF got <> 'linked' THEN RAISE EXCEPTION 'Passport claim failed: %', got; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000005', false);
SELECT public.create_portal_contract('Yabancı Alıcı', 'P1234567', '+44 7400 123456', '10000000-0000-0000-0000-000000000003',
  DATE '2028-01-05', 'Mobil projesi', 'C-4', NULL, NULL, NULL);
DO $$ BEGIN
 BEGIN
  PERFORM public.create_portal_contract('Sabit Hat', '', '+90 212 552 44 54', '10000000-0000-0000-0000-000000000003', DATE '2028-01-05', 'Mobil projesi', 'C-5', NULL, NULL, NULL);
 EXCEPTION WHEN OTHERS THEN RETURN; END;
 RAISE EXCEPTION 'Turkish landline accepted';
END $$;
RESET ROLE;
SELECT public.portal_save_account('50000000-0000-0000-0000-000000000022', 'Kübalı Müşteri', '+53 1234 5679');
DO $$ BEGIN
 IF (SELECT phone || contract_number || national_or_tax_id FROM public.customers WHERE auth_user_id = '50000000-0000-0000-0000-000000000021') IS DISTINCT FROM '+4915123456789CRM-0021C01X00T47'
 OR (SELECT phone FROM public.customers WHERE auth_user_id = '50000000-0000-0000-0000-000000000022') IS DISTINCT FROM '+5312345679'
 OR NOT EXISTS (SELECT 1 FROM public.pending_contract_records WHERE phone = '+447400123456')
 THEN RAISE EXCEPTION 'Foreign account data is wrong'; END IF;
END $$;
