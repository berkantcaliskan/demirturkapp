-- Accounts are no longer limited to Turkish phones and T.C./tax numbers.
--   * Phone: any country, stored as "+" and digits. Turkish numbers stay +905XXXXXXXXX.
--   * Identity: T.C. or foreign identity, passport or tax number, compared as capital letters and digits.
-- Staff accounts stay on Turkish numbers. Existing rows do not change.
BEGIN;

-- A number written with "+" is complete. Without it, ten digits (or eleven with a leading 0) are Turkish.
CREATE OR REPLACE FUNCTION public.normalize_tr_phone(value text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE
    WHEN btrim(coalesce(value, '')) LIKE '+%' THEN digits
    WHEN length(digits) = 10 THEN '90' || digits
    WHEN length(digits) = 11 AND left(digits, 1) = '0' THEN '90' || substr(digits, 2)
    ELSE digits
  END
  FROM (SELECT regexp_replace(coalesce(value, ''), '[^0-9]', '', 'g') AS digits) normalized;
$$;
REINDEX INDEX public.customers_unlinked_phone_digits_idx;

-- 905XXXXXXXXX, or 8-15 digits of another country.
CREATE FUNCTION portal_private.valid_phone_digits(p text) RETURNS boolean
LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT coalesce(p ~ '^(905[0-9]{9}|(?!90)[1-9][0-9]{7,14})$', false);
$$;
-- '' when the text cannot be an identity, passport or tax number. Kept in step with lib/utils/identity_number.dart.
CREATE FUNCTION portal_private.identity_number(p text) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE WHEN n ~ '^[0-9A-Z]{5,20}$' AND n ~ '[0-9]' THEN n ELSE '' END
  FROM (SELECT regexp_replace(upper(translate(coalesce(p, ''), 'ıİi', 'III')), '[^0-9A-Z]', '', 'g') AS n) x;
$$;
REVOKE ALL ON FUNCTION portal_private.valid_phone_digits(text), portal_private.identity_number(text) FROM PUBLIC, anon, authenticated;

ALTER TABLE public.crm_customer_transfers
 DROP CONSTRAINT crm_customer_transfers_national_id_check,
 DROP CONSTRAINT crm_customer_transfers_phone_check,
 ADD CONSTRAINT crm_customer_transfers_national_id_check CHECK (national_id ~ '^([0-9A-Z]{5,20})?$'),
 ADD CONSTRAINT crm_customer_transfers_phone_check CHECK (phone ~ '^\+(905[0-9]{9}|(?!90)[1-9][0-9]{7,14})$');

-- Change only the affected lines of the current functions. Any difference from the expected text stops the migration.
CREATE FUNCTION pg_temp.patch(p_function regprocedure, p_old text, p_new text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE source text := replace(pg_get_functiondef(p_function), E'\r\n', E'\n'); found integer;
BEGIN
 found := (length(source) - length(replace(source, p_old, ''))) / length(p_old);
 IF found <> 1 THEN RAISE EXCEPTION '% : expected 1 match, found % for: %', p_function, found, p_old; END IF;
 EXECUTE replace(source, p_old, p_new);
END $$;

-- Auth stores phones without "+", so it is added back: a ten-digit foreign number must never read as Turkish.
SELECT pg_temp.patch('public.ensure_my_customer_record(text)', 'normalize_tr_phone(u.phone)', 'normalize_tr_phone(''+''||u.phone)');
SELECT pg_temp.patch('public.my_crm_claim_status()', 'normalize_tr_phone(u.phone)', 'normalize_tr_phone(''+'' || u.phone)');
SELECT pg_temp.patch('public.claim_crm_contract(text)', 'normalize_tr_phone(u.phone)', 'normalize_tr_phone(''+'' || u.phone)');
SELECT pg_temp.patch('portal_private.crm_apply_customer(uuid,uuid,text,uuid[])', 'normalize_tr_phone(u.phone)', 'normalize_tr_phone(''+'' || u.phone)');
SELECT pg_temp.patch('public.validate_contract_auth_link()', 'public.normalize_tr_phone(u.phone) ~ ''^905[0-9]{9}$''',
 'portal_private.valid_phone_digits(public.normalize_tr_phone(''+'' || u.phone))');
SELECT pg_temp.patch('public.validate_contract_auth_link()', 'public.normalize_tr_phone(u.phone) = ', 'public.normalize_tr_phone(''+'' || u.phone) = ');

SELECT pg_temp.patch('public.portal_save_account(uuid,text,text)', 'normalized !~ ''^905[0-9]{9}$''', 'not portal_private.valid_phone_digits(normalized)');

SELECT pg_temp.patch('public.claim_crm_contract(text)', 'my_phone !~ ''^\+905[0-9]{9}$''', 'NOT portal_private.valid_phone_digits(substr(my_phone, 2))');
SELECT pg_temp.patch('public.claim_crm_contract(text)', 'btrim(coalesce(p_national_id, ''''))', 'portal_private.identity_number(p_national_id)');
SELECT pg_temp.patch('public.claim_crm_contract(text)', 'nid ~ ''^[0-9]{10,11}$''', 'nid <> ''''');

SELECT pg_temp.patch('portal_private.crm_feed_record_valid(jsonb)', '(r->>''nationalId'') !~ ''^([0-9]{10,11})?$''', '(r->>''nationalId'') !~ ''^([0-9A-Z]{5,20})?$''');
SELECT pg_temp.patch('portal_private.crm_feed_record_valid(jsonb)', '(r->>''phone'') !~ ''^905[0-9]{9}$''', '(r->>''phone'') !~ ''^(905[0-9]{9}|(?!90)[1-9][0-9]{7,14})$''');

-- Contracts entered by staff in Mobil: a foreign number is written with "+".
SELECT pg_temp.patch('public.create_customer_with_contract(text,text,text,uuid,date,uuid,text,text,text)', 'if length(digits) = 10 then',
 'if btrim(p_phone) like ''+%'' and left(digits, 2) <> ''90'' and portal_private.valid_phone_digits(digits) then
    normalized_phone := ''+'' || digits;
  elsif length(digits) = 10 then');
SELECT pg_temp.patch('public.create_contract_record(text,text,text,uuid,date,uuid,text,text,text)', 'if length(digits) = 10 and left(digits, 1) = ''5'' then',
 'if btrim(p_phone) like ''+%'' and left(digits, 2) <> ''90'' and portal_private.valid_phone_digits(digits) then
    normalized_phone := ''+'' || digits;
  elsif length(digits) = 10 and left(digits, 1) = ''5'' then');

NOTIFY pgrst, 'reload schema';
COMMIT;
