-- CRM (e-Demirtürk) -> Mobil automatic customer transfer.
-- A customer record saved in the CRM (person, contract, payment plans) arrives here through the
-- crm-finance-worker feed and waits. No Mobil account is created. When the customer registers,
-- the record is linked only if BOTH the account phone and the T.C./tax number match, because
-- registration has no SMS check; otherwise accounting links it manually.
BEGIN;

CREATE TABLE public.crm_customer_transfers (
 record_id uuid PRIMARY KEY,
 seq bigint NOT NULL CHECK (seq > 0),
 full_name text NOT NULL CHECK (char_length(btrim(full_name)) BETWEEN 1 AND 200),
 -- '' until the CRM record has a T.C./tax number; such a record can only be linked by staff.
 national_id text NOT NULL CHECK (national_id ~ '^([0-9]{10,11})?$'),
 -- Same normalised form as customers.phone: +905XXXXXXXXX
 phone text NOT NULL CHECK (phone ~ '^\+905[0-9]{9}$'),
 contract_number text NOT NULL DEFAULT '' CHECK (char_length(contract_number) <= 40 AND contract_number = btrim(contract_number)),
 project_name text NOT NULL DEFAULT '' CHECK (char_length(project_name) <= 200),
 unit_label text NOT NULL DEFAULT '' CHECK (char_length(unit_label) <= 120),
 plan_ids uuid[] NOT NULL DEFAULT '{}' CHECK (cardinality(plan_ids) <= 50),
 document jsonb,
 document_attempt_at timestamptz,
 -- The record was deleted in the CRM after it had been linked; the customer keeps what was linked.
 removed boolean NOT NULL DEFAULT false,
 received_at timestamptz NOT NULL DEFAULT now(),
 customer_id uuid REFERENCES public.customers(id) ON DELETE RESTRICT,
 linked_at timestamptz,
 link_method text CHECK (link_method IN ('auto', 'staff')),
 linked_by uuid REFERENCES public.profiles(id),
 failed_claims integer NOT NULL DEFAULT 0 CHECK (failed_claims >= 0),
 locked_until timestamptz,
 review_reason text CHECK (review_reason IN ('contract_number_conflict', 'plan_owned', 'too_many_plans', 'identity_missing',
  'customer_has_contract', 'account_phone_mismatch', 'staff_account', 'customer_missing', 'transfer_changed')),
 CONSTRAINT crm_transfer_link_state CHECK ((customer_id IS NULL) = (linked_at IS NULL) AND (customer_id IS NULL) = (link_method IS NULL))
);
CREATE INDEX crm_transfers_identity ON public.crm_customer_transfers(phone, national_id);
CREATE INDEX crm_transfers_customer ON public.crm_customer_transfers(customer_id);
CREATE INDEX crm_transfers_contract_number ON public.crm_customer_transfers(contract_number);
CREATE INDEX crm_transfers_linked_by ON public.crm_customer_transfers(linked_by);

