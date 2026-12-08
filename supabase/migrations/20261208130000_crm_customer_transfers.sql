-- CRM (e-Demirtürk) -> Mobil automatic customer transfer.
-- A payment plan saved in the CRM arrives here through the crm-finance-worker feed.
-- The customer links it from the app only when BOTH the verified account phone and
-- the T.C./tax number match; otherwise accounting links it manually.
BEGIN;

CREATE TABLE public.crm_customer_transfers (
 crm_plan_id uuid PRIMARY KEY,
 revision integer NOT NULL CHECK (revision >= 0),
 full_name text NOT NULL CHECK (char_length(btrim(full_name)) BETWEEN 1 AND 200),
 national_id text NOT NULL CHECK (national_id ~ '^[0-9]{10,11}$'),
 -- Same normalised form as customers.phone: +905XXXXXXXXX
 phone text NOT NULL CHECK (phone ~ '^\+905[0-9]{9}$'),
 contract_number text NOT NULL CHECK (char_length(contract_number) BETWEEN 1 AND 40 AND contract_number = btrim(contract_number)),
 lead_id text NOT NULL DEFAULT '' CHECK (char_length(lead_id) <= 100),
 project_name text NOT NULL DEFAULT '' CHECK (char_length(project_name) <= 200),
 unit_label text NOT NULL DEFAULT '' CHECK (char_length(unit_label) <= 120),
 crm_updated_at timestamptz NOT NULL,
 received_at timestamptz NOT NULL DEFAULT now(),
 customer_id uuid REFERENCES public.customers(id) ON DELETE RESTRICT,
 linked_at timestamptz,
 link_method text CHECK (link_method IN ('auto', 'staff')),
 linked_by uuid REFERENCES public.profiles(id),
 failed_claims integer NOT NULL DEFAULT 0 CHECK (failed_claims >= 0),
 locked_until timestamptz,
 review_reason text CHECK (review_reason IN ('contract_number_conflict', 'plan_owned', 'too_many_plans',
  'customer_has_contract', 'account_phone_mismatch', 'staff_account', 'customer_missing', 'transfer_changed')),
 CONSTRAINT crm_transfer_link_state CHECK ((customer_id IS NULL) = (linked_at IS NULL) AND (customer_id IS NULL) = (link_method IS NULL))
);
CREATE INDEX crm_transfers_open_identity ON public.crm_customer_transfers(phone, national_id) WHERE customer_id IS NULL;
CREATE INDEX crm_transfers_linked_identity ON public.crm_customer_transfers(phone, national_id) WHERE customer_id IS NOT NULL;
CREATE INDEX crm_transfers_customer ON public.crm_customer_transfers(customer_id);
CREATE INDEX crm_transfers_contract_number ON public.crm_customer_transfers(contract_number);
CREATE INDEX crm_transfers_linked_by ON public.crm_customer_transfers(linked_by);

CREATE TABLE portal_private.crm_transfer_feed_cursor (
 singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
 -- Stored exactly as the CRM returned them; sent back verbatim as afterTs/afterId.
 after_ts text, after_id text,
 updated_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT crm_feed_cursor_pair CHECK ((after_ts IS NULL) = (after_id IS NULL))
);
INSERT INTO portal_private.crm_transfer_feed_cursor(singleton) VALUES (true);

ALTER TABLE public.crm_customer_transfers ENABLE ROW LEVEL SECURITY;
ALTER TABLE portal_private.crm_transfer_feed_cursor ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.crm_customer_transfers, portal_private.crm_transfer_feed_cursor FROM PUBLIC, anon, authenticated;

-- Distinguish automatic and staff-initiated mapping changes in the existing audit trail.
ALTER TABLE portal_private.crm_finance_link_audit
 ADD COLUMN source text NOT NULL DEFAULT 'staff'
 CHECK (source IN ('staff', 'crm_auto_claim', 'crm_auto_attach', 'crm_staff_transfer'));

-- Shared linking step. Never granted to any API role; callers do their own authorisation.
-- Returns 'linked' or a review reason without raising, so callers can decide what to expose.
CREATE FUNCTION portal_private.crm_attach_transfers(
 p_customer_id uuid, p_plan_ids uuid[], p_actor uuid, p_method text, p_source text
) RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
 c public.customers%ROWTYPE; first_plan public.crm_customer_transfers%ROWTYPE;
 existing uuid[]; merged uuid[]; has_crm boolean; actor uuid;
