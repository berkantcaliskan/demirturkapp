# e-Demirtürk financial integration

Status: **code and isolated tests only; not deployed to either live project**.
The user explicitly deferred connecting the CRM Supabase project. Current live
accounts and financial records have not been changed by this implementation.

## Ownership and data flow

e-Demirtürk is the financial source of truth. Its document templates, styling,
internal notes and addresses are not imported. The finance DTO carries no full
identity numbers; only the customer transfer feed below carries the national id,
because matching requires it. The mobile
app keeps its existing appearance and receives an allowlisted financial DTO:
contract total, actual collected amount, remaining balance, planned deposit and
down payments, actual prepayments, refunds, installments, partial payments,
payment dates, methods, receipt numbers and source timestamp.

A finance-authorized operator checks the customer's identity and approved
contract, then uses **CRM ödeme eşleştirmesi** to select up to ten CRM plans for
that customer. One CRM plan cannot be assigned to a second customer, including
after unlinking. Correcting ownership requires a separately audited data repair;
the ordinary UI cannot silently move financial history. A phone or name match
alone never grants a new app account access to an existing contract; the
automatic transfer below additionally requires the T.C. kimlik / vergi number.

## Automatic customer transfer (CRM → Mobil)

Saving a payment plan (senet) in e-Demirtürk transfers that customer to Mobil.
This is Mobil's contract-assignment system for CRM customers; Mobil's own
`S/YYYY######` numbering stays for contracts created in the portal.

1. **Feed.** Each `crm-finance-worker` run first calls the CRM export with
   `{"action":"feed"}` (then `afterTs`/`afterId` exactly as returned), at most
   five pages of 50 plans per run, before the existing snapshot refresh. Every
   record field is validated (`feed.ts` and again in SQL); one invalid record
   rejects the whole page and the cursor does not move. Feed errors are
   reported as fixed codes (`crm_feed_unauthorized`, `crm_feed_rejected`,
   `crm_feed_unavailable`, `crm_feed_invalid`) and never stop the refresh.
2. **Storage.** `portal_crm_ingest_transfers` (service role only) upserts into
   `crm_customer_transfers` in one transaction: a higher `revision` wins, the
   same or a lower one is ignored, and the page is accepted only if the cursor
   it was requested with is still current (`portal_private.crm_transfer_feed_cursor`).
   Phones are stored as `+905XXXXXXXXX`, like `customers.phone`.
3. **Known customers.** A plan already mapped in `crm_plan_owners` stays with
   that customer. A new plan whose phone **and** national id equal a plan
   already linked to one customer is attached to that customer automatically
   (`crm_finance_links` is extended; the worker imports the snapshot).
4. **Customer claim.** A signed-in customer without an approved contract sees
   **Sözleşmenizi bağlayın** when `my_crm_claim_status()` reports an open
   transfer for the account's confirmed phone. `claim_crm_contract(p_national_id)`
   uses only the caller's own auth phone. If phone and number both match, all
   matching plans are linked: the CRM contract number, name, national id,
   project and unit are written to the customer, the contract becomes approved
   (the usual approval notification is sent), and `crm_finance_links` /
   `crm_plan_owners` / the audit trail (`source = crm_auto_claim`) are updated.
   The response is only `linked`, `not_found`, `locked` or `review`.
5. **Lockout.** A wrong number counts against every open transfer of that
   phone. After five failures the phone is locked for 24 hours and shown first
   in the staff list; an expired lock restarts the count.
6. **Conflicts.** If the CRM number already belongs to another Mobil customer or
   pending contract, the customer already has a Mobil contract, the plan is
   owned elsewhere, more than ten plans would be linked, or the account phone is
   not confirmed, nothing is linked automatically. The transfer gets a
   `review_reason` and the customer sees that accounting will link it.
7. **Staff.** Finance staff open **CRM aktarımları** in the customer list. It
   shows open transfers (locked and conflicting ones first, national id as the
   last four digits only) with app accounts registered on the same phone.
   **Bağla** calls `staff_link_crm_transfer` after the identity confirmation
   (`link_method = staff`, audit `source = crm_staff_transfer`).
8. **Numbers.** Mobil-issued `S/YYYY######` numbers skip any number reserved by
   a CRM transfer, and a CRM number on a linked customer cannot be overwritten
   outside these functions.

Payments are approved in e-Demirtürk; Mobil only displays the imported
snapshot. Customers still upload receipts in the app (see below).

## Receipts (dekont) on CRM-linked notes

Customers upload receipts exactly as before (`payment_submissions`, bucket
`payment-receipts`). For a note with `crm_plan_id` that is not `crm_archived`
and is part of the customer's current `crm_finance_links`, the decision is
made in e-Demirtürk through the `crm-receipts` Edge Function
(`verify_jwt = false`; the handler requires `x-demirturk-bridge-key` equal to
`CRM_MOBILE_BRIDGE_KEY`, compared in constant time; POST, JSON only, body
≤ 4 KB). Responses are `Cache-Control: no-store`.

