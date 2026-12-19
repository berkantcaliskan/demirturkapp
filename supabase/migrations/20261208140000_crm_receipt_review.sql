-- Receipts (dekont) for CRM-linked notes are approved in e-Demirtürk; Mobil only displays.
-- The CRM reaches these service_role-only RPCs through the crm-receipts Edge Function.
BEGIN;

ALTER TABLE public.payment_submissions
 ADD COLUMN crm_collection_id text CHECK (crm_collection_id IS NULL OR char_length(crm_collection_id) BETWEEN 1 AND 100),
 ADD COLUMN crm_reviewer_name text CHECK (crm_reviewer_name IS NULL OR char_length(crm_reviewer_name) BETWEEN 1 AND 120);

-- A note is CRM-controlled while it belongs to a live (not archived) CRM mapping.
CREATE FUNCTION portal_private.note_is_crm_controlled(p_note_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
 SELECT EXISTS (SELECT 1 FROM public.promissory_notes n WHERE n.id = p_note_id AND n.crm_plan_id IS NOT NULL AND NOT n.crm_archived)
$$;
REVOKE ALL ON FUNCTION portal_private.note_is_crm_controlled(uuid) FROM PUBLIC, anon, authenticated;

-- Submissions the CRM may review: CRM-controlled note that is still part of the customer's current mapping.
CREATE VIEW portal_private.crm_receipt_submissions AS
 SELECT s.id, s.status, s.submitted_at, s.payment_method, s.receipt_object_path, s.customer_id,
  c.full_name AS customer_name, c.contract_number, n.crm_plan_id, n.crm_note_id, n.installment_index,
  n.amount AS note_amount, n.crm_paid_amount, n.due_date
 FROM public.payment_submissions s
 JOIN public.promissory_notes n ON n.id = s.note_id AND n.customer_id = s.customer_id
 JOIN public.customers c ON c.id = s.customer_id
 JOIN public.crm_finance_links l ON l.customer_id = n.customer_id AND n.crm_plan_id = ANY(l.plan_ids)
 WHERE n.crm_plan_id IS NOT NULL AND NOT n.crm_archived;
REVOKE ALL ON portal_private.crm_receipt_submissions FROM PUBLIC, anon, authenticated, service_role;

-- Staff in the app (direct update, delegated account action or any other path) can no longer
-- decide receipts of CRM-controlled notes. Only portal_crm_decide_receipt sets the flag.
CREATE OR REPLACE FUNCTION public.validate_payment_submission()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
declare note_state public.note_status;
begin
  if tg_op = 'INSERT' then
    if new.customer_id is distinct from (select public.current_customer_id()) then
      raise exception 'A linked customer session is required' using errcode = '42501';
    end if;
    select n.status into note_state from public.promissory_notes n
      where n.id = new.note_id and n.customer_id = new.customer_id for update;
    if note_state is null or note_state not in ('pending', 'overdue') then
      raise exception 'This note cannot receive a receipt';
    end if;
    if split_part(new.receipt_object_path, '/', 1) <> new.customer_id::text
      or not exists (select 1 from storage.objects o
        where o.bucket_id = 'payment-receipts' and o.name = new.receipt_object_path) then
      raise exception 'A receipt uploaded for this customer is required';
    end if;
    return new;
  end if;

  if portal_private.note_is_crm_controlled(new.note_id)
    and coalesce(current_setting('portal.crm_receipt_decision', true), '') <> 'on' then
    raise exception 'Bu dekont e-Demirtürk''te onaylanır.' using errcode = '42501';
  end if;
  if new.status not in ('approved', 'rejected') or old.status <> 'submitted' then
    raise exception 'This receipt has already been reviewed or the decision is invalid';
  end if;
  -- CRM decisions record the CRM reviewer's name instead of a Mobil profile.
  new.reviewed_by := case when coalesce(current_setting('portal.crm_receipt_decision', true), '') = 'on' then null else (select auth.uid()) end;
  new.reviewed_at := pg_catalog.now();
  return new;
end;
$function$;

-- Customer notifications: readable labels for CRM notes (not the internal CRM-<uuid>-<id>
-- number) and no direct "paid" for CRM notes; the next CRM snapshot sets the note state.
CREATE OR REPLACE FUNCTION public.notify_payment_submission_change()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
declare note_label text; crm_note boolean;
begin
  select case when n.crm_plan_id is not null then n.installment_index::text || '/' || n.total_installments::text else n.note_number end,
    n.crm_plan_id is not null and not n.crm_archived
    into note_label, crm_note from public.promissory_notes n where n.id = new.note_id;
  if tg_op = 'INSERT' then
    update public.promissory_notes set status = 'verifying' where id = new.note_id;
    insert into public.notifications(customer_id, title, body, type)
    values (new.customer_id, 'Dekontunuz alındı', 'Senet ' || note_label || ' için ödeme bildiriminiz inceleniyor.', 'receipt');
  elsif new.status is distinct from old.status then
    if new.status = 'approved' then
      if crm_note then
        insert into public.notifications(customer_id, title, body, type)
        values (new.customer_id, 'Ödemeniz onaylandı',
          'Senet ' || note_label || ' ödemeniz onaylandı. Ödeme bilgileriniz kısa süre içinde güncellenecek.', 'approved');
      else
        update public.promissory_notes set status = 'paid', paid_at = coalesce(paid_at, now()) where id = new.note_id;
        insert into public.notifications(customer_id, title, body, type)
        values (new.customer_id, 'Ödemeniz onaylandı', 'Senet ' || note_label || ' ödemeniz onaylandı.', 'approved');
      end if;
    elsif new.status = 'rejected' then
      update public.promissory_notes
      set status = case when due_date < current_date then 'overdue'::public.note_status else 'pending'::public.note_status end
      where id = new.note_id;
      insert into public.notifications(customer_id, title, body, type)
      values (new.customer_id, 'Dekontunuz incelendi', coalesce(new.rejection_reason, 'Lütfen dekontunuzu kontrol edin.'), 'rejected');
    end if;
  end if;
  return new;
end;
$function$;

-- Mobil staff are still informed, but told where the decision is made.
CREATE OR REPLACE FUNCTION public.notify_staff_receipt()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
declare recipient record; crm_note boolean := portal_private.note_is_crm_controlled(new.note_id);
begin
  for recipient in select p.id from public.profiles p
    where p.staff_role in ('accounting','management') or (p.role='admin' and p.staff_role is null)
  loop
    insert into public.staff_notifications(staff_user_id,title,body,data)
      values(recipient.id,'İncelenecek dekont var',
        case when crm_note then 'Yeni bir ödeme bildirimi e-Demirtürk''te onay bekliyor.'
          else 'Yeni bir ödeme bildirimi incelemenizi bekliyor.' end,
        jsonb_build_object('type','receipt','note_id',new.note_id));
  end loop;
  return new;
end;
$function$;

CREATE FUNCTION public.portal_crm_receipt_list(p_limit integer DEFAULT 100) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE lim integer := least(greatest(coalesce(p_limit, 100), 1), 100); records jsonb; total integer;
BEGIN
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'id', r.id, 'submittedAt', r.submitted_at, 'amount', round(r.note_amount - coalesce(r.crm_paid_amount, 0), 2),
   'method', r.payment_method, 'customerName', r.customer_name, 'contractNumber', r.contract_number,
   'crmPlanId', r.crm_plan_id, 'crmNoteId', r.crm_note_id, 'noteNumber', r.installment_index,
   'noteAmount', r.note_amount, 'dueDate', to_char(r.due_date, 'YYYY-MM-DD')) ORDER BY r.submitted_at, r.id), '[]'::jsonb)
 INTO records
 FROM (SELECT * FROM portal_private.crm_receipt_submissions WHERE status = 'submitted' ORDER BY submitted_at, id LIMIT lim) r;
 SELECT count(*) INTO total FROM (SELECT 1 FROM portal_private.crm_receipt_submissions WHERE status = 'submitted' LIMIT lim + 1) x;
 RETURN jsonb_build_object('records', records, 'hasMore', total > lim);
