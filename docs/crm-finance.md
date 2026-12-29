# e-Demirtürk financial integration

Status: **live on both projects since 2026-12-19**, including the per-minute job.
No customer is linked yet; the app build with the sign-up field is not released.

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
automatic transfer below additionally requires the identity, passport or tax number.

## Automatic customer transfer (CRM → Mobil)

Opening a customer record in e-Demirtürk (a customer folder in the accounting
archive, which a saved contract also creates) prepares that customer in Mobil.
No Mobil account is created: the record waits, and the customer sees everything
as soon as they register. Contracts are **not** approved in Mobil.

1. **Feed.** Each `crm-finance-worker` run first calls the CRM export with
   `{"action":"feed","after":<last seq>}`, at most five pages of 50 records.
   A record carries `recordId`, name, national id (may be empty), phone,
   contract number (may be empty), project, unit, plan ids and the contract
   file reference; a deleted record arrives as `{"deleted":true}`. Records are
   validated in `feed.ts` and again in SQL; one invalid record rejects the page
   and the cursor does not move. Feed errors never stop the payment refresh.
   Phones are digits with the country code (`905XXXXXXXXX`, or 8–15 digits of
   another country). National ids are 5–20 capital letters and digits: T.C.,
   foreign identity, passport or tax number.
2. **Storage.** `portal_crm_ingest_transfers` (service role only) upserts into
   `crm_customer_transfers`; a page is accepted only if the cursor it was
   requested with is still current.
3. **Registration.** The sign-up form has an optional **Kimlik, pasaport veya vergi no**.
   Right after registration the app calls `claim_crm_contract`, which uses only
   the caller's own auth phone. If phone **and** number match, every matching
   record is linked: name, contract number, project, unit, national id and plans
   are written, and the customer is notified. Otherwise the home screen shows
   **Kaydınız hazır** (when a record exists for the phone) with the same field.
   Responses are only `linked`, `not_found`, `locked` or `review`.
4. **Why both.** Registration has no SMS check, so the phone alone proves
   nothing. Five wrong numbers lock the phone for 24 hours.
5. **Later changes.** Edits to a linked record (contract, project, new or removed
   plans) reach the customer on the next run. Another record of the same person
   (same phone and number) attaches itself. A record deleted in the CRM
   disappears if unlinked; a linked customer keeps what was linked.
6. **Contract file.** For linked customers the worker copies the contract
   (`{"action":"document","id"}`) into the private `customer-contracts` bucket
   under `crm/<customer>/` and replaces it when the contract changes.
7. **Review.** Records without a national id, contract number conflicts, plans
   owned by another live customer, more than ten plans and unconfirmed phones are
   never linked automatically. Finance staff see them in **CRM aktarımları** and
   link them with **Bağla** after checking the identity.
8. **Returning customers.** Deleting an account keeps the business record. The
   same person can register again and claim it; notes and receipts move along.
9. **Project names.** Spellings such as `YENİŞEHİR 3.ETAP` are stored as
   `Yenişehir 3` (`portal_private.canonical_project_name`), because project
   videos are matched by project name. A new project family must be added there.
10. **Sales advisor.** The record carries `advisorId`, the CRM user id of the advisor
    chosen in the customer folder, else on the contract, else on the payment
    plan. `portal_private.crm_advisor_accounts` maps it to a Mobil sales advisor;
    names are never compared, because an assigned advisor can open the customer's
    contract. An empty value keeps the advisor set in Mobil; an advisor without a
    mapping leaves the customer unassigned. A new advisor needs a Mobil account
    and one row in that table; records sent earlier are applied again when they
    next change in the CRM.
11. **Numbers.** Mobil-issued `S/YYYY######` numbers skip numbers reserved by a
   CRM record, and a linked CRM number cannot be changed outside these functions.

Payments are marked in e-Demirtürk (Tahsilatlar, **Ödendi**); Mobil displays the
imported snapshot. Customers still upload receipts in the app (see below).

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