CREATE TABLE portal_private.crm_transfer_feed_cursor (
 singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
 last_seq bigint NOT NULL DEFAULT 0 CHECK (last_seq >= 0),
 updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO portal_private.crm_transfer_feed_cursor(singleton) VALUES (true);

ALTER TABLE public.crm_customer_transfers ENABLE ROW LEVEL SECURITY;
ALTER TABLE portal_private.crm_transfer_feed_cursor ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.crm_customer_transfers, portal_private.crm_transfer_feed_cursor FROM PUBLIC, anon, authenticated;

-- CRM contract file currently stored for the customer ("<document id>:<revision>"); NULL = uploaded in Mobil.
ALTER TABLE public.customer_contract_documents ADD COLUMN crm_document_key text;

-- Distinguish automatic and staff-initiated mapping changes in the existing audit trail.
ALTER TABLE portal_private.crm_finance_link_audit
 ADD COLUMN source text NOT NULL DEFAULT 'staff'
 CHECK (source IN ('staff', 'crm_auto_claim', 'crm_auto_attach', 'crm_staff_transfer'));

-- Contracts are no longer approved in the app: the notification only says that the information arrived.
CREATE OR REPLACE FUNCTION public.notify_contract_approval()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
 IF NEW.auth_user_id IS NULL OR NEW.contract_number IS NULL OR NEW.contract_status <> 'approved' THEN RETURN NEW; END IF;
 IF TG_OP = 'UPDATE' AND OLD.auth_user_id IS NOT DISTINCT FROM NEW.auth_user_id
  AND OLD.contract_number IS NOT DISTINCT FROM NEW.contract_number AND OLD.contract_status = 'approved' THEN RETURN NEW; END IF;
 INSERT INTO public.notifications(customer_id, title, body, type, data, event_key)
 VALUES (NEW.id, 'Sözleşmeniz hesabınızda', 'Sözleşme, proje ve ödeme bilgilerinizi inceleyebilirsiniz.', 'contract',
  jsonb_build_object('customer_id', NEW.id), 'contract:' || NEW.auth_user_id::text || ':' || NEW.contract_number)
 ON CONFLICT (event_key) DO NOTHING;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.notify_contract_approval() FROM PUBLIC, anon, authenticated;

-- A record is open while nobody with a live account owns it. Deleting an account keeps the business
-- record, so a customer who registers again can claim it again.
CREATE FUNCTION portal_private.crm_transfer_open(p_customer_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
 SELECT p_customer_id IS NULL OR EXISTS (SELECT 1 FROM public.customers c WHERE c.id = p_customer_id AND c.auth_user_id IS NULL)
$$;
REVOKE ALL ON FUNCTION portal_private.crm_transfer_open(uuid) FROM PUBLIC, anon, authenticated;

-- Writes everything the customer's linked CRM records say to the Mobil customer: person, contract, project, plans.
-- Never granted to any API role. Returns 'linked' or a review reason without changing anything.
CREATE FUNCTION portal_private.crm_apply_customer(p_customer_id uuid, p_actor uuid, p_source text, p_released uuid[])
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE c public.customers%ROWTYPE; main public.crm_customer_transfers%ROWTYPE; wanted uuid[]; existing uuid[]; merged uuid[]; number text; nid text;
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
 PERFORM set_config('portal.crm_transfer_link', 'on', true);
 UPDATE public.customers SET contract_number = number, full_name = main.full_name, national_or_tax_id = coalesce(nid, national_or_tax_id),
  project_name = coalesce(nullif(main.project_name, ''), project_name), unit_label = coalesce(nullif(main.unit_label, ''), unit_label),
  contract_status = 'approved' WHERE id = c.id;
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

-- Moves the CRM side of a deleted account (notes, receipts, plans, contract) to the same person's new account.
CREATE FUNCTION portal_private.crm_move_customer(p_old uuid, p_new uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
 PERFORM set_config('portal.crm_finance_sync', 'on', true);
 UPDATE public.payment_submissions s SET customer_id = p_new FROM public.promissory_notes n
  WHERE n.id = s.note_id AND n.customer_id = p_old AND n.crm_plan_id IS NOT NULL;
 UPDATE public.promissory_notes SET customer_id = p_new WHERE customer_id = p_old AND crm_plan_id IS NOT NULL;
 PERFORM set_config('portal.crm_finance_sync', 'off', true);
 DELETE FROM public.customer_finance_snapshots WHERE customer_id = p_old;
 DELETE FROM public.crm_finance_links WHERE customer_id = p_old;
 UPDATE portal_private.crm_plan_owners SET customer_id = p_new WHERE customer_id = p_old;
 UPDATE public.customer_contract_documents SET customer_id = p_new WHERE customer_id = p_old AND crm_document_key IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM public.customer_contract_documents d WHERE d.customer_id = p_new);
 PERFORM set_config('portal.crm_transfer_link', 'on', true);
 UPDATE public.customers SET contract_number = NULL WHERE id = p_old;
 PERFORM set_config('portal.crm_transfer_link', 'off', true);
 UPDATE public.crm_customer_transfers SET customer_id = NULL, linked_at = NULL, link_method = NULL, linked_by = NULL WHERE customer_id = p_old;
END $$;
REVOKE ALL ON FUNCTION portal_private.crm_move_customer(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- Shared linking step; callers do their own authorisation. Returns 'linked' or a review reason; on a reason nothing is changed.
CREATE FUNCTION portal_private.crm_attach_transfers(p_customer_id uuid, p_record_ids uuid[], p_actor uuid, p_method text, p_source text)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE c public.customers%ROWTYPE; previous uuid; outcome text;
BEGIN
 IF p_method NOT IN ('auto', 'staff') OR coalesce(cardinality(p_record_ids), 0) = 0 THEN RETURN 'transfer_changed'; END IF;
 SELECT * INTO c FROM public.customers WHERE id = p_customer_id FOR UPDATE;
 IF c.id IS NULL OR c.auth_user_id IS NULL OR c.is_demo THEN RETURN 'customer_missing'; END IF;
 IF EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = c.auth_user_id AND (p.role = 'admin'::public.app_role OR p.staff_role IS NOT NULL))
 THEN RETURN 'staff_account'; END IF;
 PERFORM 1 FROM public.crm_customer_transfers WHERE record_id = ANY(p_record_ids) ORDER BY record_id FOR UPDATE;
 IF (SELECT count(*) FROM public.crm_customer_transfers WHERE record_id = ANY(p_record_ids) AND NOT removed AND portal_private.crm_transfer_open(customer_id))
  <> (SELECT count(DISTINCT x) FROM unnest(p_record_ids) x) THEN RETURN 'transfer_changed'; END IF;
 IF c.contract_number IS NOT NULL AND p_method = 'auto' AND NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE customer_id = p_customer_id)
 THEN RETURN 'customer_has_contract'; END IF;
 BEGIN
  FOR previous IN SELECT DISTINCT customer_id FROM public.crm_customer_transfers WHERE record_id = ANY(p_record_ids) AND customer_id IS NOT NULL LOOP
   PERFORM portal_private.crm_move_customer(previous, p_customer_id);
  END LOOP;
  UPDATE public.crm_customer_transfers SET customer_id = p_customer_id, linked_at = now(), link_method = p_method,
   linked_by = p_actor, failed_claims = 0, locked_until = NULL, review_reason = NULL WHERE record_id = ANY(p_record_ids);
  outcome := portal_private.crm_apply_customer(p_customer_id, p_actor, p_source, NULL);
  IF outcome <> 'linked' THEN RAISE EXCEPTION USING ERRCODE = 'P0999', MESSAGE = outcome; END IF;
 EXCEPTION WHEN SQLSTATE 'P0999' THEN RETURN SQLERRM;
 END;
 RETURN 'linked';
END $$;
REVOKE ALL ON FUNCTION portal_private.crm_attach_transfers(uuid, uuid[], uuid, text, text) FROM PUBLIC, anon, authenticated;

-- Mobil-issued numbers (S/YYYY######) skip numbers reserved by CRM transfers, and a
-- CRM number on a linked customer cannot be overwritten outside the transfer functions.
CREATE FUNCTION portal_private.guard_crm_contract_numbers() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_year integer; serial integer;
BEGIN
 IF current_setting('portal.crm_transfer_link', true) = 'on' THEN RETURN NEW; END IF;
 IF TG_TABLE_NAME = 'customers' AND TG_OP = 'UPDATE' AND OLD.contract_number IS NOT NULL
  AND NEW.contract_number IS DISTINCT FROM OLD.contract_number
  AND EXISTS (SELECT 1 FROM public.crm_customer_transfers t WHERE t.customer_id = OLD.id AND t.contract_number = OLD.contract_number)
 THEN RAISE EXCEPTION 'CRM sözleşme numarası e-Demirtürk tarafından yönetiliyor.' USING ERRCODE = '42501'; END IF;
 IF NEW.contract_number IS NULL OR (TG_OP = 'UPDATE' AND NEW.contract_number IS NOT DISTINCT FROM OLD.contract_number)
  OR NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers t WHERE t.contract_number = NEW.contract_number) THEN RETURN NEW; END IF;
 -- Linking an already issued pending contract keeps its printed number; the CRM claim reports the conflict instead.
 IF TG_TABLE_NAME = 'customers' AND EXISTS (SELECT 1 FROM public.pending_contract_records p WHERE p.contract_number = NEW.contract_number)
 THEN RETURN NEW; END IF;
 IF NEW.contract_number !~ '^S/[0-9]{10}$' THEN
  RAISE EXCEPTION 'Bu sözleşme numarası e-Demirtürk kaydında kullanılıyor.' USING ERRCODE = '23505';
 END IF;
 v_year := substr(NEW.contract_number, 3, 4)::integer;
 LOOP
  UPDATE public.customer_contract_counters SET last_number = last_number + 1 WHERE contract_year = v_year
   RETURNING last_number INTO serial;
  IF serial IS NULL OR serial > 999999 THEN RAISE EXCEPTION 'The contract sequence for % is full', v_year; END IF;
  NEW.contract_number := 'S/' || v_year::text || lpad(serial::text, 6, '0');
  EXIT WHEN NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers t WHERE t.contract_number = NEW.contract_number)
   AND NOT EXISTS (SELECT 1 FROM public.customers c WHERE c.contract_number = NEW.contract_number)
   AND NOT EXISTS (SELECT 1 FROM public.pending_contract_records p WHERE p.contract_number = NEW.contract_number);
 END LOOP;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION portal_private.guard_crm_contract_numbers() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER guard_crm_contract_numbers BEFORE INSERT OR UPDATE OF contract_number ON public.customers
 FOR EACH ROW EXECUTE FUNCTION portal_private.guard_crm_contract_numbers();
