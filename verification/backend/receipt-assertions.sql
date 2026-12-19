-- Receipts on CRM-linked notes are decided in e-Demirtürk (20261208140000_crm_receipt_review.sql).
-- Runs after transfer-assertions.sql: customer tr.a is linked to CRM plan 6..01, tr.b has no CRM link,
-- customer_one still has a submitted receipt on an archived CRM note from finance-assertions.sql.
RESET ROLE;
SELECT set_config('portal.crm_finance_sync', 'on', false);
INSERT INTO public.promissory_notes(id, customer_id, note_number, installment_index, total_installments, amount, due_date, status,
 crm_plan_id, crm_note_id, crm_paid_amount) VALUES
 ('70000000-0000-0000-0000-000000000001', current_setting('tr.a')::uuid, 'CRM-60000000-r1', 3, 12, 1000, '2027-01-10', 'pending',
  '60000000-0000-0000-0000-000000000001', 'r1', 250),
 ('70000000-0000-0000-0000-000000000002', current_setting('tr.a')::uuid, 'CRM-60000000-r2', 4, 12, 1000, '2027-02-10', 'pending',
  '60000000-0000-0000-0000-000000000001', 'r2', 0);
SELECT set_config('portal.crm_finance_sync', 'off', false);
INSERT INTO public.promissory_notes(id, customer_id, note_number, installment_index, total_installments, amount, due_date, status)
VALUES ('70000000-0000-0000-0000-000000000003', current_setting('tr.b')::uuid, 'B-001', 1, 1, 500, '2027-03-10', 'pending');
INSERT INTO storage.objects(bucket_id, name, metadata) VALUES
 ('payment-receipts', current_setting('tr.a') || '/r1.pdf', '{"mimetype":"application/pdf"}'),
 ('payment-receipts', current_setting('tr.a') || '/r2.png', NULL),
 ('payment-receipts', current_setting('tr.b') || '/b.pdf', '{"mimetype":"application/pdf"}');

SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000001', false);
INSERT INTO public.payment_submissions(note_id, customer_id, receipt_object_path, payment_method) VALUES
 ('70000000-0000-0000-0000-000000000001', current_setting('tr.a')::uuid, current_setting('tr.a') || '/r1.pdf', 'bank_transfer');
INSERT INTO public.payment_submissions(note_id, customer_id, receipt_object_path, payment_method) VALUES
 ('70000000-0000-0000-0000-000000000002', current_setting('tr.a')::uuid, current_setting('tr.a') || '/r2.png', 'cash');
SELECT set_config('request.jwt.claim.sub', '50000000-0000-0000-0000-000000000002', false);
INSERT INTO public.payment_submissions(note_id, customer_id, receipt_object_path, payment_method) VALUES
 ('70000000-0000-0000-0000-000000000003', current_setting('tr.b')::uuid, current_setting('tr.b') || '/b.pdf', 'bank_transfer');
RESET ROLE;
-- The whole file runs in one transaction (same now()); make the upload order explicit.
UPDATE public.payment_submissions SET submitted_at = submitted_at - interval '1 minute'
WHERE note_id = '70000000-0000-0000-0000-000000000001';
SELECT set_config('rc.a1', (SELECT id::text FROM public.payment_submissions WHERE note_id = '70000000-0000-0000-0000-000000000001'), false);
SELECT set_config('rc.a2', (SELECT id::text FROM public.payment_submissions WHERE note_id = '70000000-0000-0000-0000-000000000002'), false);
SELECT set_config('rc.b', (SELECT id::text FROM public.payment_submissions WHERE note_id = '70000000-0000-0000-0000-000000000003'), false);
SELECT set_config('rc.archived', (SELECT id::text FROM public.payment_submissions WHERE note_id = current_setting('test.finance.note')::uuid AND status = 'submitted'), false);