BEGIN
 IF p_method NOT IN ('auto', 'staff') OR p_plan_ids IS NULL OR cardinality(p_plan_ids) = 0 THEN RETURN 'transfer_changed'; END IF;
 SELECT * INTO c FROM public.customers WHERE id = p_customer_id FOR UPDATE;
 IF c.id IS NULL OR c.auth_user_id IS NULL OR c.is_demo THEN RETURN 'customer_missing'; END IF;
 IF EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = c.auth_user_id AND (p.role = 'admin'::public.app_role OR p.staff_role IS NOT NULL))
 THEN RETURN 'staff_account'; END IF;
 PERFORM 1 FROM public.crm_customer_transfers WHERE crm_plan_id = ANY(p_plan_ids) ORDER BY crm_plan_id FOR UPDATE;
 IF (SELECT count(*) FROM public.crm_customer_transfers WHERE crm_plan_id = ANY(p_plan_ids) AND customer_id IS NULL)
  <> (SELECT count(DISTINCT x) FROM unnest(p_plan_ids) x) THEN RETURN 'transfer_changed'; END IF;
 -- Ownership is permanent: a plan once mapped to a customer never moves to another one here.
 IF EXISTS (SELECT 1 FROM portal_private.crm_plan_owners WHERE plan_id = ANY(p_plan_ids) AND customer_id <> p_customer_id)
 THEN RETURN 'plan_owned'; END IF;
 has_crm := EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE customer_id = p_customer_id);
 IF c.contract_number IS NOT NULL AND p_method = 'auto' AND NOT has_crm THEN RETURN 'customer_has_contract'; END IF;
 SELECT plan_ids INTO existing FROM public.crm_finance_links WHERE customer_id = p_customer_id FOR UPDATE;
 merged := coalesce(existing, '{}'::uuid[])
  || ARRAY(SELECT DISTINCT x FROM unnest(p_plan_ids) x WHERE NOT x = ANY(coalesce(existing, '{}'::uuid[])) ORDER BY x);
 IF cardinality(merged) > 10 THEN RETURN 'too_many_plans'; END IF;

 IF c.contract_number IS NULL THEN
  SELECT * INTO first_plan FROM public.crm_customer_transfers WHERE crm_plan_id = ANY(p_plan_ids)
   ORDER BY crm_updated_at, crm_plan_id LIMIT 1;
  -- Never take over a number that already belongs to another Mobil customer or pending contract.
  IF EXISTS (SELECT 1 FROM public.customers WHERE contract_number = first_plan.contract_number AND id <> c.id)
   OR EXISTS (SELECT 1 FROM public.pending_contract_records WHERE contract_number = first_plan.contract_number)
  THEN RETURN 'contract_number_conflict'; END IF;
  -- validate_contract_auth_link requires a confirmed auth phone equal to customers.phone.
  IF NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id = c.auth_user_id AND u.phone_confirmed_at IS NOT NULL
   AND public.normalize_tr_phone(u.phone) = public.normalize_tr_phone(c.phone)) THEN RETURN 'account_phone_mismatch'; END IF;
  PERFORM set_config('portal.crm_transfer_link', 'on', true);
  UPDATE public.customers SET contract_number = first_plan.contract_number, full_name = first_plan.full_name,
   national_or_tax_id = first_plan.national_id,
   project_name = coalesce(nullif(first_plan.project_name, ''), project_name),
   unit_label = coalesce(nullif(first_plan.unit_label, ''), unit_label),
   contract_status = 'approved'
  WHERE id = c.id;
  PERFORM set_config('portal.crm_transfer_link', 'off', true);
 END IF;

 actor := coalesce(p_actor, c.auth_user_id);
 INSERT INTO portal_private.crm_plan_owners(plan_id, customer_id)
  SELECT DISTINCT x, p_customer_id FROM unnest(p_plan_ids) x ON CONFLICT (plan_id) DO NOTHING;
 -- A new version + cleared attempt makes the worker import the snapshot on its next run.
 INSERT INTO public.crm_finance_links(customer_id, plan_ids, linked_by) VALUES (p_customer_id, merged, actor)
  ON CONFLICT (customer_id) DO UPDATE SET plan_ids = excluded.plan_ids, linked_by = excluded.linked_by,
   linked_at = now(), version = gen_random_uuid(), last_attempt_at = NULL;
 INSERT INTO portal_private.crm_finance_link_audit(actor_id, customer_id, plan_ids, source) VALUES (actor, p_customer_id, merged, p_source);
 UPDATE public.crm_customer_transfers SET customer_id = p_customer_id, linked_at = now(), link_method = p_method,
  linked_by = p_actor, failed_claims = 0, locked_until = NULL, review_reason = NULL
 WHERE crm_plan_id = ANY(p_plan_ids);
 RETURN 'linked';