| Request | Response |
| --- | --- |
| `{"action":"list"}` | `{"records":[{"id","submittedAt","amount","method","customerName","contractNumber","crmPlanId","crmNoteId","noteNumber","noteAmount","dueDate"}],"hasMore":bool}` |
| `{"action":"receipt","id":uuid}` | `{"url":"<signed URL, 300 s>","contentType":"application/pdf"}` or 404 `not_found` |
| `{"action":"decide","id":uuid,"decision":"approved","crmCollectionId":"…","reviewer":"…"}` | `{"status":"approved"}` |
| `{"action":"decide","id":uuid,"decision":"rejected","reason":"…","reviewer":"…"}` | `{"status":"rejected"}` |

- `list` returns submissions with status `submitted` only, oldest first, at most
  100. `amount` is the note's open amount (`amount − crm_paid_amount`): the
  upload form does not record a paid amount. `noteNumber` is the instalment
  index, `dueDate` is `YYYY-MM-DD`, `method` is the customer's chosen method.
- `receipt` works only for listed submissions; decided, non-CRM and archived
  receipts return 404.
- `decide` is idempotent: the same decision again returns the same status; a
  different decision after one was made returns 409 `already_decided`.
  Approval stores `crm_collection_id`, `crm_reviewer_name` and `reviewed_at`,
  does **not** mark the note paid (the next CRM snapshot does) and clears
  `crm_finance_links.last_attempt_at` so the worker refreshes that customer
  on its next run. Rejection stores the reason and reopens the note.
- Errors: 401 `unauthorized`, 405, 415 `unsupported_media_type`, 400
  `invalid_request`, 413 `request_too_large`, 404 `not_found`, 409
  `already_decided`, 503 `receipts_not_configured` / `receipts_unavailable`.
  No database text, storage path or customer data is returned on errors.
- Customer notifications: "Dekontunuz alındı" (Senet 3/12 için ödeme
  bildiriminiz inceleniyor.), "Ödemeniz onaylandı" (… ödemeniz onaylandı. Ödeme
  bilgileriniz kısa süre içinde güncellenecek.), "Dekontunuz incelendi" (the
  rejection reason). CRM notes are labelled by instalment, not by the internal
  `CRM-…` number. Mobil staff are told the receipt awaits approval in
  e-Demirtürk.
- The app shows "Bu dekont e-Demirtürk’te onaylanır." instead of approve/reject
  for these receipts, and the database (`validate_payment_submission`) rejects
  any app-side decision on them, including the delegated account action.
  Receipts on non-CRM notes keep the existing in-app review.

Known limits: a later CRM revision that changes the phone, national id or
contract number of an already linked plan updates the transfer row only, not
the linked customer. `my_crm_claim_status` tells an account whether a transfer
exists for its phone; because registration has no SMS check, someone who
registers another person's phone learns that a CRM contract exists, but still
needs the national id (five attempts per 24 hours).

`mobile-finance-export` runs in the CRM project. Its company scope comes only
from server configuration. A dedicated bridge key permits only this export API;
the CRM service-role key stays inside the CRM project. The mobile project's
`crm-finance` function validates the current user through Supabase Auth, reads
the approved mapping under RLS, fetches the export, validates the entire result
and imports it in one database transaction. Client-provided plan IDs cannot
override a customer's existing mapping during refresh.

The mobile app displays `customer_finance_snapshots` and canonical imported
`promissory_notes`. Existing non-CRM customer payment flows remain available.
Activating a CRM mapping hides legacy notes for that customer to prevent double
counting. Unlinking archives imported notes without deleting receipts/history;
legacy notes become visible again. Session clearing also clears finance caches.

## Preparing CRM records

In the CRM accounting screen, select the relevant plan when creating a
collection. Installment collections also require a specific note. Use **Senede
bağla** to allocate older, unlinked collections. Several receipts can pay one
note partially; a collected allocation cannot later be silently reassigned.

Only `COLLECTED` entries count as received money. Planned down payments and
deposits are not proof of collection. Refunded and pending entries do not
increase paid totals. A full settlement closes the plan only when actual
collected money equals the complete contract amount.

Unallocated collected entries matching a plan issuer's name block publication
until accounting allocates them. This name comparison only detects incomplete
records; it never establishes ownership. Historical entries with different or
incomplete customer names must be reconciled by accounting during onboarding.
The integration cannot infer missing relationships or certify source records.
Unbalanced plans, duplicate records, overpayments and unknown note references
are rejected; they do not overwrite the last validated snapshot.

## Configuration before deployment

Prepare both projects, preserving their existing security settings:

1. CRM: apply `20261127135910_mobile_finance_export.sql` on the current CRM
   backend branch, which already includes the saved-note archive migration.
2. CRM: deploy **only** `mobile-finance-export` with JWT gateway verification
   disabled. Its handler requires the dedicated bridge key. The protected Meta
   configuration is unchanged; do not replace the whole CRM config or enable
   unrelated Meta functions.
3. Set CRM server secrets `CRM_MOBILE_COMPANY` (exact company name) and
   `CRM_MOBILE_BRIDGE_KEY` (random key of at least 32 characters).