DO $$ BEGIN
 IF has_function_privilege('authenticated', 'public.portal_crm_receipt_list(integer)', 'EXECUTE')
 OR has_function_privilege('anon', 'public.portal_crm_receipt_list(integer)', 'EXECUTE')
 OR has_function_privilege('authenticated', 'public.portal_crm_receipt_object(uuid)', 'EXECUTE')
 OR has_function_privilege('authenticated', 'public.portal_crm_decide_receipt(uuid,text,text,text,text)', 'EXECUTE')
 OR has_function_privilege('anon', 'public.portal_crm_decide_receipt(uuid,text,text,text,text)', 'EXECUTE')
 OR NOT has_function_privilege('service_role', 'public.portal_crm_decide_receipt(uuid,text,text,text,text)', 'EXECUTE')
 THEN RAISE EXCEPTION 'Receipt API privileges are wrong'; END IF;
 IF current_setting('rc.archived', true) IS NULL OR current_setting('rc.archived') = '' THEN RAISE EXCEPTION 'Archived fixture missing'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE customer_id = current_setting('tr.a')::uuid AND type = 'receipt'
  AND body = 'Senet 3/12 için ödeme bildiriminiz inceleniyor.')
 OR NOT EXISTS (SELECT 1 FROM public.staff_notifications WHERE body = 'Yeni bir ödeme bildirimi e-Demirtürk''te onay bekliyor.'
  AND data->>'note_id' = '70000000-0000-0000-0000-000000000001')
 OR NOT EXISTS (SELECT 1 FROM public.staff_notifications WHERE body = 'Yeni bir ödeme bildirimi incelemenizi bekliyor.'
  AND data->>'note_id' = '70000000-0000-0000-0000-000000000003')
 THEN RAISE EXCEPTION 'Receipt submission notifications wrong'; END IF;
END $$;

-- Eligibility: only submitted receipts on live CRM notes of the current mapping, oldest first.
SET ROLE service_role;
DO $$ DECLARE result jsonb; obj jsonb; BEGIN
 result := public.portal_crm_receipt_list();
 IF jsonb_array_length(result->'records') <> 2 OR result->>'hasMore' <> 'false'
 OR result->'records'->0->>'id' <> current_setting('rc.a1') OR result->'records'->1->>'id' <> current_setting('rc.a2')
 OR (result->'records'->0->>'amount')::numeric <> 750 OR (result->'records'->0->>'noteAmount')::numeric <> 1000
 OR result->'records'->0->>'noteNumber' <> '3' OR result->'records'->0->>'crmNoteId' <> 'r1'
 OR result->'records'->0->>'crmPlanId' <> '60000000-0000-0000-0000-000000000001'
 OR result->'records'->0->>'contractNumber' <> 'CRM-0001' OR result->'records'->0->>'customerName' <> 'Ayşe Aktarım'
 OR result->'records'->0->>'method' <> 'bank_transfer' OR result->'records'->0->>'dueDate' <> '2027-01-10'
 OR result->'records'->0->>'submittedAt' IS NULL
 THEN RAISE EXCEPTION 'Receipt list wrong: %', result; END IF;
 result := public.portal_crm_receipt_list(1);
 IF jsonb_array_length(result->'records') <> 1 OR result->>'hasMore' <> 'true' THEN RAISE EXCEPTION 'Receipt paging wrong'; END IF;
 obj := public.portal_crm_receipt_object(current_setting('rc.a1')::uuid);
 IF obj->>'contentType' <> 'application/pdf' OR obj->>'path' <> current_setting('tr.a') || '/r1.pdf' THEN RAISE EXCEPTION 'Receipt object wrong: %', obj; END IF;
 IF public.portal_crm_receipt_object(current_setting('rc.a2')::uuid)->>'contentType' <> 'image/png' THEN RAISE EXCEPTION 'Content type fallback wrong'; END IF;
 IF public.portal_crm_receipt_object(current_setting('rc.b')::uuid) IS NOT NULL
 OR public.portal_crm_receipt_object(current_setting('rc.archived')::uuid) IS NOT NULL
 THEN RAISE EXCEPTION 'Non-CRM or archived receipt exposed to the CRM'; END IF;
END $$;
RESET ROLE;

-- The app's staff path can no longer decide CRM receipts; non-CRM receipts work as before.
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000005', false);
DO $$ BEGIN
 BEGIN UPDATE public.payment_submissions SET status = 'approved' WHERE id = current_setting('rc.a1')::uuid;
  RAISE EXCEPTION 'Staff approved a CRM receipt in the app';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE public.payment_submissions SET status = 'rejected', rejection_reason = 'x' WHERE id = current_setting('rc.a1')::uuid;
  RAISE EXCEPTION 'Staff rejected a CRM receipt in the app';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE public.payment_submissions SET status = 'approved' WHERE id = current_setting('rc.b')::uuid;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT status FROM public.payment_submissions WHERE id = current_setting('rc.a1')::uuid) <> 'submitted'
 OR (SELECT status FROM public.promissory_notes WHERE id = '70000000-0000-0000-0000-000000000003') <> 'paid'
 OR NOT EXISTS (SELECT 1 FROM public.notifications WHERE customer_id = current_setting('tr.b')::uuid AND type = 'approved'
  AND body = 'Senet B-001 ödemeniz onaylandı.')
 THEN RAISE EXCEPTION 'Non-CRM receipt flow changed'; END IF;
 UPDATE public.crm_finance_links SET last_attempt_at = now() WHERE customer_id = current_setting('tr.a')::uuid;
END $$;