END $$;
REVOKE ALL ON FUNCTION portal_private.crm_attach_transfers(uuid, uuid[], uuid, text, text) FROM PUBLIC, anon, authenticated;

-- Mobil-issued numbers (S/YYYY######) skip numbers reserved by CRM transfers, and a
-- CRM number on a linked customer cannot be overwritten outside the transfer RPCs.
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
LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
 SELECT coalesce(
  jsonb_typeof(r) = 'object'
  AND jsonb_typeof(r->'planId') = 'string' AND (r->>'planId') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  AND jsonb_typeof(r->'revision') = 'number' AND (r->>'revision') ~ '^[0-9]{1,9}$'
  AND jsonb_typeof(r->'updatedAt') = 'string' AND (r->>'updatedAt') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+(Z|[+-][0-9]{2}:?[0-9]{2})$'
  AND char_length(r->>'updatedAt') <= 40
  AND jsonb_typeof(r->'fullName') = 'string' AND char_length(btrim(r->>'fullName')) BETWEEN 1 AND 200
  AND jsonb_typeof(r->'nationalId') = 'string' AND (r->>'nationalId') ~ '^[0-9]{10,11}$'
  AND jsonb_typeof(r->'phone') = 'string' AND (r->>'phone') ~ '^905[0-9]{9}$'
  AND jsonb_typeof(r->'contractNumber') = 'string' AND char_length(btrim(r->>'contractNumber')) BETWEEN 1 AND 40
  AND jsonb_typeof(r->'leadId') = 'string' AND char_length(r->>'leadId') <= 100
  AND jsonb_typeof(r->'projectName') = 'string' AND char_length(r->>'projectName') <= 200
  AND jsonb_typeof(r->'unitLabel') = 'string' AND char_length(r->>'unitLabel') <= 120, false)
$$;
REVOKE ALL ON FUNCTION portal_private.crm_feed_record_valid(jsonb) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.portal_crm_transfer_cursor() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
 SELECT CASE WHEN after_ts IS NULL THEN NULL ELSE jsonb_build_object('afterTs', after_ts, 'afterId', after_id) END
 FROM portal_private.crm_transfer_feed_cursor WHERE singleton
$$;
REVOKE ALL ON FUNCTION public.portal_crm_transfer_cursor() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.portal_crm_transfer_cursor() TO service_role;

-- Idempotent page import. The cursor the page was requested with must still be current,
-- so two overlapping worker runs cannot skip or reorder pages.
CREATE FUNCTION public.portal_crm_ingest_transfers(p_after_ts text, p_after_id text, p_records jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
 cur portal_private.crm_transfer_feed_cursor%ROWTYPE; rec jsonb; plan uuid; stamp timestamptz;
 t public.crm_customer_transfers%ROWTYPE; owner uuid; targets uuid[]; outcome text; written boolean;
 inserted integer := 0; updated integer := 0; unchanged integer := 0; linked integer := 0;
BEGIN
 SELECT * INTO cur FROM portal_private.crm_transfer_feed_cursor WHERE singleton FOR UPDATE;
 IF cur.after_ts IS DISTINCT FROM p_after_ts OR cur.after_id IS DISTINCT FROM p_after_id
 THEN RAISE EXCEPTION 'crm_feed_cursor_changed' USING ERRCODE = '40001'; END IF;
 IF jsonb_typeof(p_records) IS DISTINCT FROM 'array' OR jsonb_array_length(p_records) NOT BETWEEN 1 AND 50
  OR EXISTS (SELECT 1 FROM jsonb_array_elements(p_records) r WHERE NOT portal_private.crm_feed_record_valid(r))
  OR (SELECT count(DISTINCT lower(r->>'planId')) FROM jsonb_array_elements(p_records) r) <> jsonb_array_length(p_records)
 THEN RAISE EXCEPTION 'crm_feed_invalid' USING ERRCODE = '22023'; END IF;

 FOR rec IN SELECT r FROM jsonb_array_elements(p_records) WITH ORDINALITY AS e(r, i) ORDER BY i LOOP
  plan := (rec->>'planId')::uuid;
  stamp := (rec->>'updatedAt')::timestamptz;
  IF stamp > now() + interval '5 minutes' THEN RAISE EXCEPTION 'crm_feed_invalid' USING ERRCODE = '22023'; END IF;
  written := NULL;
  INSERT INTO public.crm_customer_transfers(crm_plan_id, revision, full_name, national_id, phone, contract_number,
   lead_id, project_name, unit_label, crm_updated_at)
  VALUES (plan, (rec->>'revision')::integer, btrim(rec->>'fullName'), rec->>'nationalId', '+' || (rec->>'phone'),
   btrim(rec->>'contractNumber'), rec->>'leadId', btrim(rec->>'projectName'), btrim(rec->>'unitLabel'), stamp)
  ON CONFLICT (crm_plan_id) DO UPDATE SET revision = excluded.revision, full_name = excluded.full_name,
   national_id = excluded.national_id, phone = excluded.phone, contract_number = excluded.contract_number,
   lead_id = excluded.lead_id, project_name = excluded.project_name, unit_label = excluded.unit_label,
   crm_updated_at = excluded.crm_updated_at, received_at = now(), review_reason = NULL
  WHERE public.crm_customer_transfers.revision < excluded.revision
  RETURNING (xmax = 0) INTO written;
  IF written IS NULL THEN unchanged := unchanged + 1; CONTINUE; END IF;
  IF written THEN inserted := inserted + 1; ELSE updated := updated + 1; END IF;

  SELECT * INTO t FROM public.crm_customer_transfers WHERE crm_plan_id = plan FOR UPDATE;
  IF t.customer_id IS NOT NULL THEN CONTINUE; END IF;
  -- A plan already mapped by staff through the finance bridge stays with that customer.
  SELECT customer_id INTO owner FROM portal_private.crm_plan_owners WHERE plan_id = plan;
  IF owner IS NOT NULL THEN
   UPDATE public.crm_customer_transfers SET customer_id = owner, linked_at = now(), link_method = 'staff' WHERE crm_plan_id = plan;
   linked := linked + 1; CONTINUE;
  END IF;
  -- Later plans of a customer whose phone + national id were already linked follow automatically.
  targets := ARRAY(SELECT DISTINCT customer_id FROM public.crm_customer_transfers
   WHERE phone = t.phone AND national_id = t.national_id AND customer_id IS NOT NULL);
  IF cardinality(targets) = 1 THEN
   outcome := portal_private.crm_attach_transfers(targets[1], ARRAY[plan], NULL, 'auto', 'crm_auto_attach');
   IF outcome = 'linked' THEN linked := linked + 1;
   ELSE UPDATE public.crm_customer_transfers SET review_reason = outcome WHERE crm_plan_id = plan; END IF;
  END IF;
 END LOOP;

 UPDATE portal_private.crm_transfer_feed_cursor SET after_ts = rec->>'updatedAt', after_id = rec->>'planId', updated_at = now()
 WHERE singleton;
 RETURN jsonb_build_object('afterTs', rec->>'updatedAt', 'afterId', rec->>'planId',
  'inserted', inserted, 'updated', updated, 'unchanged', unchanged, 'linked', linked);
END $$;
REVOKE ALL ON FUNCTION public.portal_crm_ingest_transfers(text, text, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.portal_crm_ingest_transfers(text, text, jsonb) TO service_role;

-- Coarse status for the signed-in customer's own verified phone. Never returns CRM data.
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
 is_locked := EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE phone = my_phone AND customer_id IS NULL AND locked_until > now());
 open_rows := EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE phone = my_phone AND customer_id IS NULL AND review_reason IS NULL);
 reviewable := EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE phone = my_phone AND customer_id IS NULL AND review_reason IS NOT NULL);
 RETURN jsonb_build_object('claimable', open_rows AND NOT is_locked, 'locked', is_locked,
  'review', reviewable AND NOT open_rows AND NOT is_locked);