CREATE TRIGGER guard_crm_contract_numbers BEFORE INSERT OR UPDATE OF contract_number ON public.pending_contract_records
 FOR EACH ROW EXECUTE FUNCTION portal_private.guard_crm_contract_numbers();

CREATE FUNCTION portal_private.crm_feed_record_valid(r jsonb) RETURNS boolean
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
  OR jsonb_typeof(r->'planIds') IS DISTINCT FROM 'array' THEN RETURN false; END IF;
 IF jsonb_array_length(r->'planIds') > 50
  OR EXISTS (SELECT 1 FROM jsonb_array_elements(r->'planIds') x WHERE jsonb_typeof(x) <> 'string' OR (x #>> '{}') !~* uuid_format) THEN RETURN false; END IF;
 d := r->'document';
 RETURN d IS NOT NULL AND (jsonb_typeof(d) = 'null' OR coalesce(jsonb_typeof(d) = 'object' AND (d->>'id') ~* uuid_format
  AND jsonb_typeof(d->'revision') = 'number' AND (d->>'revision') ~ '^[0-9]{1,9}$' AND char_length(btrim(d->>'name')) BETWEEN 1 AND 160
  AND (d->>'contentType') IN ('application/pdf', 'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'), false));
END $$;
REVOKE ALL ON FUNCTION portal_private.crm_feed_record_valid(jsonb) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.portal_crm_transfer_cursor() RETURNS bigint
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
 SELECT last_seq FROM portal_private.crm_transfer_feed_cursor WHERE singleton
$$;
REVOKE ALL ON FUNCTION public.portal_crm_transfer_cursor() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.portal_crm_transfer_cursor() TO service_role;

-- Idempotent page import. The cursor the page was requested with must still be current,
-- so two overlapping worker runs cannot skip or reorder pages.
CREATE FUNCTION public.portal_crm_ingest_transfers(p_after bigint, p_records jsonb) RETURNS jsonb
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
  INSERT INTO public.crm_customer_transfers AS x(record_id, seq, full_name, national_id, phone, contract_number, project_name, unit_label, plan_ids, document, review_reason)
  VALUES (rid, previous_seq, btrim(rec->>'fullName'), rec->>'nationalId', '+' || (rec->>'phone'), btrim(rec->>'contractNumber'),
   btrim(rec->>'projectName'), btrim(rec->>'unitLabel'), ARRAY(SELECT DISTINCT v::uuid FROM jsonb_array_elements_text(rec->'planIds') v ORDER BY 1),
   nullif(rec->'document', 'null'::jsonb), CASE WHEN rec->>'nationalId' = '' THEN 'identity_missing' END)
  ON CONFLICT (record_id) DO UPDATE SET seq = excluded.seq, full_name = excluded.full_name, national_id = excluded.national_id, phone = excluded.phone,
   contract_number = excluded.contract_number, project_name = excluded.project_name, unit_label = excluded.unit_label, plan_ids = excluded.plan_ids,
   document = excluded.document, document_attempt_at = CASE WHEN x.document IS DISTINCT FROM excluded.document THEN NULL ELSE x.document_attempt_at END,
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

-- Coarse status for the signed-in customer's own phone. Never returns CRM data.
CREATE FUNCTION public.my_crm_claim_status() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE actor uuid := (SELECT auth.uid()); my_phone text; c public.customers%ROWTYPE;
 is_locked boolean; open_rows boolean; reviewable boolean;
BEGIN
 IF actor IS NULL OR public.is_staff() OR NOT public.portal_account_active() THEN
  RETURN jsonb_build_object('claimable', false, 'locked', false, 'review', false);
 END IF;
 SELECT '+' || public.normalize_tr_phone(u.phone) INTO my_phone FROM auth.users u WHERE u.id = actor AND u.phone_confirmed_at IS NOT NULL;
 SELECT * INTO c FROM public.customers WHERE auth_user_id = actor;
 IF my_phone IS NULL OR c.id IS NULL OR c.contract_number IS NOT NULL OR c.contract_status = 'approved' THEN
  RETURN jsonb_build_object('claimable', false, 'locked', false, 'review', false);
 END IF;
 SELECT coalesce(bool_or(locked_until > now()), false), coalesce(bool_or(review_reason IS NULL), false), coalesce(bool_or(review_reason IS NOT NULL), false)
 INTO is_locked, open_rows, reviewable
 FROM public.crm_customer_transfers WHERE phone = my_phone AND NOT removed AND portal_private.crm_transfer_open(customer_id);
 RETURN jsonb_build_object('claimable', open_rows AND NOT is_locked, 'locked', is_locked,
  'review', reviewable AND NOT open_rows AND NOT is_locked);
END $$;
REVOKE ALL ON FUNCTION public.my_crm_claim_status() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_crm_claim_status() TO authenticated;

-- Customer self-service link (called right after registration). The phone always comes from the caller's auth phone.
CREATE FUNCTION public.claim_crm_contract(p_national_id text) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE actor uuid := (SELECT auth.uid()); my_phone text; c public.customers%ROWTYPE; nid text; records uuid[]; outcome text;
BEGIN
 IF actor IS NULL OR public.is_staff() OR NOT public.portal_account_active()
 THEN RAISE EXCEPTION 'Customer session required' USING ERRCODE = '42501'; END IF;
 SELECT '+' || public.normalize_tr_phone(u.phone) INTO my_phone FROM auth.users u WHERE u.id = actor AND u.phone_confirmed_at IS NOT NULL;
 SELECT * INTO c FROM public.customers WHERE auth_user_id = actor;
 IF my_phone IS NULL OR my_phone !~ '^\+905[0-9]{9}$' OR c.id IS NULL THEN RETURN 'not_found'; END IF;
 -- Serialise concurrent attempts for the same phone.
 PERFORM 1 FROM public.crm_customer_transfers WHERE phone = my_phone ORDER BY record_id FOR UPDATE;
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE phone = my_phone AND NOT removed AND portal_private.crm_transfer_open(customer_id))
 THEN RETURN 'not_found'; END IF;
 IF EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE phone = my_phone AND locked_until > now() AND portal_private.crm_transfer_open(customer_id))
 THEN RETURN 'locked'; END IF;
 nid := btrim(coalesce(p_national_id, ''));
 IF nid ~ '^[0-9]{10,11}$' THEN
  records := ARRAY(SELECT record_id FROM public.crm_customer_transfers WHERE phone = my_phone AND national_id = nid AND NOT removed
   AND portal_private.crm_transfer_open(customer_id) ORDER BY seq);
  IF cardinality(records) > 0 THEN
   outcome := portal_private.crm_attach_transfers(c.id, records, NULL, 'auto', 'crm_auto_claim');
   IF outcome = 'linked' THEN RETURN 'linked'; END IF;
   UPDATE public.crm_customer_transfers SET review_reason = outcome WHERE record_id = ANY(records);
   RETURN 'review';
  END IF;
 END IF;
 -- The record has no T.C. in the CRM yet: not the customer's mistake, accounting completes it.
 IF NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE phone = my_phone AND national_id <> '' AND NOT removed AND portal_private.crm_transfer_open(customer_id))
 THEN RETURN 'review'; END IF;
 -- Mismatch: count against every open record of this phone; five failures lock for 24 hours. An expired lock restarts the count.
 UPDATE public.crm_customer_transfers SET
  failed_claims = CASE WHEN locked_until IS NOT NULL THEN 1 ELSE failed_claims + 1 END,
  locked_until = CASE WHEN locked_until IS NULL AND failed_claims + 1 >= 5 THEN now() + interval '24 hours' END
 WHERE phone = my_phone AND portal_private.crm_transfer_open(customer_id);
 IF EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE phone = my_phone AND locked_until > now() AND portal_private.crm_transfer_open(customer_id))
 THEN RETURN 'locked'; END IF;
 RETURN 'not_found';