-- CRM decisions: validation, idempotency, already_decided, notifications, no direct "paid".
SET ROLE service_role;
DO $$ BEGIN
 BEGIN PERFORM public.portal_crm_decide_receipt(current_setting('rc.a1')::uuid, 'approved', NULL, NULL, 'Muhasebe');
  RAISE EXCEPTION 'Approval without collection id accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM public.portal_crm_decide_receipt(current_setting('rc.a1')::uuid, 'rejected', '  ', NULL, 'Muhasebe');
  RAISE EXCEPTION 'Rejection without reason accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM public.portal_crm_decide_receipt(current_setting('rc.a1')::uuid, 'approved', NULL, 'COL-1', '');
  RAISE EXCEPTION 'Decision without reviewer accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM public.portal_crm_decide_receipt(current_setting('rc.b')::uuid, 'approved', NULL, 'COL-9', 'Muhasebe');
  RAISE EXCEPTION 'CRM decided a non-CRM receipt';
 EXCEPTION WHEN no_data_found THEN NULL; END;
 BEGIN PERFORM public.portal_crm_decide_receipt(current_setting('rc.archived')::uuid, 'rejected', 'x', NULL, 'Muhasebe');
  RAISE EXCEPTION 'CRM decided an archived receipt';
 EXCEPTION WHEN no_data_found THEN NULL; END;
 IF public.portal_crm_decide_receipt(current_setting('rc.a1')::uuid, 'approved', NULL, ' COL-1 ', 'Muhasebe Kişisi') <> 'approved'
 OR public.portal_crm_decide_receipt(current_setting('rc.a1')::uuid, 'approved', NULL, 'COL-1', 'Muhasebe Kişisi') <> 'approved'
 THEN RAISE EXCEPTION 'Approval not idempotent'; END IF;
 BEGIN PERFORM public.portal_crm_decide_receipt(current_setting('rc.a1')::uuid, 'rejected', 'Geç kaldı', NULL, 'Muhasebe');
  RAISE EXCEPTION 'Changed decision accepted';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
 IF public.portal_crm_receipt_object(current_setting('rc.a1')::uuid) IS NOT NULL THEN RAISE EXCEPTION 'Decided receipt still downloadable'; END IF;
 IF public.portal_crm_decide_receipt(current_setting('rc.a2')::uuid, 'rejected', 'Tutar okunmuyor.', NULL, 'Muhasebe Kişisi') <> 'rejected'
 THEN RAISE EXCEPTION 'Rejection failed'; END IF;
 IF jsonb_array_length(public.portal_crm_receipt_list()->'records') <> 0 THEN RAISE EXCEPTION 'Decided receipts still listed'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.payment_submissions WHERE id = current_setting('rc.a1')::uuid AND status = 'approved'
  AND reviewed_at IS NOT NULL AND reviewed_by IS NULL AND crm_collection_id = 'COL-1' AND crm_reviewer_name = 'Muhasebe Kişisi'
  AND rejection_reason IS NULL)
 THEN RAISE EXCEPTION 'Approval not stored'; END IF;
 IF (SELECT status FROM public.promissory_notes WHERE id = '70000000-0000-0000-0000-000000000001') <> 'verifying'
 THEN RAISE EXCEPTION 'CRM note was marked paid without the CRM snapshot'; END IF;
 IF (SELECT last_attempt_at FROM public.crm_finance_links WHERE customer_id = current_setting('tr.a')::uuid) IS NOT NULL
 THEN RAISE EXCEPTION 'Finance sync was not nudged'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE customer_id = current_setting('tr.a')::uuid AND type = 'approved'
  AND body = 'Senet 3/12 ödemeniz onaylandı. Ödeme bilgileriniz kısa süre içinde güncellenecek.')
 THEN RAISE EXCEPTION 'Approval notification missing'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.payment_submissions WHERE id = current_setting('rc.a2')::uuid AND status = 'rejected'
  AND rejection_reason = 'Tutar okunmuyor.' AND crm_collection_id IS NULL)
 OR (SELECT status FROM public.promissory_notes WHERE id = '70000000-0000-0000-0000-000000000002') <> 'pending'
 OR NOT EXISTS (SELECT 1 FROM public.notifications WHERE customer_id = current_setting('tr.a')::uuid AND type = 'rejected'
  AND title = 'Dekontunuz incelendi' AND body = 'Tutar okunmuyor.')
 THEN RAISE EXCEPTION 'Rejection not stored'; END IF;
 IF (SELECT count(*) FROM public.notifications WHERE customer_id = current_setting('tr.a')::uuid AND type = 'approved') <> 1
 THEN RAISE EXCEPTION 'Idempotent approval notified twice'; END IF;
END $$;
