-- CRM -> Mobil automatic customer transfer (20261208130000_crm_customer_transfers.sql).
-- Synthetic data only. Runs after finance-assertions.sql (customer_one owns test.finance.plan).
RESET ROLE;
CREATE FUNCTION pg_temp.feed_rec(p_plan text, p_rev integer, p_ts text, p_name text, p_nid text, p_phone text, p_contract text, p_unit text DEFAULT 'A-1')
RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
 SELECT jsonb_build_object('planId', p_plan, 'revision', p_rev, 'updatedAt', p_ts, 'fullName', p_name, 'nationalId', p_nid,
  'phone', p_phone, 'contractNumber', p_contract, 'leadId', 'lead-' || p_plan, 'projectName', 'Test projesi', 'unitLabel', p_unit)
$$;

INSERT INTO auth.users(id, phone, phone_confirmed_at, raw_user_meta_data) VALUES
 ('50000000-0000-0000-0000-000000000001', '905991000001', now(), '{"full_name":"Transfer A"}'),
 ('50000000-0000-0000-0000-000000000002', '905991000002', now(), '{"full_name":"Transfer B"}'),
 ('50000000-0000-0000-0000-000000000003', '905991000003', now(), '{"full_name":"Transfer C"}'),
 ('50000000-0000-0000-0000-000000000004', '905991000004', now(), '{"full_name":"Transfer D"}'),
 ('50000000-0000-0000-0000-000000000005', '905991000005', now(), '{"full_name":"Transfer E"}');
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000001', false);
SELECT set_config('tr.a', public.ensure_my_customer_record('Transfer A')::text, false);
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000002', false);
SELECT set_config('tr.b', public.ensure_my_customer_record('Transfer B')::text, false);
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000003', false);
SELECT set_config('tr.c', public.ensure_my_customer_record('Transfer C')::text, false);
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000004', false);
SELECT set_config('tr.d', public.ensure_my_customer_record('Transfer D')::text, false);
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000005', false);
SELECT set_config('tr.e', public.ensure_my_customer_record('Transfer E')::text, false);
RESET ROLE;
-- Existing Mobil contract number that a CRM plan will collide with.
UPDATE public.customers SET contract_number = 'CRM-CONFLICT' WHERE id = current_setting('audit.customer_two')::uuid;

DO $$ BEGIN
 IF has_table_privilege('authenticated', 'public.crm_customer_transfers', 'SELECT')
 OR has_table_privilege('anon', 'public.crm_customer_transfers', 'SELECT')
 OR has_function_privilege('authenticated', 'public.portal_crm_ingest_transfers(text,text,jsonb)', 'EXECUTE')
 OR has_function_privilege('authenticated', 'public.portal_crm_transfer_cursor()', 'EXECUTE')
 OR has_function_privilege('anon', 'public.claim_crm_contract(text)', 'EXECUTE')
 OR has_function_privilege('anon', 'public.my_crm_claim_status()', 'EXECUTE')
 OR has_function_privilege('anon', 'public.staff_link_crm_transfer(uuid,uuid)', 'EXECUTE')
 OR has_function_privilege('authenticated', 'portal_private.crm_attach_transfers(uuid,uuid[],uuid,text,text)', 'EXECUTE')
 OR NOT has_function_privilege('authenticated', 'public.claim_crm_contract(text)', 'EXECUTE')
 OR NOT has_function_privilege('service_role', 'public.portal_crm_ingest_transfers(text,text,jsonb)', 'EXECUTE')
 THEN RAISE EXCEPTION 'Transfer API privileges are wrong'; END IF;
END $$;