4. Mobile: apply `20261127135910_crm_finance_bridge.sql` after the portal's
   existing migrations. Deploy `crm-finance` with user JWT verification enabled
   and `crm-finance-worker` with its own handler-authenticated secret.
5. Set mobile server secrets `CRM_FINANCE_EXPORT_URL` (the CRM function URL),
   the same `CRM_MOBILE_BRIDGE_KEY`, and a **different** random
   `CRM_FINANCE_WORKER_SECRET` of at least 32 characters. None belong in Flutter
   build defines, the APK, a public repository or workflow logs.
6. Store the worker endpoint and its worker secret in Supabase Vault as
   `crm_finance_worker_url` and `crm_finance_worker_secret`. After reconciling
   source records, run `supabase/rollout/enable-crm-finance-sync.sql` to activate
   the per-minute job. This rollout file is deliberately not an automatic
   migration. The existing pg_cron/pg_net setup is required.

The scheduled worker refreshes up to 20 due customers per minute with at most
five parallel requests and a 45-second claim lease. Failed records do not
monopolize later batches. Larger installations may require a higher throughput
after measuring the CRM API. The app also refreshes the visible customer's
data; a 30-second cache suppresses duplicate reads. Scheduling must be enabled
before relying on imported payment state for unattended payment reminders.

Customer ID, mapping version and source timestamp checks reject stale responses
and in-flight results from an old mapping. Refresh failure preserves validated
data and shows its timestamp. Network reads have a 12-second timeout and a
2 MB response cap. No receipt approval in the app can independently mark a
CRM-controlled note paid: accounting must record the collection in e-Demirtürk.
Receipt upload remains available in the portal; review of receipts on CRM
notes happens in e-Demirtürk (see above).

### Rollout of the automatic transfer (not applied yet)

Do these in order, only after the finance bridge above is live:

1. CRM: deploy the `mobile-finance-export` version that implements the `feed`
   action (same bridge key header, no new CRM secrets).
2. Mobile: apply `20261208130000_crm_customer_transfers.sql` (after
   `20261127135910_crm_finance_bridge.sql` and the 20261128 migrations).
3. Mobile: redeploy `crm-finance-worker` (now pulls the feed) and `crm-finance`
   (only a shared helper moved). No new secrets: the feed uses the existing
   `CRM_FINANCE_EXPORT_URL`, `CRM_MOBILE_BRIDGE_KEY` and
   `CRM_FINANCE_WORKER_SECRET`.
4. Cron: no new job. The per-minute job from
   `supabase/rollout/enable-crm-finance-sync.sql` now also runs the feed
   (up to 250 plans per minute). The first runs backfill the CRM history.
5. Before enabling the job, review existing customers: plans of customers who
   already have a Mobil contract stay open in **CRM aktarımları** and need a
   staff link.
6. Release an app build containing the claim card and staff list. Older
   builds keep working; the new RPCs report "nothing to claim" if missing.
7. Smoke test with a test customer: worker response contains `feed`, the plan
   appears in **CRM aktarımları**, the customer claim links it, and the next
   worker run imports the snapshot.

### Rollout of CRM receipt review (not applied yet)

1. Mobile: apply `20261208140000_crm_receipt_review.sql` (after the transfer
   migration). From then on, receipts on CRM notes can no longer be decided in
   the app, so do this together with step 3.
2. Mobile: deploy `crm-receipts` (config: `verify_jwt = false`). No new
   secrets: it uses the existing `CRM_MOBILE_BRIDGE_KEY`; `SUPABASE_URL` and
   `SUPABASE_SERVICE_ROLE_KEY` are provided by the platform.
3. CRM: point the receipt review screen at
   `https://<mobile-project>.supabase.co/functions/v1/crm-receipts` with the
   same bridge key (CRM-side work, not part of this repository).
4. Decide any receipts already waiting on CRM notes through the CRM.
5. Release an app build that hides the in-app buttons (older builds show them
   but the database refuses the decision).

## Verification

Mobile: `flutter analyze --no-fatal-infos`, `flutter test`, then
`npm ci --ignore-scripts --prefix verification/backend` and
`npm test --prefix verification/backend`. GitHub application checks also run
the backend suite and Deno type checks against the committed dependency lock.

CRM: run the existing unit suite and Meta protection checks, plus
`npm ci --ignore-scripts --prefix verification/crm` and
`node verification/crm/mobile-finance.mjs`. `tests/mobile-finance.test.ts`
covers the money calculations and export authentication contract.

SQL tests use PGlite with synthetic records, not production data. They check
roles, RLS, cross-customer isolation, canonical note filtering, repeat imports,
late responses, changed mappings and historical ownership.
`transfer-assertions.sql` covers the customer transfer: feed idempotency and
revisions, stale cursors, invalid pages, blocked re-ownership, phone + national
id claims, wrong-phone and wrong-number attempts, the 24-hour lock, contract
number conflicts, staff links, automatic attachment of later plans and Mobil
number issuing around CRM numbers. `test/backend/crm_feed.test.ts` covers the
feed client and `test/crm_transfer_test.dart` the app UI. They do not replace
a live two-project smoke test, a multi-session concurrency test or a device
notification test after deployment.