Known limit: because registration has no SMS check, someone who registers
another person's phone learns that a CRM record exists, but still needs the
national id (five attempts per 24 hours).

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

A record is ready for Mobil when its customer folder has a phone (a foreign
one written with `+` and the country code) and an identity, passport or tax number; the archive shows what is missing. Payment plans are matched to the
folder by the saved plan, the same customer card or the same national id. Plans
that match no folder are listed in the archive as unlinked.

A note marked **Ödendi** counts as received on its payment date; undoing the mark
undoes it in Mobil. Prepayment slips (P1, P2…) are payments like any other. The
deposit (kapora) is treated as already received when the plan was issued, because
the plan is calculated after deducting it. The contract total is the sum of
notes, prepayments and deposit.

## Foreign phones and passports: deployment order

Mobil first: apply `20261229150000_international_accounts.sql`, then deploy
`crm-finance-worker`, `register-phone-account` and `account-settings`. Only then
apply the CRM's `20261229160000_foreign_customers.sql`. In the other order one
foreign record makes the old Mobil feed reject its page and the transfer stops.

## Configuration before deployment

Prepare both projects, preserving their existing security settings:

1. CRM: apply `20261218100000_mobile_customer_bridge.sql`.
2. CRM: deploy **only** `mobile-finance-export` and `mobile-receipts`, the first
   with JWT gateway verification disabled (`--no-verify-jwt`); its handler
   requires the dedicated bridge key. The protected Meta configuration is
   unchanged; do not replace the whole CRM config.
3. Set CRM server secrets `CRM_MOBILE_COMPANY` (exact company name),
   `CRM_MOBILE_BRIDGE_KEY` (random key of at least 32 characters) and
   `MOBIL_RECEIPTS_URL` (the `crm-receipts` URL).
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

### Rollout of the automatic transfer (steps 1-4 done 2026-12-19)

Do these in order, only after the finance bridge above is live:

1. CRM: steps 1–3 of the configuration above.
2. Mobile: apply `20261208130000_crm_customer_transfers.sql` (after
   `20261127135910_crm_finance_bridge.sql` and the 20261128 migrations).
3. Mobile: deploy `crm-finance-worker` and `crm-finance`.
4. Cron: `supabase/rollout/enable-crm-finance-sync.sql`; the per-minute job runs
   the feed, the contract files and the payment refresh. The first runs bring
   in every existing CRM record.
5. Existing customers with a Mobil contract stay in **CRM aktarımları** and need
   a staff link.
6. Release an app build with the sign-up field.
7. Smoke test with a test customer: open a record in e-Demirtürk, check it in
   **CRM aktarımları**, register with the same phone and number.

### Rollout of the sales advisor

In this order, otherwise records are read once without their advisor:

1. Mobile: apply `20261220120000_crm_sales_advisor.sql`.
2. Mobile: add the advisors to `portal_private.crm_advisor_accounts`.
3. Mobile: deploy `crm-finance-worker`.
4. CRM: apply `20261220120000_mobile_feed_advisor.sql`. Every record is sent once
   more with its advisor on the next run.

### Rollout of CRM receipt review (steps 1-3 done 2026-12-19)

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

CRM: run the existing unit suite and Meta protection checks. The two sides are
tested together, locally and with synthetic data, by
`node --experimental-strip-types verification/e2e/crm-mobil-e2e.mjs` in the CRM
repository.

SQL tests use PGlite with synthetic records, not production data. They check
roles, RLS, cross-customer isolation, canonical note filtering, repeat imports,
late responses, changed mappings and historical ownership.
`transfer-assertions.sql` covers the customer transfer: stale cursors, invalid
pages, phone + national id claims, wrong-phone and wrong-number attempts, the
24-hour lock, incomplete records, conflicts, staff links, later changes,
deletions, contract files, returning customers and number issuing.
`test/backend/crm_feed.test.ts` covers the
feed client and `test/crm_transfer_test.dart` the app UI. They do not replace
a live two-project smoke test, a multi-session concurrency test or a device
notification test after deployment.