-- Page 1: P1 (A), P2 (already owned by customer_one, phone of B), P3 (C), P4 (D, conflicting number), P5 (E's phone).
SET ROLE service_role;
DO $$ DECLARE result jsonb; BEGIN
 IF public.portal_crm_transfer_cursor() IS NOT NULL THEN RAISE EXCEPTION 'Feed cursor should start empty'; END IF;
 -- Any invalid record rejects the whole page and leaves the cursor untouched.
 BEGIN
  PERFORM public.portal_crm_ingest_transfers(NULL, NULL, jsonb_build_array(
   pg_temp.feed_rec('60000000-0000-0000-0000-000000000001', 1, '2026-12-01T10:00:00.000Z', 'Ayşe Aktarım', '12345678901', '905991000001', 'CRM-0001'),
   pg_temp.feed_rec('60000000-0000-0000-0000-000000000009', 1, '2026-12-01T10:00:01.000Z', 'Bozuk', '12345678901', '+905991000001', 'CRM-0009')));
  RAISE EXCEPTION 'Invalid feed page accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 result := public.portal_crm_ingest_transfers(NULL, NULL, jsonb_build_array(
  pg_temp.feed_rec('60000000-0000-0000-0000-000000000001', 1, '2026-12-01T10:00:00.000Z', 'Ayşe Aktarım', '12345678901', '905991000001', 'CRM-0001'),
  pg_temp.feed_rec(current_setting('test.finance.plan'), 1, '2026-12-01T10:00:01.000Z', 'Eski Sahip', '33333333333', '905991000002', 'CRM-0002'),
  pg_temp.feed_rec('60000000-0000-0000-0000-000000000003', 1, '2026-12-01T10:00:02.000Z', 'Cem Kilit', '11111111111', '905991000003', 'CRM-0003'),
  pg_temp.feed_rec('60000000-0000-0000-0000-000000000004', 1, '2026-12-01T10:00:03.000Z', 'Deniz Çakışma', '22222222222', '905991000004', 'CRM-CONFLICT'),
  pg_temp.feed_rec('60000000-0000-0000-0000-000000000005', 1, '2026-12-01T10:00:04.000Z', 'Ece Personel', '44444444444', '905991000005', 'CRM-0005')));
 IF (result->>'inserted')::int <> 5 OR (result->>'linked')::int <> 1
 OR result->>'afterId' <> '60000000-0000-0000-0000-000000000005' OR result->>'afterTs' <> '2026-12-01T10:00:04.000Z'
 OR public.portal_crm_transfer_cursor() <> jsonb_build_object('afterTs', '2026-12-01T10:00:04.000Z', 'afterId', '60000000-0000-0000-0000-000000000005')
 THEN RAISE EXCEPTION 'First feed page import failed: %', result; END IF;
 -- A stale cursor (overlapping worker run) is rejected.
 BEGIN
  PERFORM public.portal_crm_ingest_transfers(NULL, NULL, jsonb_build_array(
   pg_temp.feed_rec('60000000-0000-0000-0000-000000000001', 9, '2026-12-01T10:00:00.000Z', 'Yarış', '12345678901', '905991000001', 'CRM-0001')));
  RAISE EXCEPTION 'Stale feed cursor accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 -- Same revision is ignored, a higher revision wins, a lower one never overwrites.
 result := public.portal_crm_ingest_transfers('2026-12-01T10:00:04.000Z', '60000000-0000-0000-0000-000000000005', jsonb_build_array(
  pg_temp.feed_rec('60000000-0000-0000-0000-000000000001', 1, '2026-12-01T11:00:00.000Z', 'Aynı Revizyon', '12345678901', '905991000001', 'CRM-0001'),
  pg_temp.feed_rec('60000000-0000-0000-0000-000000000003', 2, '2026-12-01T11:00:01.000Z', 'Cem Kilit', '11111111111', '905991000003', 'CRM-0003', 'B-2')));
 IF (result->>'unchanged')::int <> 1 OR (result->>'updated')::int <> 1 THEN RAISE EXCEPTION 'Revision handling failed: %', result; END IF;
 result := public.portal_crm_ingest_transfers('2026-12-01T11:00:01.000Z', '60000000-0000-0000-0000-000000000003', jsonb_build_array(
  pg_temp.feed_rec('60000000-0000-0000-0000-000000000003', 1, '2026-12-01T11:00:02.000Z', 'Eski Revizyon', '11111111111', '905991000003', 'CRM-0003')));
 IF (result->>'unchanged')::int <> 1 THEN RAISE EXCEPTION 'Lower revision overwrote newer data'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT full_name FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000001') <> 'Ayşe Aktarım'
 OR (SELECT unit_label || '/' || revision FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000003') <> 'B-2/2'
 OR (SELECT phone FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000001') <> '+905991000001'
 OR EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000009')
 THEN RAISE EXCEPTION 'Stored transfer data is wrong'; END IF;
 -- A plan already owned through the finance bridge stays with its owner (no re-own).
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE crm_plan_id = current_setting('test.finance.plan')::uuid
  AND customer_id = current_setting('audit.customer_one')::uuid AND link_method = 'staff')
 THEN RAISE EXCEPTION 'Pre-owned CRM plan was not kept with its owner'; END IF;
END $$;

-- Customers cannot read transfers directly.
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000002', false);
DO $$ BEGIN
 BEGIN PERFORM 1 FROM public.crm_customer_transfers; RAISE EXCEPTION 'Customer read transfers';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.staff_list_crm_transfers(); RAISE EXCEPTION 'Customer listed transfers';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.staff_link_crm_transfer('60000000-0000-0000-0000-000000000001', current_setting('tr.b')::uuid); RAISE EXCEPTION 'Customer used staff link';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 -- B's phone only matches the pre-owned plan: nothing claimable, and the owner's plan cannot be taken.
 IF public.my_crm_claim_status()->>'claimable' <> 'false' THEN RAISE EXCEPTION 'Owned plan offered to another account'; END IF;
 IF public.claim_crm_contract('33333333333') <> 'not_found' THEN RAISE EXCEPTION 'Owned plan claimed by another account'; END IF;
 -- Right national id but another person's phone: refused, and A's attempt counter is untouched.
 IF public.claim_crm_contract('12345678901') <> 'not_found' THEN RAISE EXCEPTION 'Claim matched by national id only'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT customer_id FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000001') IS NOT NULL
 OR (SELECT failed_claims FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000001') <> 0
 OR (SELECT contract_number FROM public.customers WHERE id = current_setting('tr.b')::uuid) IS NOT NULL
 THEN RAISE EXCEPTION 'Foreign claim changed data'; END IF;
END $$;

-- A: phone + national id match -> linked automatically.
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
 IF NOT EXISTS (SELECT 1 FROM public.crm_finance_links WHERE customer_id = current_setting('tr.a')::uuid
  AND plan_ids = ARRAY['60000000-0000-0000-0000-000000000001'::uuid]) THEN RAISE EXCEPTION 'Linked customer cannot see its finance link'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE customer_id = current_setting('tr.a')::uuid AND type = 'contract')
 THEN RAISE EXCEPTION 'Approval notification missing'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000001'
  AND customer_id = current_setting('tr.a')::uuid AND link_method = 'auto' AND linked_by IS NULL)
 OR NOT EXISTS (SELECT 1 FROM portal_private.crm_plan_owners WHERE plan_id = '60000000-0000-0000-0000-000000000001' AND customer_id = current_setting('tr.a')::uuid)
 OR NOT EXISTS (SELECT 1 FROM portal_private.crm_finance_link_audit WHERE customer_id = current_setting('tr.a')::uuid AND source = 'crm_auto_claim')
 THEN RAISE EXCEPTION 'Automatic link bookkeeping missing'; END IF;
 -- The CRM contract number cannot be overwritten outside the transfer RPCs.
 BEGIN UPDATE public.customers SET contract_number = 'S/2026999999' WHERE id = current_setting('tr.a')::uuid;
  RAISE EXCEPTION 'CRM contract number overwritten';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