END $$;
REVOKE ALL ON FUNCTION public.claim_crm_contract(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_crm_contract(text) TO authenticated;

-- Finance staff: open records, locked ones first, with app accounts on the same phone.
CREATE FUNCTION public.staff_list_crm_transfers() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE result jsonb;
BEGIN
 IF NOT public.can_manage_finance() THEN RAISE EXCEPTION 'finance_forbidden' USING ERRCODE = '42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'recordId', t.record_id, 'fullName', t.full_name, 'nationalIdSuffix', right(t.national_id, 4), 'phone', t.phone,
  'contractNumber', t.contract_number, 'projectName', t.project_name, 'unitLabel', t.unit_label,
  'receivedAt', t.received_at, 'failedClaims', t.failed_claims,
  'locked', coalesce(t.locked_until > now(), false), 'lockedUntil', t.locked_until, 'reviewReason', t.review_reason,
  'candidates', (SELECT coalesce(jsonb_agg(jsonb_build_object('customerId', c.id, 'fullName', c.full_name, 'phone', c.phone,
    'contractNumber', c.contract_number, 'contractStatus', c.contract_status) ORDER BY c.created_at), '[]'::jsonb)
   FROM public.customers c WHERE c.auth_user_id IS NOT NULL AND NOT c.is_demo
    AND public.normalize_tr_phone(c.phone) = public.normalize_tr_phone(t.phone)
    AND NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = c.auth_user_id AND (p.role = 'admin'::public.app_role OR p.staff_role IS NOT NULL)))
 ) ORDER BY coalesce(t.locked_until > now(), false) DESC, (t.review_reason IS NOT NULL) DESC, t.received_at DESC, t.record_id), '[]'::jsonb)
 INTO result
 FROM (SELECT * FROM public.crm_customer_transfers WHERE NOT removed AND portal_private.crm_transfer_open(customer_id)
  ORDER BY coalesce(locked_until > now(), false) DESC, (review_reason IS NOT NULL) DESC, received_at DESC, record_id LIMIT 200) t;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.staff_list_crm_transfers() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_list_crm_transfers() TO authenticated;