END $$;
REVOKE ALL ON FUNCTION public.portal_crm_receipt_list(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.portal_crm_receipt_list(integer) TO service_role;

-- Storage path + content type of a listed (still submitted) receipt, or NULL.
CREATE FUNCTION public.portal_crm_receipt_object(p_id uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
 SELECT jsonb_build_object('path', r.receipt_object_path, 'contentType', coalesce(nullif(o.metadata->>'mimetype', ''),
   CASE lower(substring(r.receipt_object_path FROM '\.([A-Za-z0-9]+)$'))
    WHEN 'pdf' THEN 'application/pdf' WHEN 'png' THEN 'image/png' WHEN 'jpg' THEN 'image/jpeg' WHEN 'jpeg' THEN 'image/jpeg'
    WHEN 'heic' THEN 'image/heic' WHEN 'webp' THEN 'image/webp' ELSE 'application/octet-stream' END))
 FROM portal_private.crm_receipt_submissions r
 JOIN storage.objects o ON o.bucket_id = 'payment-receipts' AND o.name = r.receipt_object_path
 WHERE r.id = p_id AND r.status = 'submitted'
$$;
REVOKE ALL ON FUNCTION public.portal_crm_receipt_object(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.portal_crm_receipt_object(uuid) TO service_role;

-- Idempotent decision. Errors: invalid_request (22023), receipt_not_found (P0002), already_decided (55000).
CREATE FUNCTION public.portal_crm_decide_receipt(p_id uuid, p_decision text, p_reason text, p_collection_id text, p_reviewer text)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE current_status text; customer uuid; reason text := btrim(coalesce(p_reason, ''));
 collection text := btrim(coalesce(p_collection_id, '')); reviewer text := btrim(coalesce(p_reviewer, ''));
BEGIN
 IF p_id IS NULL OR p_decision IS NULL OR p_decision NOT IN ('approved', 'rejected')
  OR char_length(reviewer) NOT BETWEEN 1 AND 120
  OR (p_decision = 'approved' AND char_length(collection) NOT BETWEEN 1 AND 100)
  OR (p_decision = 'rejected' AND char_length(reason) NOT BETWEEN 1 AND 300)
 THEN RAISE EXCEPTION 'invalid_request' USING ERRCODE = '22023'; END IF;
 SELECT s.status, s.customer_id INTO current_status, customer FROM public.payment_submissions s
 WHERE s.id = p_id AND EXISTS (SELECT 1 FROM portal_private.crm_receipt_submissions r WHERE r.id = s.id)
 FOR UPDATE OF s;
 IF NOT FOUND THEN RAISE EXCEPTION 'receipt_not_found' USING ERRCODE = 'P0002'; END IF;
 IF current_status = p_decision THEN RETURN current_status; END IF;
 IF current_status <> 'submitted' THEN RAISE EXCEPTION 'already_decided' USING ERRCODE = '55000'; END IF;
 PERFORM set_config('portal.crm_receipt_decision', 'on', true);
 UPDATE public.payment_submissions SET status = p_decision,
  rejection_reason = CASE WHEN p_decision = 'rejected' THEN reason END,
  crm_collection_id = CASE WHEN p_decision = 'approved' THEN collection END,
  crm_reviewer_name = reviewer
 WHERE id = p_id;
 PERFORM set_config('portal.crm_receipt_decision', 'off', true);
 -- Let the next worker run import the CRM snapshot that now contains this collection.
 IF p_decision = 'approved' THEN
  UPDATE public.crm_finance_links SET last_attempt_at = NULL WHERE customer_id = customer;
 END IF;
 RETURN p_decision;
END $$;
REVOKE ALL ON FUNCTION public.portal_crm_decide_receipt(uuid, text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.portal_crm_decide_receipt(uuid, text, text, text, text) TO service_role;

NOTIFY pgrst, 'reload schema';
COMMIT;