-- C: wrong national id five times -> locked for 24 hours, even for the right number.
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000003', false);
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
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000003'
  AND customer_id IS NULL AND failed_claims = 5 AND locked_until > now() + interval '23 hours')
 THEN RAISE EXCEPTION 'Lock not recorded'; END IF;
 UPDATE public.crm_customer_transfers SET locked_until = now() - interval '1 second' WHERE crm_plan_id = '60000000-0000-0000-0000-000000000003';
END $$;
SET ROLE authenticated;
DO $$ BEGIN
 IF public.claim_crm_contract('99999999999') <> 'not_found' THEN RAISE EXCEPTION 'Expired lock not released'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000003'
  AND failed_claims = 1 AND locked_until IS NULL) THEN RAISE EXCEPTION 'Expired lock did not restart the count'; END IF;
 UPDATE public.crm_customer_transfers SET failed_claims = 5, locked_until = now() + interval '24 hours' WHERE crm_plan_id = '60000000-0000-0000-0000-000000000003';
END $$;

-- D: correct identity, but the CRM number already belongs to another Mobil customer -> left for staff.
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000004', false);
DO $$ BEGIN
 IF public.claim_crm_contract('22222222222') <> 'review' THEN RAISE EXCEPTION 'Contract number conflict was auto-linked'; END IF;
 IF public.my_crm_claim_status() <> '{"claimable": false, "locked": false, "review": true}'::jsonb THEN RAISE EXCEPTION 'Review status wrong'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000004'
  AND customer_id IS NULL AND review_reason = 'contract_number_conflict' AND failed_claims = 0)
 OR (SELECT contract_number FROM public.customers WHERE id = current_setting('tr.d')::uuid) IS NOT NULL
 THEN RAISE EXCEPTION 'Conflict not left for staff'; END IF;
END $$;

