-- Both management accounts share the number 202600: Y202600/BER and Y202600/MUR.
-- The assignment trigger does not fire on staff_id, so it keeps this value.
update public.profiles set staff_id = 'Y202600/MUR'
where staff_id = 'Y202601/MUR' and staff_role = 'management';