CREATE FUNCTION public.staff_link_crm_transfer(p_record_id uuid, p_customer_id uuid) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE outcome text;
BEGIN
 IF NOT public.can_manage_finance() THEN RAISE EXCEPTION 'finance_forbidden' USING ERRCODE = '42501'; END IF;
 outcome := portal_private.crm_attach_transfers(p_customer_id, ARRAY[p_record_id], (SELECT auth.uid()), 'staff', 'crm_staff_transfer');
 IF outcome <> 'linked' THEN RAISE EXCEPTION 'crm_transfer_%', outcome USING ERRCODE = '22023'; END IF;
 RETURN outcome;
END $$;
REVOKE ALL ON FUNCTION public.staff_link_crm_transfer(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_link_crm_transfer(uuid, uuid) TO authenticated;

-- Contract files the worker still has to copy from the CRM for linked customers. One failing file is
-- retried every two minutes and does not hold up the others.
CREATE FUNCTION public.portal_crm_pending_documents() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE result jsonb;
BEGIN
 WITH wanted AS (
  SELECT DISTINCT ON (t.customer_id) t.customer_id, t.record_id, t.document, t.document_attempt_at,
   (t.document->>'id') || ':' || (t.document->>'revision') AS key
  FROM public.crm_customer_transfers t JOIN public.customers c ON c.id = t.customer_id AND c.auth_user_id IS NOT NULL
  WHERE NOT t.removed AND t.document IS NOT NULL
  ORDER BY t.customer_id, (nullif(t.contract_number, '') IS DISTINCT FROM c.contract_number), t.seq DESC
 ), due AS (
  SELECT w.* FROM wanted w LEFT JOIN public.customer_contract_documents d ON d.customer_id = w.customer_id
  WHERE d.crm_document_key IS DISTINCT FROM w.key AND (w.document_attempt_at IS NULL OR w.document_attempt_at < now() - interval '2 minutes')
  ORDER BY w.document_attempt_at NULLS FIRST, w.customer_id LIMIT 5
 ), claimed AS (
  UPDATE public.crm_customer_transfers t SET document_attempt_at = now() FROM due WHERE t.record_id = due.record_id
  RETURNING due.customer_id, due.document
 ) SELECT coalesce(jsonb_agg(jsonb_build_object('customerId', customer_id, 'document', document)), '[]'::jsonb) INTO result FROM claimed;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.portal_crm_pending_documents() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.portal_crm_pending_documents() TO service_role;

-- Publishes an uploaded contract file. Returns the storage path of the CRM file it replaces (or NULL).
CREATE FUNCTION public.portal_crm_store_document(p_customer_id uuid, p_key text, p_path text, p_name text, p_content_type text) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE owner uuid; old public.customer_contract_documents%ROWTYPE;
BEGIN
 SELECT auth_user_id INTO owner FROM public.customers WHERE id = p_customer_id FOR UPDATE;
 IF owner IS NULL OR NOT EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE customer_id = p_customer_id)
  OR split_part(p_path, '/', 1) <> 'crm' OR split_part(p_path, '/', 2) <> p_customer_id::text
  OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'customer-contracts' AND o.name = p_path)
 THEN RAISE EXCEPTION 'crm_document_invalid' USING ERRCODE = '22023'; END IF;
 SELECT * INTO old FROM public.customer_contract_documents WHERE customer_id = p_customer_id FOR UPDATE;
 INSERT INTO public.customer_contract_documents(customer_id, storage_path, file_name, content_type, uploaded_by, crm_document_key)
 VALUES (p_customer_id, p_path, p_name, p_content_type, owner, p_key)
 ON CONFLICT (customer_id) DO UPDATE SET storage_path = excluded.storage_path, file_name = excluded.file_name,
  content_type = excluded.content_type, uploaded_by = excluded.uploaded_by, crm_document_key = excluded.crm_document_key;
 -- A no-change update wakes the customer's open app (realtime on customers), so the file appears at once.
 UPDATE public.customers SET contract_status = contract_status WHERE id = p_customer_id;
 RETURN CASE WHEN old.crm_document_key IS NOT NULL AND old.storage_path <> p_path THEN old.storage_path END;
END $$;
REVOKE ALL ON FUNCTION public.portal_crm_store_document(uuid, text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.portal_crm_store_document(uuid, text, text, text, text) TO service_role;

NOTIFY pgrst, 'reload schema';
COMMIT;