-- Staff: list open transfers (locked first) and link manually.
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000005', false);
DO $$ DECLARE list jsonb; BEGIN
 list := public.staff_list_crm_transfers();
 IF jsonb_array_length(list) <> 3 OR list->0->>'planId' <> '60000000-0000-0000-0000-000000000003' OR list->0->>'locked' <> 'true'
 OR list->1->>'reviewReason' <> 'contract_number_conflict' OR list::text LIKE '%44444444444%'
 OR (SELECT count(*) FROM jsonb_array_elements(list) x WHERE x->>'planId' = '60000000-0000-0000-0000-000000000005'
   AND x->'candidates'->0->>'customerId' = current_setting('tr.e') AND x->>'nationalIdSuffix' = '4444') <> 1
 THEN RAISE EXCEPTION 'Staff transfer list wrong: %', list; END IF;
 BEGIN PERFORM public.staff_link_crm_transfer('60000000-0000-0000-0000-000000000004', current_setting('tr.d')::uuid);
  RAISE EXCEPTION 'Staff link ignored contract number conflict';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM public.staff_link_crm_transfer(current_setting('test.finance.plan')::uuid, current_setting('tr.b')::uuid);
  RAISE EXCEPTION 'Staff re-owned a linked plan';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF public.staff_link_crm_transfer('60000000-0000-0000-0000-000000000005', current_setting('tr.e')::uuid) <> 'linked'
 THEN RAISE EXCEPTION 'Staff link failed'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000005'
  AND customer_id = current_setting('tr.e')::uuid AND link_method = 'staff' AND linked_by = '10000000-0000-0000-0000-000000000005')
 OR NOT EXISTS (SELECT 1 FROM public.customers WHERE id = current_setting('tr.e')::uuid AND contract_number = 'CRM-0005' AND contract_status = 'approved')
 OR NOT EXISTS (SELECT 1 FROM portal_private.crm_finance_link_audit WHERE customer_id = current_setting('tr.e')::uuid
  AND source = 'crm_staff_transfer' AND actor_id = '10000000-0000-0000-0000-000000000005')
 THEN RAISE EXCEPTION 'Staff link bookkeeping missing'; END IF;
END $$;

-- Later plans: same phone + national id as a linked customer attach automatically; a different phone does not.
SET ROLE service_role;
DO $$ DECLARE result jsonb; BEGIN
 result := public.portal_crm_ingest_transfers(public.portal_crm_transfer_cursor()->>'afterTs', public.portal_crm_transfer_cursor()->>'afterId', jsonb_build_array(
  pg_temp.feed_rec('60000000-0000-0000-0000-000000000006', 1, '2026-12-02T09:00:00.000Z', 'Ayşe Aktarım', '12345678901', '905991000001', 'CRM-0006', 'A-2'),
  pg_temp.feed_rec('60000000-0000-0000-0000-000000000007', 1, '2026-12-02T09:00:01.000Z', 'Ayşe Aktarım', '12345678901', '905991000077', 'CRM-0007'),
  pg_temp.feed_rec(current_setting('test.finance.plan'), 5, '2026-12-02T09:00:02.000Z', 'Yeni Revizyon', '12345678901', '905991000001', 'CRM-0002'),
  pg_temp.feed_rec('60000000-0000-0000-0000-000000000010', 1, '2026-12-02T09:00:03.000Z', 'Numara Rezerv', '55555555555', '905991000099', 'S/2027000001')));
 IF (result->>'linked')::int <> 1 THEN RAISE EXCEPTION 'Later plan auto-attach failed: %', result; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT plan_ids FROM public.crm_finance_links WHERE customer_id = current_setting('tr.a')::uuid)
  <> ARRAY['60000000-0000-0000-0000-000000000001'::uuid, '60000000-0000-0000-0000-000000000006'::uuid]
 OR (SELECT contract_number FROM public.customers WHERE id = current_setting('tr.a')::uuid) <> 'CRM-0001'
 OR NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000006'
  AND customer_id = current_setting('tr.a')::uuid AND link_method = 'auto')
 OR EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE crm_plan_id = '60000000-0000-0000-0000-000000000007' AND customer_id IS NOT NULL)
 OR (SELECT customer_id FROM public.crm_customer_transfers WHERE crm_plan_id = current_setting('test.finance.plan')::uuid)
  <> current_setting('audit.customer_one')::uuid
 THEN RAISE EXCEPTION 'Later plan routing wrong'; END IF;
END $$;

-- Mobil-issued contract numbers skip numbers reserved by CRM transfers.
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000005', false);
DO $$ DECLARE issued text; BEGIN
 issued := public.create_portal_contract('Mobil Müşteri', '66666666666', '05991000088', '10000000-0000-0000-0000-000000000003',
  DATE '2027-01-05', 'Mobil projesi', 'C-3', NULL, NULL, NULL);
 IF issued <> 'S/2027000002' THEN RAISE EXCEPTION 'Mobil issued a CRM-reserved number: %', issued; END IF;
END $$;
RESET ROLE;