END $$;
REVOKE ALL ON FUNCTION public.my_crm_claim_status() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_crm_claim_status() TO authenticated;

-- Customer self-service link. The phone always comes from the caller's confirmed auth phone.
CREATE FUNCTION public.claim_crm_contract(p_national_id text) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE actor uuid := (SELECT auth.uid()); my_phone text; c public.customers%ROWTYPE; nid text; plans uuid[]; outcome text;
BEGIN
 IF actor IS NULL OR public.is_staff() OR NOT public.portal_account_active()
 THEN RAISE EXCEPTION 'Customer session required' USING ERRCODE = '42501'; END IF;
 SELECT '+' || public.normalize_tr_phone(u.phone) INTO my_phone FROM auth.users u WHERE u.id = actor AND u.phone_confirmed_at IS NOT NULL;
 SELECT * INTO c FROM public.customers WHERE auth_user_id = actor;
 IF my_phone IS NULL OR my_phone !~ '^\+905[0-9]{9}$' OR c.id IS NULL THEN RETURN 'not_found'; END IF;
 -- Serialise concurrent attempts for the same phone.
 PERFORM 1 FROM public.crm_customer_transfers WHERE phone = my_phone AND customer_id IS NULL ORDER BY crm_plan_id FOR UPDATE;
 IF NOT FOUND THEN RETURN 'not_found'; END IF;
 IF EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE phone = my_phone AND customer_id IS NULL AND locked_until > now())
 THEN RETURN 'locked'; END IF;
 nid := btrim(coalesce(p_national_id, ''));
 IF nid ~ '^[0-9]{10,11}$' THEN
  plans := ARRAY(SELECT crm_plan_id FROM public.crm_customer_transfers
   WHERE phone = my_phone AND national_id = nid AND customer_id IS NULL ORDER BY crm_updated_at, crm_plan_id);
  IF cardinality(plans) > 0 THEN
   outcome := portal_private.crm_attach_transfers(c.id, plans, NULL, 'auto', 'crm_auto_claim');
   IF outcome = 'linked' THEN RETURN 'linked'; END IF;
   UPDATE public.crm_customer_transfers SET review_reason = outcome WHERE crm_plan_id = ANY(plans) AND customer_id IS NULL;
   RETURN 'review';
  END IF;
 END IF;
 -- Mismatch: count against every open transfer of this phone; five failures lock for 24 hours.
 -- An expired lock restarts the count.
 UPDATE public.crm_customer_transfers SET
  failed_claims = CASE WHEN locked_until IS NOT NULL THEN 1 ELSE failed_claims + 1 END,
  locked_until = CASE WHEN locked_until IS NULL AND failed_claims + 1 >= 5 THEN now() + interval '24 hours' END
 WHERE phone = my_phone AND customer_id IS NULL;
 IF EXISTS (SELECT 1 FROM public.crm_customer_transfers WHERE phone = my_phone AND customer_id IS NULL AND locked_until > now())
 THEN RETURN 'locked'; END IF;
 RETURN 'not_found';
END $$;
REVOKE ALL ON FUNCTION public.claim_crm_contract(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_crm_contract(text) TO authenticated;

-- Finance staff: open (unlinked) transfers, locked ones first, with app accounts on the same phone.
CREATE FUNCTION public.staff_list_crm_transfers() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE result jsonb;
BEGIN
 IF NOT public.can_manage_finance() THEN RAISE EXCEPTION 'finance_forbidden' USING ERRCODE = '42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'planId', t.crm_plan_id, 'fullName', t.full_name, 'nationalIdSuffix', right(t.national_id, 4), 'phone', t.phone,
  'contractNumber', t.contract_number, 'projectName', t.project_name, 'unitLabel', t.unit_label,
  'crmUpdatedAt', t.crm_updated_at, 'receivedAt', t.received_at, 'failedClaims', t.failed_claims,
  'locked', coalesce(t.locked_until > now(), false), 'lockedUntil', t.locked_until, 'reviewReason', t.review_reason,
  'candidates', (SELECT coalesce(jsonb_agg(jsonb_build_object('customerId', c.id, 'fullName', c.full_name, 'phone', c.phone,
    'contractNumber', c.contract_number, 'contractStatus', c.contract_status) ORDER BY c.created_at), '[]'::jsonb)
   FROM public.customers c WHERE c.auth_user_id IS NOT NULL AND NOT c.is_demo
    AND public.normalize_tr_phone(c.phone) = public.normalize_tr_phone(t.phone)
    AND NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = c.auth_user_id AND (p.role = 'admin'::public.app_role OR p.staff_role IS NOT NULL)))
 ) ORDER BY coalesce(t.locked_until > now(), false) DESC, (t.review_reason IS NOT NULL) DESC, t.received_at DESC), '[]'::jsonb)
 INTO result
 FROM (SELECT * FROM public.crm_customer_transfers WHERE customer_id IS NULL
  ORDER BY coalesce(locked_until > now(), false) DESC, (review_reason IS NOT NULL) DESC, received_at DESC LIMIT 200) t;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.staff_list_crm_transfers() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_list_crm_transfers() TO authenticated;

CREATE FUNCTION public.staff_link_crm_transfer(p_plan_id uuid, p_customer_id uuid) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE outcome text;
BEGIN
 IF NOT public.can_manage_finance() THEN RAISE EXCEPTION 'finance_forbidden' USING ERRCODE = '42501'; END IF;
 outcome := portal_private.crm_attach_transfers(p_customer_id, ARRAY[p_plan_id], (SELECT auth.uid()), 'staff', 'crm_staff_transfer');
 IF outcome <> 'linked' THEN RAISE EXCEPTION 'crm_transfer_%', outcome USING ERRCODE = '22023'; END IF;
 RETURN outcome;
END $$;
REVOKE ALL ON FUNCTION public.staff_link_crm_transfer(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_link_crm_transfer(uuid, uuid) TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
