# SSD Farm — Project Status & Handoff

**Read this file first, before doing anything else.** It is the single source of
truth for where this project stands. Update it (or ask Claude Code to update it)
at the end of every phase so it never goes stale.

Companion docs in this same `docs/` folder:
- `SSD_Farm_Requirements_Document.docx` — WHAT to build (features, business rules)
- `SSD_Farm_Development_Plan.docx` — the 8-phase breakdown, folder structure, git
  workflow, and the original per-phase Claude Code prompts

---

## Key decisions already made (do not re-litigate these)

- **Stack**: Flutter (Dart). One shared package `shared/ssd_shared` + 4 app folders:
  `Admin App/Mobile app`, `Admin App/Web`, `Customer App`, `Delivery Boy App`.
- **Backend**: Firebase project `ssd-farm`, **Spark (free) plan only**.
  - Cloud Storage is **NOT enabled** — new Firebase projects require the Blaze
    plan for Storage, which we're avoiding. Any optional photo-upload feature
    (profile photos, delivery-proof photos) is on hold until this is revisited.
  - **No Cloud Functions** — all business logic (pricing calc, bill generation,
    approval workflow) runs client-side inside the Admin app, by design, to
    stay on Spark.
- **Admin Web stays unpublished** (user decision, 26 Dec 2026): publish only the
  apps on Google Play. Don't deploy the Admin panel online until the user asks.
- **Login approach**: every screen only ever shows "mobile number + password."
  Underneath, this uses Firebase Auth email/password sign-in:
  - `AuthService.normalizeMobile()` strips non-digits and keeps the **last 10**
    (so a typed country code never breaks matching).
  - `AuthService.mobileToAuthEmail()` = `<10 digits>@ssdfarm.app`.
  - Admin creates other users' logins via `AuthService.createUserAccount()`,
    which uses a **second, temporary FirebaseApp instance** so Admin's own
    session is never disturbed.
  - `active: false` on a user's Firestore doc disables their login — enforced
    BOTH client-side (`AuthService`/`LoginScreen`) AND server-side (Firestore
    rules' `isActiveUser()`), since client-side alone isn't real security.
- **Passwords are Admin-only**: no self-service password change or reset exists
  anywhere in the apps (no "forgot password", no "change my password", no forced
  change on first login). A user who forgets their password asks Admin, who resets
  it with `AuthService.changeUserPassword` — which always works because Admin is
  the only one who ever sets or knows the current password. Self-service reset is
  a future upgrade path only if the project moves to Blaze and adds SMS.
  - **Deleting a login also needs the user's current password** (same reason as
    Reset Password above: a client can't delete another user's Auth account, so
    the app signs in as them first). If Admin no longer knows a password, the
    login can only be removed in the Firebase Console (a user-only action).
  - **Enforcement caveat (accepted risk, not a gap to fix)**: this rule is
    enforced only by the app never exposing a change-password UI to non-admin
    users. Firebase Auth has no equivalent of Firestore security rules, so
    nothing server-side stops a signed-in user from calling `updatePassword` on
    their own account. This is accepted and documented, given the low
    sophistication and low incentive of this app's actual user base (milk
    delivery customers and delivery staff). Revisit only if the project ever
    moves to Blaze and adds a Cloud Function to enforce it properly.
- **Password delivery**: after Admin creates any login, the app shows a
  copy/share step (mobile + password, pre-filled share message) so Admin can
  immediately send credentials to the new user and keep a durable record of what
  was set. This also mitigates (but doesn't eliminate) the risk of Admin losing
  track of a password needed for `AuthService.changeUserPassword` later. The
  same step is reused after an Admin password reset (Phase 2). Implemented in
  `Admin App/Mobile app/lib/widgets/credentials_share_dialog.dart` (uses
  `share_plus`).
- **Dev environment**: Windows for all Android development; a Mac is only
  needed later for the final iOS build/release (App Store/Xcode signing).
- **IDE**: VS Code + Claude Code extension is now the ONLY place development
  happens — this chat is no longer part of the workflow.
- **Git**: monorepo. Branches: `main` (approved releases) ← `develop`
  (integration) ← `feature/phase-n-...` (one per phase). Remote:
  `https://github.com/vishnusainidv27-hue/SSD-Application`.
- **Branding**: the business is "Shree Shyam Dairy Farm"; the logo (a circular
  cream-badge crest with a cow/farm scene, navy ring and text, gold wheat
  sheaves) is at `docs/branding/logo_original.jpg`, supplied by the user in
  Phase 8. `AppTheme` (`shared/ssd_shared/lib/theme/app_theme.dart`) derives
  the whole app color scheme from colors sampled off this logo — see Phase 8's
  entry below for the exact hex values and how each app's icon was built from
  it. Do not use any other color palette or logo without the user's say-so.
- **UI/design**: `docs/DESIGN_SYSTEM.md` is the reference for how every screen
  should look (colors, spacing, component theme, shared `SectionHeader`/
  `EmptyState`/`NotificationCentre` widgets, the home-screen layout pattern).
  Read it before touching any screen's layout or styling — see the "UI/design
  polish pass" entry below for what it replaced and why.

---

## Environment gotchas already solved — don't redo this troubleshooting

- **Gradle/Node connection timeouts** on this Windows machine were an IPv6
  routing issue, not a real network block. Fixes already applied:
  - `%USERPROFILE%\.gradle\gradle.properties` contains
    `systemProp.java.net.preferIPv4Stack=true`
  - For Firebase CLI / flutterfire hangs: run
    `$env:NODE_OPTIONS="--dns-result-order=ipv4first"` in the terminal first.
    (Worth making this a permanent User environment variable if it keeps
    coming up.)
- **Release build crashes at launch with "Failed to create an instance of
  androidx.work.impl.WorkDatabase"** (found 1 Dec 2026 after adding AdMob):
  google_mobile_ads pulls in WorkManager, whose Room database is created by
  reflection, and R8 strips `WorkDatabase_Impl` in release builds. Debug builds
  are fine, so only a release APK on a real phone shows it. Fixed by
  `android/app/proguard-rules.pro` (keep `RoomDatabase` subclasses and
  `WorkDatabase_Impl`), wired into the release buildType in each app's
  `build.gradle.kts`. Any new app folder that uses ads needs the same file.
- **Kotlin "Could not close incremental caches" build failure** (seen with
  `share_plus`): the project is on `E:` while the pub cache is on `C:`, and Kotlin
  incremental compilation breaks across drives. Fixed by `kotlin.incremental=false`
  in `Admin App/Mobile app/android/gradle.properties` — add the same line to the
  `android/gradle.properties` of any new app folder (Customer, Delivery Boy).
- PowerShell needed `Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned`
  to let `npm` run at all.
- Android build required NDK version `28.2.13676358` installed manually via
  Android Studio → SDK Manager → SDK Tools → "Show Package Details" (the
  command-line `sdkmanager.bat` crashes with `0xC0000409` on this machine —
  always install SDK components through Android Studio's GUI instead).
- **Google Maps API key** (Admin app map picker): put `MAPS_API_KEY=<key>` in
  `Admin App/Mobile app/android/local.properties` (gitignored). `build.gradle.kts`
  injects it into the manifest as a placeholder; builds work without it (blank
  map). In Gradle Kotlin DSL files use `import java.util.Properties` — the
  fully-qualified `java.util.…` fails because `java` resolves to the plugin
  extension.
- `.gitignore` needed `.claude/` and `firebase-debug.log` added.
- Firebase project ID is `ssd-farm`, owned by the Google account
  `dairyfarmshreeshyam@gmail.com` — always `firebase login` with that account.
- `flutterfire` and `firebase` CLI executables live in
  `C:\Users\admin\AppData\Local\Pub\Cache\bin` — already added to PATH.
- **An app folder's scaffold (android/ios) only exists on the branch it was
  committed on.** `flutter create`'s output (AndroidManifest.xml, MainActivity,
  build.gradle.kts, …) is ordinary tracked content — if it's committed on one
  feature branch and you `git checkout` a different branch that never merged
  it, git correctly removes those files from the working tree (this is normal
  branch-switch behaviour, not data loss; the commit is safe). It looked like
  the Customer App's scaffold had vanished after finishing Phase 2/3 work on
  other branches — it hadn't; `git checkout` back to the branch that has it
  restores it instantly. Merge a phase's app-scaffold commit to `develop`
  promptly (or keep working on its own branch) to avoid this surprise.
- **On this machine, the Windows USB/adb tether to the phone drops
  `flutter run` sessions unpredictably** (`Lost connection to device`),
  sometimes within a minute, sometimes after an Android "FullBackup_native"
  snapshot. The app itself keeps running fine on the phone; only the debug log
  tether drops. Just re-run `flutter run -d <device-id>`, or ask the user to
  open the already-installed app directly instead of waiting on the tether.

---

- **Testing against the local Firebase emulators from the phone (15 Dec
  2026):** `adb reverse` opens but never reaches the PC here, and the
  emulators by default listen on 127.0.0.1 only. Fix: `host: "::"` in
  `firebase.json` (all addresses) and point the app at the PC's Wi-Fi IP
  (`SSD_EMULATOR_HOST=192.168.1.4`). See `firebase/emulator/README.md`.

## What's DONE — Phase 1 (Foundation & Login) ✅ tested end-to-end on a real phone

- Firebase project `ssd-farm` created (Spark plan); Authentication
  (Email/Password provider) and Firestore enabled; Storage intentionally
  skipped (see decisions above).
- Firestore security rules deployed (not just written locally — actually
  `firebase deploy`ed) with `isSignedIn()`, `role()`, `isActiveUser()`.
- `flutterfire configure --project=ssd-farm` run for the Admin Mobile app —
  real `firebase_options.dart` generated; Android app
  (`com.ssdfarm.admin_mobile_app`) and iOS app (`com.ssdfarm.adminMobileApp`)
  registered in the Firebase project.
- Bootstrap Admin account created manually (Firebase Auth user +
  matching `users/{uid}` Firestore doc with `role: "admin"`, `active: true`).
- Code complete, committed, pushed to `origin/develop`, and verified working
  live on a real Android device:
  - `shared/ssd_shared/lib/services/auth_service.dart` — signIn, signOut,
    currentUserRole, isCurrentUserDeactivated, createUserAccount,
    changeUserPassword, normalizeMobile, mobileToAuthEmail
  - `shared/ssd_shared/lib/screens/login_screen.dart` — shared LoginScreen
  - `Admin App/Mobile app/lib/main.dart` — Firebase init with graceful
    "not configured yet" fallback, role-based routing, non-admin sign-out guard
  - `Admin App/Mobile app/lib/screens/admin_home_screen.dart` — placeholder
    dashboard with Create Login + Log out
  - `Admin App/Mobile app/lib/screens/create_login_screen.dart` — working
    tool: Admin creates Customer/DeliveryBoy/Admin logins from inside the app;
    on success it shows a copy/share dialog with the mobile + password
    (retrofitted after the first live test)
  - `Admin App/Mobile app/test/widget_test.dart` — smoke tests (Firebase-not-
    configured fallback screen, share-message text)
- **Confirmed working live**: Admin logs in → creates a test Customer login →
  logs out → logging in as that Customer correctly gets rejected with
  "This app is for Admin accounts only" (proves the role guard works).

---

## What's DONE — Phase 2 (Admin customer onboarding) ✅ merged to `develop`

Confirmed on a real phone (Redmi Note 9 Pro Max): Admin creates a customer, and
that customer can log in to the Customer App (and Admin still logs in to the
Admin app). **Not yet individually verified on-device**: the map pin picker
(needs a Maps API key — see gotchas), editing a customer, deactivate/reactivate,
and Reset Password. Code, analyze and unit tests are clean for all of them; treat
any failure there as a bug to fix, not a new phase.

What's built (all in `Admin App/Mobile app` + `shared/ssd_shared`):
  - `CustomerModel` / `SubscriptionModel` `fromFirestore` + `toMap`;
    `CustomerModel.buildFinalAddress`; `FirestoreService` customer CRUD
    (`watchCustomers`, `createCustomer`, `updateCustomer`, `setCustomerActive`,
    `getSubscriptions`). Customer doc id = the customer's Auth uid; subscriptions
    use doc id `<uid>_<milkType>`; `customers.milkTypes` is denormalised for the
    list's milk-type filter. `setCustomerActive` writes both `customers/{id}` and
    `users/{id}` (the latter is what actually blocks login).
  - `AddEditCustomerScreen` (create login + profile + address + map pin + milk
    type/quantity, generated password, copy/share step; edit mode keeps the
    mobile/login ID fixed), `MapPickerScreen` (tap/drag pin),
    `CustomerListScreen` (search, filters, edit / deactivate / reactivate /
    reset password), `reset_password_dialog.dart`, `utils/customer_filter.dart`.
  - Unit tests in `test/customer_logic_test.dart`.
  - **Left open / deferred**: the delivery-boy/route filter and default
    delivery-boy assignment (needs delivery-boy management, Phase 6); delivery
    frequency other than daily, time slot, and the advance date-exceptions
    calendar (Phase 3 / later); address search on the map picker (would need
    Places API). (Customer/user *delete* was deferred here and has since been
    built — see "post-launch: delete and recreate a user" below.)
  - **Needs the user**: a Google Maps API key (Google Cloud Console) — see the
    setup note under "Environment gotchas". Without it the map shows blank.
  - Reset Password asks Admin to type the customer's *current* password
    (`changeUserPassword` signs in as them), so Admin must have kept the
    password from the share step.

## What's DONE — Phase 3 (Pricing engine & delivery calendar) ✅ merged to `develop`

Confirmed on a real phone: setting a new price via the Prices screen and the
per-customer Delivery calendar (skip / change-quantity dates) both work.

- `PriceModel` (typed `MilkType`, dates stored as UTC midnight so they are
  timezone-safe) and `PricingService`: `setNewRate` (appends a new record and
  closes the open one the day before; rejects a start date on/before the latest
  record's start, so history is never rewritten), `rateEffectiveOn`, pure
  `PricingService.rateFor(prices, date)` for Phase 7 bills, `watchPrices`.
  Price doc id is `<milkType>_<yyyyMMdd>`.
- `PriceListScreen` (home → Prices): current rate per milk type, "New rate"
  dialog (rate + effective-from date, warns on past dates), full history
  table with changed-by / changed-on.
- `DeliveryExceptionModel` + `FirestoreService.watchExceptions/saveExceptions/
  deleteException`; `DeliveryExceptionScreen` (customer list ⋮ → Delivery
  calendar): multi-select dates, "No delivery" or "Change quantity" (per milk
  type), list of upcoming changes with remove. Admin-created exceptions are
  saved as `approved`. A skip is always all-milk-types; if a day has a skip
  and a quantity change, the skip wins (Phase 5/6 must honour this).
- Tests: `shared/ssd_shared/test/pricing_service_test.dart` (incl. the §9
  worked example) and `delivery_exceptions_test.dart`, using
  `fake_cloud_firestore`.
- **Spec fix**: Requirements §9's worked example counted the skipped 20 Aug in
  the 15–31 Aug total; corrected to 16 days / ₹1,040 / total ₹1,908.
- **Left open**: nothing applies the exceptions yet — the delivery list
  (Phase 6) and bill (Phase 7) must read `deliveryExceptions`; the "frequency
  other than daily" part of Requirements §4.2.4 is still not built.

## What's DONE — Phase 4 (Customer App: login, history & bill view) ✅ merged to `develop`

Confirmed on a real phone: the dashboard's Today/Tomorrow card shows the
signed-in customer's actual milk type + quantity from their subscription.
History and Bill View correctly show empty states (no `deliveries`/`bills`
documents exist yet — that's Phase 6/7's job to create).

- `flutter create` run, registered in Firebase (`ssd-farm`; Android
  `com.ssdfarm.customer_app`, iOS `com.ssdfarm.customerApp`).
  `android/app/google-services.json` is gitignored; regenerate with
  `flutterfire configure --project=ssd-farm` after a fresh clone.
- **Firestore rules deployed** so a signed-in customer can read their own
  `customers`, `subscriptions`, `deliveryExceptions`, `deliveries` and `bills`
  documents (`resource.data.customerId == request.auth.uid`, or doc id ==
  uid for `customers`); Admin keeps full access. Writes to all of these stay
  Admin-only for now (Phase 5 adds customer-submitted pending
  `deliveryExceptions`; Phase 6 adds delivery-boy-scoped `deliveries` writes).
- `DeliveryModel`/`BillModel` `fromFirestore`/`toMap` (previously stubs) +
  `FirestoreService.watchSubscriptions/watchDeliveries/watchBills`.
- `plannedDeliveriesForDate` (shared, pure, Firestore-free): given a
  customer's subscriptions + exceptions, computes what's actually scheduled
  for a given date — this is what makes the dashboard's Today/Tomorrow real
  today, without needing Phase 6. Reused as-is once Phase 6 generates the
  delivery boy's daily list.
- `CustomerHomeScreen` (Today/Tomorrow + outstanding-amount cards, links to
  History/Bill), `DeliveryHistoryScreen` (date range / milk type / status
  filters — `utils/delivery_filter.dart`), `BillViewScreen` (month picker,
  day-wise breakup + running total from `deliveries`, plus previous
  dues/paid/net-payable if Admin has generated an actual `bills` doc for that
  period).
- **Left open**: "Change quantity" / "Skip a day" quick actions (Phase 5 —
  needs the approval queue first); History/Bill only show real data once
  Phase 6 (deliveries) and Phase 7 (bills) exist.
- Tests: `shared/ssd_shared/test/delivery_planner_test.dart` and
  `Customer App/test/delivery_filter_test.dart`.

## What's DONE — Phase 5 (Customer requests + Admin approval workflow) ✅ merged to `develop`

Confirmed on a real phone end to end: customer submits a skip and a
quantity-change request → both show as Pending (and don't affect the
dashboard yet) → Admin approves one and rejects the other with a note → the
customer sees Approved/Rejected + the note, and the approved skip is
immediately reflected on the dashboard.

- **Fixed a latent bug**: `DeliveryExceptionModel.fromFirestore` recomputed a
  deterministic id instead of using the real Firestore doc id. Harmless while
  every writer used matching deterministic ids (Phase 3), but would have
  broken customer requests, which need auto-generated ids (see next point).
- Customer-submitted requests use `FirestoreService.submitRequest` (Firestore
  `.add()`, auto id) so a resubmission (e.g. after rejection) keeps its own
  row rather than overwriting the earlier one — Admin-direct exceptions still
  use the Phase 3 deterministic-id `saveExceptions` path unchanged.
- `plannedDeliveriesForDate` rewritten: now only `approved` exceptions affect
  the plan (pending/rejected are ignored — "the old/default quantity remains
  in effect until approved"), and `onward`-scope exceptions apply from their
  date forward until a later approved one supersedes them (same
  date-effective pattern as pricing). A skip is always single-scope
  (Requirements §5.5 has no "skip onward" option). On a same-day tie, skip
  beats quantity-change.
- `FirestoreService.watchPendingRequests`/`respondToRequest` (approve/reject
  + optional note + writes a `notifications` doc — no UI reads it yet, that's
  Phase 8's `NotificationCentreWidget`).
- **Firestore rules deployed**: a customer may `create` their own
  `deliveryExceptions` doc, but only as `status: pending` and only with their
  own `customerId` — they can never self-approve or touch another doc.
  `update`/`delete` stay Admin-only.
- Customer App: `RequestsScreen` (date picker restricted to tomorrow+, Skip
  vs Change Quantity, single/onward choice, own request history with status).
- Admin App: `ApprovalQueueScreen` (all customers' pending requests,
  Approve/Reject + note); `DeliveryExceptionScreen` now shows a grey dot +
  "not yet in effect" label for a customer's pending/rejected request instead
  of mixing it in with what's actually scheduled.
- Tests: `delivery_planner_test.dart` (9, rewritten) and
  `request_approval_test.dart` (6, new) in `shared/ssd_shared`.
- **Left open**: no UI reads the `notifications` doc yet (Phase 8); an
  onward request still only varies quantity/skip — frequency (daily only) is
  still not configurable (Requirements §4.2.4, noted since Phase 2).

## What's DONE — Phase 6 (Delivery Boy App: daily delivery workflow) ✅ merged to `develop`

Confirmed end to end on a real phone: Admin assigns a delivery boy to a
customer, opens Delivery Tracking (which generates that day's `deliveries`
rows), the delivery boy sees the entry on their own app and marks it, and it
updates live on Admin's tracking screen.

- **Key design decision**: there's no Cloud Functions/cron on Spark, so
  nothing generates a day's `deliveries` rows automatically at midnight.
  **Admin generates them** by opening the Delivery Tracking screen (or
  tapping Refresh) — it calls `DeliveryPlanningService.generateDeliveriesForDate`,
  which turns each assigned, active customer's subscription + approved
  exceptions (Phases 3/5) into pending/skipped rows at that day's price.
  Idempotent — never overwrites an already-marked row. **Operational
  consequence: Admin must open the app at least once a day (or tap Refresh)
  for delivery boys to see that day's list.**
  *(Updated 11 Dec 2026: the Admin app now builds the last 7 days on login /
  app open, not only on Delivery tracking — see "every customer defaults to
  the one delivery boy" below.)*
- **Bug found and fixed during testing**: the customer form's "Assigned
  delivery boy" dropdown crashed when reopening any customer that already had
  one assigned, because `DropdownButtonFormField`'s `initialValue` had no
  matching item during the one frame before the delivery-boys list finished
  loading. Fixed by always including a placeholder item for the
  currently-assigned id when it isn't in the loaded list yet (covers both
  "still loading" and "genuinely deactivated" cases).
- `DeliveryBoyModel` (typed view over `users` where `role == 'deliveryBoy'`;
  no separate `deliveryBoys` collection yet). `DeliveryModel` gained
  `markedAt`. `FirestoreService`: `watchDeliveryBoys`, `markDelivery`,
  `watchDeliveriesForDate`/`getDeliveriesForDate` (delivery boy's own day),
  `watchAllDeliveriesForDate` (Admin, all customers).
- **Firestore rules deployed**: a delivery boy may read customers assigned to
  them (single-document `get()`s only, never a broad list query) and their
  own delivery rows, and may create/update a delivery row only under their
  own `deliveryBoyId`. **Accepted risk, deliberately not hardened further**:
  the rule doesn't verify server-side that the customer on that row is
  actually assigned to that boy — the apps never do this anyway, so it only
  stops a boy writing under a co-worker's id, not a targeted attack. Same
  risk tolerance as the existing password-security note.
- Admin App: "Assigned delivery boy" dropdown on Add/Edit Customer;
  `DeliveryTrackingScreen` (today's — or any day's — deliveries across all
  customers, live planned-vs-delivered totals, status/milk-type/boy/society
  filters).
- Delivery Boy App (new): `flutter create` run, registered in Firebase
  (`ssd-farm`; Android `com.ssdfarm.delivery_boy_app`, iOS
  `com.ssdfarm.deliveryBoyApp`). Daily list grouped Society → Block with
  search; Delivered / Not Delivered (reason required, optional remark);
  **Navigate** opens the customer's saved pin in Google Maps externally (no
  embedded map / second Maps API key needed); summary screen (today's
  completed/missed/skipped + litres by type, last 7 days). Offline: Firestore's
  default disk persistence, set explicitly in `main.dart` for clarity.
  `android/app/google-services.json` is gitignored; regenerate with
  `flutterfire configure --project=ssd-farm` after a fresh clone.
- Tests: `delivery_planning_service_test.dart` (6, shared) and
  `Delivery Boy App/test/delivery_list_entry_test.dart` (6, grouping/filter).
- **Left open**: delivery-boy performance reporting (Requirements §4.8/§4.9)
  is Phase 7 Reports scope, not built here — you can only see today's/a day's
  totals per boy via Delivery Tracking's filter, not a proper report.

## What's DONE — Phase 7 (Billing engine, payments & reports) ✅ merged to `develop`

Confirmed on a real phone: bill generation, recording a payment (with
amountPaid preserved on refresh), payment history on both Admin and Customer
App, and all six reports with CSV export.

- `PricingService.generateBill(customerId, periodFrom, periodTo)`: sums every
  `delivered`-status `deliveries` row in the period at the rate already
  stamped on it (Phase 6), carries the previous period's `netPayable` forward
  as `previousDue`. Deterministic id per customer + period, so re-generating
  (e.g. after a late delivery mark) recomputes totals in place — but always
  **preserves `amountPaid`**, so it can never silently wipe out a recorded
  payment. Verified against the Requirements §9 worked example (₹1,908).
- `PaymentModel` + `FirestoreService.recordPayment`: updates a bill's
  `amountPaid`/`netPayable` via `FieldValue.increment`, so two payments
  recorded around the same time can never race/overwrite each other.
  `watchPayments`, `getAllDeliveriesInRange`/`getAllPaymentsInRange` (single
  range-filter queries — deliberately avoid composite indexes; see the report
  screens below), `getAllBills`, `getAllCustomers`.
- **Firestore rules deployed**: a customer can read their own `payments`;
  writes stay Admin-only.
- Admin `BillGenerationScreen` (customer list ⋮ → Generate bill): month
  picker, generate/refresh, day-wise breakup, Record Payment dialog (amount
  capped at net payable, Cash/UPI/Bank), payment history.
- Customer App's `BillViewScreen` now also shows payment history for the
  displayed bill.
- Six Admin reports (Requirements §4.9), all with filters and **CSV export**
  (not PDF/Excel — see "Left open"): Delivery, Collection/payment,
  Outstanding dues, Milk consumption/demand, Customer activity, Delivery boy
  performance. Delivery/consumption/boy-performance share one
  `getAllDeliveriesInRange` fetch, filtered/grouped client-side, to keep
  reads cheap and avoid needing a composite index.
- Tests: `shared/ssd_shared/test/billing_test.dart` (9 — generateBill,
  recordPayment, range queries).
- **Left open**:
  - **PDF/Excel export** — Requirements §4.9 asks for CSV/PDF/Excel; only CSV
    is built (opens directly in Excel/Sheets; adding a PDF-generation library
    was cut for scope given this was already the largest phase). Same for
    §4.6's "share the bill as PDF" — only the in-app view exists.
  - Delivery-boy performance's "assigned" count is deliveries generated that
    day (excludes skipped), not a true daily-route/roster concept — there's
    no separate roster to compare against.
  - No UI records an *online* payment gateway — Requirements §11 already
    scoped that out of v1 (Admin/delivery boy record payments manually).

## What's DONE — Phase 8 (Admin Web, notifications, release prep) ✅ merged to `develop` and `main` (v0.8.0)

Confirmed by the user on real devices/browser: Admin Web panel, notification
centre in all three apps, and — added partway through the phase once the
user supplied it — the real logo as every app's icon/splash and the whole
app's color theme. **This was the last of the 8 planned development
phases** — see the release-readiness checklist below for what's left before
a store submission (all of it requires the user, not further coding).

- **Admin Web app** (`Admin App/Web/`, `flutter create --platforms=web` run,
  registered in Firebase as a Web app): reuses every existing Admin screen
  **unmodified** via a local path dependency on `admin_mobile_app` in its
  `pubspec.yaml` — an ordinary Dart package dependency works the same
  whether the target is nominally an "app" or a "package", so nothing had to
  move into `shared/ssd_shared`. Only `main.dart` (same login/role-gate
  pattern as the mobile app) and `AdminWebHomeScreen` (a `NavigationRail`
  side-nav instead of the mobile home's button list, opening the same
  screens) are new code. Verified it actually builds (`flutter build web`)
  and runs (`flutter run -d chrome`) before treating the approach as safe.
- **Notifications** (Requirements §2.4/§7 — no Cloud Functions, so this is
  the substitute for real push): `NotificationModel` +
  `FirestoreService.notify`/`notifyMany`/`watchNotifications`/
  `markNotificationRead`; a shared `NotificationCentre` widget (bell icon +
  unread badge + bottom sheet) wired into all three apps' app bars (Admin
  Web's is in the nav rail). Write points: Phase 5's approve/reject (already
  existed), **bill generated** (only on first generation for a period, not
  on Refresh — checked via the new `PricingService.billIdFor` +
  `FirestoreService.getBill`), **payment received**, **price changed**
  (fanned out to every active customer subscribed to that milk type).
- **Firestore rules deployed**: a user can read and mark-read their own
  notifications; only Admin can create/delete them.
- **Real branding — the SSD Farm (Shree Shyam Dairy Farm) logo**, supplied by
  the user partway through Phase 8, replacing the placeholder milk-drop glyph
  originally generated here:
  - Original logo saved at `docs/branding/logo_original.jpg`; the square,
    cream-padded crop used as the actual app icon source is
    `docs/branding/logo_icon_square.png` (same file copied into each app's
    `assets/icon/app_icon.png`, plus a circular transparent-background
    `app_icon_foreground.png` for Android's adaptive-icon safe zone).
  - **Colors sampled directly from the logo** (via a k-means cluster over its
    saturated pixels, then rounded to clean hex values) and defined as named
    constants on `AppTheme` (`shared/ssd_shared/lib/theme/app_theme.dart`):
    `brandNavy` `#1F425B` (the logo's ring/text — now the app's primary seed
    color), `brandGold` `#C79A45` (the wheat sheaf — secondary), `brandGreen`
    `#6B8E4E` (the fields — tertiary; several screens already used
    `colorScheme.tertiary` for a "delivered/approved" status color, so this
    reads as literally correct now, not just thematically close), `brandCream`
    `#FBF6E8` (the badge's background — used for splash screens and the
    Admin Web PWA manifest instead of Flutter's default blue).
  - `flutter_launcher_icons` + `flutter_native_splash` config lives in each
    app's `pubspec.yaml`; the Admin Web app additionally got its
    `web/icons/*.png`, `web/favicon.png` and `web/manifest.json` updated
    directly (those aren't covered by either generator for web).
  - Replacing the logo again later: swap `docs/branding/logo_original.jpg`
    and re-derive the square crop (or provide a new one already square/
    high-res), copy it to each app's `assets/icon/app_icon*.png`, then re-run
    `dart run flutter_launcher_icons` and
    `dart run flutter_native_splash:create` in each app folder — no code
    changes needed either way.
- **TODO review**: `grep -rn TODO` across `shared/` and all four apps' `lib/`
  returned nothing — no stray incomplete markers left in the code.
- Tests: `shared/ssd_shared/test/notifications_test.dart` (5, new); every
  app's existing suite still passes (Admin Web gained its own
  `widget_test.dart`, matching the other three apps' pattern).
- **Left open**: delivery-boy route-reassignment notifications (Requirements
  §4.10 mentions this; only price/bill/payment/request events are wired up);
  PDF/Excel export (already flagged in Phase 7); Storage-dependent features
  (still on hold, see below).

## What's DONE — post-launch: Android release signing prep + UI/design polish

Two pieces of work after all 8 phases were confirmed — neither maps to a
numbered Development Plan phase, so neither used a `feature/phase-n-...`
branch: the signing prep was committed straight to `develop` (small, inert
until a keystore exists); the UI polish used `feature/ui-design-polish`.

- **Android release signing**: `Admin App/Mobile app/android/app/build.gradle.kts`
  now reads `android/key.properties` if present and signs release builds
  with it, falling back to the debug key otherwise (unchanged from before).
  Verified both paths: `flutter build apk --debug` (no keystore) and
  `flutter build appbundle --release` (also no keystore — confirms the
  fallback itself works end-to-end, producing a real, installable `.aab`).
  Only the keystore file itself is still missing — see the release-readiness
  checklist below; Claude Code deliberately doesn't generate that.
- **UI/design polish pass** — see `docs/DESIGN_SYSTEM.md` for the reference
  going forward:
  - `AppTheme` gained a full Material 3 component theme (AppBar, Card,
    buttons, chips, inputs, dividers, dialogs, snackbars, nav rail) built
    from the brand palette, plus an `AppSpacing` scale (`xs`/`sm`/`md`/`lg`/
    `xl` = 4/8/16/24/32) — most of the visual improvement is "free" via
    inheritance, no per-screen changes needed.
  - New shared widgets: `SectionHeader` (a consistent titled-section header,
    replacing every screen's ad hoc version) and `EmptyState` (a consistent
    "nothing here"/"couldn't load this" placeholder, replacing bare
    `Center(child: Text(...))`). Both are used throughout Admin, Customer and
    Delivery Boy — forms, reports, lists.
  - The three apps' home/landing screens were redesigned around a shared
    pattern: a navy header card (greeting or live status) + grouped, titled
    sections below it. `AdminHomeScreen` in particular went from a flat list
    of buttons to a 2-column grid of icon tiles grouped into "Customers &
    delivery" / "Pricing & reports" / "Account".
  - Status colors (delivered/approved = green, not-delivered/rejected = red,
    skipped = gray, pending = navy) are now explicitly documented as a
    standing `colorScheme` convention (`tertiary`/`error`/`outline`/`primary`)
    rather than something each screen happened to do the same way.
  - Verified: all four packages analyze clean, all 74 existing tests still
    pass (no logic changed, only presentation), and both the Admin mobile app
    (`flutter build apk --debug`) and Admin Web app (`flutter build web`)
    build successfully afterward.
  - **Left open**: the six Report screens' internal layout (lists, filter
    chips) wasn't individually redesigned beyond inheriting the new theme —
    reasonable given they're dense data screens rather than a first-impression
    surface; revisit if the user wants further polish there specifically.

## What's DONE — post-launch: Customer App self-service profile

Also on `feature/ui-design-polish` (no dedicated phase branch — small,
additive feature on top of the UI polish work).

- Customers can now view and edit their own profile from a new "My profile"
  entry point (AppBar icon on `CustomerHomeScreen`, and the header avatar is
  tappable too): `ProfileScreen` (view) → `EditProfileScreen` (edit), backed
  by `FirestoreService.updateOwnProfile`.
- Editable: name, alternate mobile number, and every address field (society,
  block, floor, flat, landmark, final address). **Locked, by design, and
  never shown as editable anywhere in this flow**: mobile number (the login
  id) and password — both remain Admin-only, consistent with the project's
  existing no-self-service-password decision. Enforced in two independent
  places: the UI simply never renders an edit control for them, and the
  Firestore rule for `customers/{id}` update rejects any write where
  `mobile`, `active`, `assignedDeliveryBoyId` or `milkTypes` differ from the
  stored values (deployed to `ssd-farm`).
- `CustomerAvatar` (promoted to `ssd_shared` so Admin's `CustomerListScreen`
  reuses it too) shows the customer's initial in a navy circle.
- **Profile photo upload was built, then deliberately removed** before
  merging: `image_picker` plus a base64-in-Firestore encode/decode path were
  implemented and briefly working, but the user asked to drop it and ship
  the rest ("leave image update, but done other required facilities").
  Rolled back cleanly — no dead code left behind: `image_picker` dependency
  removed from the Customer App, `CustomerModel.profilePhotoBase64` field
  removed entirely (model/`fromFirestore`/`toMap`/`copyWith` all
  simplified back down), `CustomerAvatar` back to initials-only, iOS
  `Info.plist` usage-description keys reverted. If photo upload is wanted
  later, it still needs the same Blaze-plan-vs-base64 trade-off call — see
  the Storage/photo-upload bullet under Pending.
- Verified: `shared/ssd_shared` (54 tests) and Customer App both analyze and
  test clean after the removal.
- Confirmed by the user on their Redmi Note 9 Pro Max: view, edit and save
  all work end-to-end.

## What's DONE — post-launch: fixed unreadable unselected filter chips (all 3 apps)

Also on `feature/ui-design-polish`. Found and fixed after the user reported
unselected filter chips (society/status/milk-type filters, report screens,
customer list, delivery tracking) showing white text on a near-white
background — unreadable.

- **Root cause**: `AppTheme.light.chipTheme.labelStyle` was set to a
  `TextStyle(fontWeight: FontWeight.w500)` with no explicit `color`. Flutter's
  `Chip`/`ChoiceChip`/`FilterChip` all use `chipTheme.labelStyle` as-is
  whenever it's non-null, which **skips** Material 3's own built-in
  selected/unselected label-color logic entirely. With no color of its own,
  the label fell back to the ambient `DefaultTextStyle`, which is not
  guaranteed to be a dark, readable color in every context — hence
  white-on-white for unselected chips everywhere in the app.
- **Fix**: `shared/ssd_shared/lib/theme/app_theme.dart` — `chipTheme.labelStyle`
  now sets `color` to a `WidgetStateColor.resolveWith(...)`: navy when
  unselected, white when selected (matching the navy `selectedColor` fill).
  Because this lives in the one shared `AppTheme`, the fix applies everywhere
  at once — no per-screen changes needed. See `docs/DESIGN_SYSTEM.md` §4 for
  the documented rule this establishes (never give a chip a colorless
  `labelStyle`).
- Also checked for the same "colorless-style-hides-behind-ambient-text"
  pattern elsewhere (buttons, dropdowns, popup menus, `TabBar`,
  `SegmentedButton`, plain status `Chip`s in the Delivery Boy app) — nothing
  else was affected; every other hardcoded `Colors.white` usage found was
  already paired with an intentionally dark (navy) background.
- Verified: all four packages (`ssd_shared`, Admin Mobile, Admin Web,
  Customer App, Delivery Boy App) analyze clean after the change.
- **New standing rule** (added to `CLAUDE.md`): every piece of work — not
  just phase completions — must be reflected in `docs/PROJECT_STATUS.md` (and
  `docs/DESIGN_SYSTEM.md` when it's a UI/theme change) in the same or next
  commit, without waiting to be asked. This entry is itself the first
  application of that rule.

## What's DONE — post-launch: delete and recreate a user (Admin-only)

On `feature/admin-user-delete-recreate` (branched from `feature/ui-design-polish`,
since `develop` predates the post-launch work). Requested so Admin can remove a
login that is no longer needed and create the same person again with the same
mobile number.

- **Delete** = the user's Auth login, `users/{uid}` profile, `customers/{uid}`
  profile and both `subscriptions` docs. **Kept on purpose**: `deliveries`,
  `bills`, `payments` and `deliveryExceptions` (financial and audit history).
- **Current password required.** Deleting another user's Auth account needs the
  Admin SDK, which Spark doesn't have. The app signs in as the user on a
  temporary FirebaseApp (same pattern as Reset Password), then deletes that
  signed-in user. Consequence: Admin must know the password — see the
  "Passwords are Admin-only" decision above.
- **Order, so a failure never leaves a half-deleted user without a retry path**:
  profile docs are deleted first (one batch). If that fails nothing has changed.
  Then the Auth account is deleted. If only that last step fails, the account is
  left without a profile, can't sign in (no role), and retrying the delete with
  the same password removes it.
- **Self-delete is blocked** in `AuthService.deleteUserAccount` (throws
  `StateError`) and the UI hides delete on Admin's own row.
- **Recreate** = the existing flows, no change needed: Create login (delivery
  boy / admin) or Add customer (customer). Because the Auth account is new, it
  gets a **new uid**. Old deliveries, bills and payments stay attached to the
  old uid, so they do not reappear on the recreated customer.
- **Where to delete**: new "Users & logins" screen (Admin home → Account, and
  the Admin Web nav rail) lists every login by role, with a delete action; the
  customer list's row menu also has "Delete login". Both use the same
  `widgets/delete_user_dialog.dart` (red destructive button, current-password
  field, explicit warning about what is kept).
- Shared: `AuthService.deleteUserAccount`, `FirestoreService.deleteUserProfile`,
  `FirestoreService.watchAllUsers`, new `UserAccountModel`.
  No Firestore rule changes were needed — the existing Admin-only write rules
  already allow deleting `users`, `customers` and `subscriptions`.
- Tests: `shared/ssd_shared/test/user_deletion_test.dart` (3 — profile removal
  leaves other users alone, history is kept, Users list sorted and complete).
  The Auth half (`deleteUserAccount`) talks to live Firebase Auth and has no unit
  test; it was not run on a device yet.
- Verified: `ssd_shared` (63 tests), Admin Mobile (10 tests) pass;
  `flutter analyze` clean for ssd_shared, Admin Mobile and Admin Web.
- **Follow-up (same branch): Delivery boys screen.** Delivery boys were only
  visible inside Users & logins and the customer form dropdown, with no way to
  edit or remove them. New **Delivery boys** screen (Admin home → Customers &
  delivery, and the Admin Web nav rail) lists every boy with: Edit name
  (`FirestoreService.updateUserName`), Reset password (same dialog and
  copy/share step as customers), Deactivate / Reactivate
  (`FirestoreService.setUserActive`, which blocks sign-in via `isActiveUser()`),
  Delete login (same flow as above), and an **Add delivery boy** button that
  opens Create login with the role preset (`CreateLoginScreen.initialRole`).
  `reset_password_dialog.dart` now takes a name and mobile rather than a
  `CustomerModel`, so both screens share it.
  - **Mobile number is not editable.** It is the login id and is baked into the
    Firebase Auth address, so a changed number means a new account (delete, then
    recreate). Edit-name covers the display name.
  - Tests: `shared/ssd_shared/test/user_deletion_test.dart` now also covers
    rename (trims, keeps role and mobile) and activate/deactivate (5 tests in
    total for this feature).
- **Fix: customers created via Create login were invisible.** Create login wrote
  only a `users` doc, but the Customers list reads `customers`, so a customer
  created there never appeared and had no Edit. Create login now also writes a
  `customers` profile (name, mobile, blank address, no milk type) when the role
  is customer, so the customer shows in Customers and can be completed with
  Edit (address, map pin, milk type). If that profile write fails, the new login
  is deleted again (`deleteUserAccount` with the password just typed), so no
  half-made account is left. Customers created **before** this fix have a login
  but no profile: delete them from Users & logins and recreate them.
- **Mobile numbers are exactly 10 digits, app-wide.** Every mobile field (login
  screen, Create login, Add/Edit customer, Customer App alternate number) only
  accepts digits, caps input at 10, and validates exactly 10. The alternate
  number is optional but, if entered, must be 10 digits too. The rule lives in
  `AuthService.validateMobileNumber` / `validateOptionalMobileNumber` (shared).
  `AuthService.normalizeMobile` still keeps the last 10 digits, so existing data
  is unaffected. Tests: `shared/ssd_shared/test/mobile_validation_test.dart`.
- **Backdated milk start + Admin marking.**
  - **Milk starts from** date on Add/Edit customer (above the milk type
    section). Defaults to today; can be any date up to **366 days back**, or in
    the future. Stored as each subscription's `startDate`, which the planner
    already honours.
  - Saving a start that is today or earlier, with a delivery boy assigned, runs
    `DeliveryPlanningService.generateDeliveries(from: start, to: today,
    customer:)`. That creates each missing day's `deliveries` row at **that
    day's** rate, so a mid-range price change is billed correctly. Existing rows
    and marks are never overwritten. Moving the start later does not delete
    earlier rows.
  - **Admin can mark deliveries** on Delivery tracking: tap a row → Mark
    delivered, or Mark not delivered with a reason (the same four reasons the
    Delivery Boy App uses). Today and past days only; future days and skipped
    days can't be marked. Uses the existing `markDelivery`, so bills pick it up
    automatically.
  - **Open decision (needs the user):** backdated days are created as
    **pending**, and bills only count delivered rows. So a customer started in
    the past must have each of those days marked, or they are billed as zero.
    Options: (a) keep as is and mark each day by hand; (b) add a bulk "mark all
    pending days up to today as delivered" action per customer, which saves
    time but assumes every past day was delivered; (c) a range picker to mark
    a block of days at once. Not yet built.
  - Tests: `shared/ssd_shared/test/backdated_start_test.dart` (3 — one row per
    day at the correct rate across a price change, idempotent with existing
    marks, no delivery boy → no rows).
- **Delivery slots: Morning (default) / Evening, chosen per milk line, app-wide.**
  - A customer's milk is set as **lines**: one subscription per milk type per
    slot, each with its own quantity. Example: cow 1 L in the morning and
    buffalo 0.5 L in the evening, or both milk types in the morning only. Admin
    sets this on Add/Edit customer, under a Morning delivery and an Evening
    delivery section, each with Cow / Buffalo, grade and quantity.
  - There is no "Both" option and no quantity splitting. Each line is delivered
    at the quantity chosen for it, so the billing question from the earlier
    "both" design no longer arises.
  - Stored as `timeSlot` ('morning' or 'evening') on each subscription. Morning
    keeps the original subscription id (`<customerId>_<milkType>`), and evening
    adds `_evening`, so existing data still matches. Records written before this
    feature read back as morning.
  - Each `deliveries` row has a `timeSlot` and the same id scheme. **Every place
    that marks a delivery must pass the row's `timeSlot`**, or the mark lands on
    the morning row. Fixed in Admin tracking and both Delivery Boy mark buttons,
    and covered by `shared/ssd_shared/test/delivery_slot_test.dart`.
  - Shown on Admin tracking, the Delivery Boy list, the Customer dashboard
    ("Cow: 1 L (Morning)") and delivery history.
  - **Customer requests are per slot and per milk.** The request form asks for
    a date, Skip or Change quantity, a **milk** (for a skip, "All milk" is
    allowed; a quantity change needs one) and a **slot** (Morning, Evening or
    Both). `DeliveryExceptionModel` gained `slot`, and `milkType` is kept on
    skips. A null milk means all milk and a null slot means both slots, so
    existing Admin "No delivery" (skip-all) and per-milk quantity records behave
    as before. The planner now evaluates each milk line on its own: an exception
    applies to a line when its milk and slot match or are null. Admin's
    calendar still creates whole-day / per-milk exceptions, unchanged.
  - Exception ids include the slot only when there is one, so existing ids are
    unchanged.
  - **Slot filters:** Admin Delivery tracking (filter chips: Morning / Evening)
    and the Delivery Boy list (All / Morning / Evening, alongside search).
  - Tests: `shared/ssd_shared/test/slot_requests_test.dart` (7, skip per line,
    quantity per line, the whole-day skip and ids) and
    `Delivery Boy App/test/slot_filter_test.dart` (3).
  - **Open:** Admin's own calendar (Delivery calendar) has no slot choice yet,
    so an Admin-made skip or quantity change still covers both slots. Add a
    slot picker there if Admin needs per-slot control.
  - Tests: `delivery_slot_test.dart` (7, incl. two lines with different slots and
    quantities planned correctly, and the evening mark not touching the morning row).
- **Customer delivery calendar: tap a date to see and change that day.**
  Admin → Customers → ⋮ → Delivery calendar. The calendar now reaches a year
  back and forward. Tapping a date opens **CustomerDayScreen**:
  - **Past and today:** each delivery entry for that day, by slot and milk, with
    quantity, rate, amount, status and reason. Admin can mark delivered, mark not
    delivered (with a reason), change the quantity, skip the line, or set it back
    to pending (`FirestoreService.saveDelivery`, which allows any status, unlike
    the delivery boy's `markDelivery`). If a day has no entries yet, they are
    created from the subscription first.
  - **Future:** the planned deliveries for that day. Admin can skip a line or
    change its quantity; these are saved as approved exceptions for that milk and
    slot, and applied to any entry already generated for that day. "Remove skip"
    or "Remove change" undoes it.
  - Bulk changes (No delivery / Change quantity on several dates) are still
    there behind the **Select several dates** toggle, for upcoming dates only.
  - Not built: a status marker on each date in the calendar grid (the dots still
    show exceptions only), and changing the **rate** of a past entry (it keeps the
    rate effective on its day).
  - Tests: `save_delivery_test.dart` (2).
- **Bug fixed: deliveries, summaries and bills showed a price of 0.** Cause:
  `PricingService.pricesFor` filtered by `grade` inside the Firestore query.
  Price records saved before grades existed have no `grade` field, and Firestore's
  equality filter skips them, so those days were saved at a rate of 0. The Prices
  screen still showed the rate because it reads every record and fills in the
  default grade. **Fix:** the grade is now matched in code, so legacy records are
  found. Rows already saved at 0 are not rewritten by generation (it never
  overwrites a row), so they need a one-time repair: Prices screen → the
  build-icon button, "Fix deliveries priced at 0". It re-prices each such row at
  the rate effective on its own date, and leaves rows alone where no price
  existed on that date. Tests: `shared/ssd_shared/test/zero_rate_test.dart` (2).
  **Watch for:** any new Firestore query that filters on a field that older
  records may not have will silently miss them.
- **Found while verifying the 0-price fix on-device: a leftover duplicate
  price record.** On `ssd-farm`'s real data, Cow Standard had **two** open
  (no `effectiveTo`) price records — a legacy one from 23-Sep and the current
  one from 1-Oct, both ₹65. Cause: the *old*, buggy `pricesFor` (see the fix
  above) couldn't find the legacy record either, so `setNewRate`'s own
  close-previous-record step silently missed it when the 1-Oct rate was set
  (this happened before today's fix was on the phone). Luckily both rates were
  ₹65, so **no bill was ever priced wrong by this** — but it's exactly the kind
  of thing that could, if the two rates ever differed. `setNewRate` already
  self-heals this going forward now that `pricesFor` is fixed (confirmed by
  test); the existing leftover needed a one-time repair.
  - `PricingService.closeDuplicateOpenPrices()`: for every (milk type, grade)
    with more than one open record, keeps the latest `effectiveFrom` as
    current and closes the earlier one(s) the day before the next one starts —
    never changes a rate, never touches an already-closed record.
  - Folded into the same **Prices → build icon** button, run *before*
    re-pricing deliveries and bills, so those steps read a clean price
    history. The snackbar now reports all three counts.
  - Tests: `close_duplicate_prices_test.dart` (3 — closes a real duplicate,
    leaves clean data alone, and keeps a genuine rate change intact rather
    than averaging or dropping it).
  - **If you see "Closed N duplicate price records" when you next tap the
    button, that's this one-time cleanup catching up — nothing to worry
    about.** Check Reports afterward if you want to confirm nothing changed.
- **Left open / to confirm on device**: the full delete → recreate round trip
  with a real password, and the two edge cases above (a failed Auth delete,
  and deleting an Admin other than yourself). If an account ends up orphaned
  with no way to retry, it must be deleted in the Firebase Console
  (Authentication tab) by the user.

## What's DONE — post-launch: multi-grade milk pricing (Admin-only)

Also on `feature/ui-design-polish`. Requested so Admin isn't limited to one
rate per milk type — e.g. Cow milk can now have a "Standard" rate and a
"Premium" rate, priced and changed completely independently, while every
existing effective-dating guarantee from Requirements §4.5 (append-only,
closes the day before, past deliveries never repriced) keeps applying
per-grade exactly as it did per milk type. See Requirements §4.5.1 for the
full spec this implements.

- **Data model**: `PriceModel`, `SubscriptionModel` and `DeliveryModel` all
  gained a `grade` field (plain string), defaulting to a new
  `PriceModel.defaultGrade` ("Standard") wherever it's omitted — so every
  price record and subscription written before this feature existed is
  automatically treated as "Standard" with zero migration needed, and the
  common case (one rate per milk type) needs no extra taps anywhere.
  `DeliveryModel.grade` is stamped for audit/traceability only — it doesn't
  affect billing math, which already worked entirely off the `rateApplied`
  captured at generation time.
- **Pricing engine** (`PricingService`): `pricesFor`, `rateEffectiveOn` and
  `setNewRate` all now take an optional `grade` (default `Standard`) and
  scope their effective-dating/history-rewrite checks to that one
  (milk type, grade) pair only — changing one grade's rate never touches
  another's, including a different grade of the *same* milk type. Added
  `gradesFor`/`gradesFromPriceList` to list the grades currently defined for
  a milk type (Standard first, then alphabetical) for UI pickers.
- **Delivery generation** (`DeliveryPlanningService`, `plannedDeliveriesForDate`):
  `PlannedDelivery` now carries the subscription's `grade` through, and the
  per-day price lookup/cache is keyed by (milk type, grade) instead of milk
  type alone — so each customer's delivery is priced at *their own*
  subscribed grade's rate, effective on that exact date.
- **Admin UI**:
  - **Prices screen** (`price_list_screen.dart`): now shows one card per
    (milk type, grade) instead of one per milk type, an "Add a grade" action
    to define a new one (name + first rate + effective date), and the price
    history table gained a Grade column. Price-change notifications
    (Requirements §4.10) are now targeted precisely — only customers actually
    subscribed to *that* milk type + grade are notified (added
    `FirestoreService.customerIdsForGrade`), so a Premium-grade rate change
    no longer misleadingly notifies Standard-grade customers or vice versa.
  - **Add/Edit Customer screen**: a "Milk grade" dropdown appears per
    subscribed milk type, but **only when that milk type has more than one
    grade defined** — so a farm that never creates a second grade sees no UI
    change at all.
- **Admin-only, by design**: grade never appears anywhere in the Customer App
  or Delivery Boy App, or in any customer-facing text (notifications, bills,
  delivery history) — those all continue to show only "Cow"/"Buffalo", per
  the explicit requirement that this is purely an Admin pricing concept.
  Verified by grepping both apps for any `SubscriptionModel`/grade usage.
- Verified: all 5 packages (`ssd_shared` — 60 tests, up from 54 — Admin
  Mobile, Admin Web, Customer App, Delivery Boy App) analyze clean; new tests
  cover independent per-grade pricing, `gradesFor` ordering, grade
  propagation through the planner, and a delivery being priced at its own
  subscription's grade rather than the milk type's default.
- **Not yet done**: on-device confirmation from the user that creating a
  grade, assigning it to a customer, and seeing the right rate flow through
  to that customer's deliveries/bill all work end-to-end.

## What's DONE — post-launch: Play Store release prep (all 3 Android apps)

Branch `feature/play-store-release` (cut from `feature/admin-user-delete-recreate`,
so it carries that branch's unmerged work too). The user decided: publish **all
three** apps on Play, named **SSD Farm** / **SSD Farm Delivery** / **SSD Farm
Admin**, with cleaner package IDs.

- **New application IDs** (permanent once uploaded to Play):
  `com.ssdfarm.customer`, `com.ssdfarm.delivery`, `com.ssdfarm.admin`. Only
  `applicationId` changed. The Gradle `namespace` and Kotlin `MainActivity`
  package keep the old names (internal only, not user-visible). Each new ID was
  registered in Firebase with `flutterfire configure --platforms=android,ios
  --android-package-name=… --account=dairyfarmshreeshyam@gmail.com`, which
  regenerated `firebase_options.dart`, `firebase.json` and the gitignored
  `google-services.json` (only the Android `appId` changed; the iOS apps are
  untouched). The old Android Firebase apps are still registered; the user can
  delete them in Firebase Console once no one runs the old test APKs. **Old
  APKs on phones are now a separate app: uninstall them.**
- **Display names**: `android:label` and iOS `CFBundleDisplayName` →
  SSD Farm / SSD Farm Delivery / SSD Farm Admin.
- **Release signing in all three apps**: Customer and Delivery Boy got the same
  `key.properties`-or-debug-fallback signing config Admin already had. One upload
  keystore is meant for all three. Play App Signing is compulsory for new apps,
  so a lost *upload* key is recoverable via Play support (still: back it up).
- Versions → `1.0.0+1` in all four pubspecs. Explicit `INTERNET` permission in
  the Customer/Delivery main manifests (Firebase's merged manifest already added
  it; now it's explicit).
- **Privacy policy + account-deletion pages** (Play requires both):
  `firebase/hosting/{index,privacy,delete-account}.html`, with Firebase Hosting
  configured in `firebase/firebase.json` (free on Spark). **Deployed and live**
  (approved by the user; deployed as the dairy farm Firebase account via
  `--account`, so the CLI default login is unchanged):
  `https://ssd-farm.web.app/privacy.html`, `/delete-account.html`.
- **Accounts (user decision)**: Firebase work always uses the dairy farm Google
  account (pass `--account dairyfarmshreeshyam@gmail.com`; don't switch the
  CLI default). The Play Store apps are published from the developer's own
  Google account's Play Console, not the dairy farm account.
- **Store assets/docs**: `docs/play-store/graphics/` (512px icon, one 1024×500
  feature graphic per app, generated from the logo), `docs/play-store/LISTINGS.md`
  (names, short/full descriptions, categories, plus answers for App access,
  content rating, target audience, declarations and Data safety), and
  `docs/play-store/RELEASE_GUIDE.md` (the user's step-by-step).
- Verified: `flutter analyze` clean and all tests pass in all five packages.
  Release `flutter build appbundle` was run for all three apps (debug-key
  fallback, since no keystore exists yet).
- **Left open**: everything in the release checklist under "What's PENDING".

## What's DONE — post-launch: delivery list follows customer changes; Admin edits any day (2 Dec 2026)

Branch `fix/delivery-list-sync` (cut from `feature/admob-banners`). The user
reported: changing a customer's quantity or milk type didn't change the daily
delivery list, a deactivated customer stayed on it, and Admin couldn't edit
every day's milk. They also said **do not delete anything**.

- **Cause**: `generateDeliveries` only *created* missing rows and never touched
  an existing one. Today's rows (made when Admin opened Delivery tracking)
  kept the old quantity, milk type, grade and delivery boy, and a deactivated
  customer's rows stayed.
- **Fix: `DeliveryPlanningService.syncDeliveries`**. It brings existing rows
  from **today onward** in line with the customer's current setup: quantity,
  grade and rate, delivery boy, and approved skips and quantity changes. It
  only touches rows that still follow the plan: status pending or skipped,
  no `markedAt`, and no `adminEdited`. Delivered or not-delivered rows,
  Admin's own corrections and **every past day are never changed**.
- **Nothing is deleted.** A row that no longer belongs on the list (customer
  deactivated or deleted, no delivery boy, or that milk line is no longer
  subscribed) gets the new `removed: true` field (`DeliveryModel.removed`),
  plus status skipped, quantity 0 and a remark such as "Removed from list:
  customer deactivated". Every `FirestoreService` delivery read filters out
  removed rows in code: the boy's list, Admin tracking, customer history and
  reports. Older rows have no `removed` field, so a query filter would miss
  them. Reactivating the customer restores the same row.
- **When it runs**: `generateDeliveries` syncs first, which covers tracking
  open and Refresh. The new `refreshCustomer(id)` (sync today through a year
  ahead, then create today's missing rows) runs after saving on Add/Edit
  customer, after deactivate or reactivate in the customer list, after
  approving a request, and after future-day skips and quantity changes in the
  day editor (which now sync instead of hand-editing the row, so removing a
  skip also restores the row).
- **`saveDelivery` now stamps `adminEdited: true`**, so a hand correction
  (for example 3 L for one day) is never overwritten by the plan.
- **Admin can edit any day from Delivery tracking**: tapping a row on any date
  and in any status (skipped or future included) opens a sheet. On today and
  past days it has quick Mark delivered / Mark not delivered, and it always
  has **Edit this day**, which opens `CustomerDayScreen` (quantity, skip,
  status, or planned changes for a future day). Before, future and skipped
  rows could not be opened.
- Tests: `shared/ssd_shared/test/delivery_sync_test.dart` (7). Covered:
  quantity change, milk type change, deactivate and reactivate, delivery boy
  change, delivered / Admin-edited / past rows untouched, an approved skip
  added and removed, and a tracking refresh hiding a deactivated customer.
  `ssd_shared` has 102 tests; Admin 10, Customer 6 and Delivery Boy 9 tests
  pass; all five packages analyze clean.
- **Not verified on a phone yet.** Rows created before this change that Admin
  had edited by hand have no `adminEdited` flag. For those, only an unmarked
  row dated today or later could be re-synced to the plan.
- **Left open**: a deleted customer's rows are flagged removed only on the
  next tracking open or Refresh (there's no customer left to re-read).
  Deactivating a *delivery boy* doesn't move his customers' rows; reassign the
  customers on Add/Edit and their rows follow.

## Release status, 14 Dec 2026 (version 1.0.0+4 built, upload pending)

- Public Play pages checked 14 Dec: SSD Farm and SSD Farm Delivery are live
  (serving 1.0.0 (3)); SSD Farm Admin's page is 404, so it is not public
  (still in review, rejected or paused: check Play Console → Publishing
  overview / Policy status). Play Console itself could not be opened (Chrome
  extension not connected).
- Nothing after 2 Dec had been uploaded. `develop` was merged into `main`
  and all three apps raised to `1.0.0+4`; release `.aab`s built from `main`
  with the upload keystores (`build/app/outputs/bundle/release/app-release.aab`
  in each app folder).
- **Sent for review 14 Dec 2026, all three apps, Production `1.0.0 (4)`.**
  The user dragged each `.aab` into Play Console (the browser tool can't
  upload files over 10 MB); Claude Code wrote the release notes, saved and
  sent each release. Admin's send restarted the review that had been running
  since 10 Dec (user's decision).
- Admin's 9 Dec rejection was "Login credentials are incorrect" (App content
  → Sign in details). The user must keep a working Admin login there, or
  Google rejects it again.

## Release status, 2 Dec 2026 (version 1.0.0+3)

- All three apps are at `1.0.0+3` (version code 2 had already been uploaded
  to Play from older code). Signed release APKs for side-loading are at
  `C:\Users\admin\Desktop\SSD Farm APKs\SSD-Farm-{Customer,Delivery,Admin}-1.0.0.apk`.
  The user shares them with members until the Play listing is live.
  APKs side-loaded this way are signed with the upload key, while Play
  installs are re-signed by Google, so members must **uninstall the APK
  before installing from Play** (their data is in Firebase; they just log in
  again).
- Play Console (developer account "Crackers & Gamer"): each app's "Closed
  testing - Alpha" draft release now holds only `3 (1.0.0)`. The crashing
  version 1 and the older version 2 were removed. Phone screenshots were
  uploaded (Customer 5, Delivery 2, Admin 4), taken on the Redmi with the
  test customer only and cropped to 1080×2132, which removes the test-ad
  banner and the nav bar and keeps the ratio within 2:1. Listings are saved
  as drafts.
- **2 Dec 2026, later: SSD Farm and SSD Farm Delivery sent for review**
  (closed testing - Alpha, `3 (1.0.0)`; Publishing overview shows "Changes
  in review"). The user filled in Sign in details and the countries.
  Claude Code completed Target audience (18 and over only, no further
  questions), submitted Data safety, published the store listings
  (new step: AI asset declaration, "Don't label assets", because the icon
  and graphics were generated by code from the logo and the screenshots are
  real) and sent the changes. SSD Farm Admin followed the same day, once the user saved its Sign in
  details: Target audience (18+), Data safety, listing (AI declaration: no)
  and release sent; all three apps show "Changes in review".
- **Approved (closed testing live)**: SSD Farm and SSD Farm Delivery passed
  review the same day (Home: "Closed testing", tracks Active). Join links:
  https://play.google.com/apps/testing/com.ssdfarm.customer and
  https://play.google.com/apps/testing/com.ssdfarm.delivery (Play page:
  https://play.google.com/store/apps/details?id=com.ssdfarm.customer /
  ...delivery). Only accounts on the "SSD Farm testers" list can join.
  SSD Farm Admin was still in review.
- **Production releases submitted (all three apps)**: the developer account
  (created 2018) is exempt from the 12-tester / 14-day rule, which only
  applies to personal accounts created after Nov 2023, so Production was
  open. Each app got a Production release `1.0.0 (3) - first public
  release` (the same reviewed version 3 bundle, added from the library) with
  full rollout to the countries set by the user, sent for review from
  Publishing overview ("Changes in review"). Once Google approves, the
  apps are public at https://play.google.com/store/apps/details?id=com.ssdfarm.customer
  (and .delivery, .admin).
- The blockers below were resolved for Customer and Delivery (kept for history):
- Still blocking "Send for review" (user-only):
  1. App content → **Sign in details** for each app (the test mobile number
     and password; Claude Code doesn't enter passwords), which unlocks
     **Target audience** (18+) and the **Data safety** submit.
  2. **Countries**: the Alpha tracks are "synced with Production". The
     country table selects every row, but its Edit button stays disabled
     under automation. The user sets countries in Production → Countries /
     regions (or unsyncs the track).
  3. Personal developer account: 12+ testers opted in for 14 days before
     Production access (the tester list has 2).

## What's DONE — Delivery tracking no longer shows raw ids (3 Dec 2026)

- **Problem:** Admin's Delivery tracking listed some entries under a random
  code instead of a name, on various dates. The code is the customer's
  Firestore id. "Delete user" (`deleteUserProfile`) removes `customers/{id}`
  but deliberately keeps delivery/bill/payment history, and the list fell
  back to `d.customerId` when no profile was found. Past or already-marked rows
  are history, so the sync never flags them `removed`. The test accounts that
  were deleted and recreated during release prep left such rows behind.
  Separately, the name lookup was re-run on every stream update, so names
  could briefly flash as ids.
- **Fix (`delivery_tracking_screen.dart`):**
  - Rows whose customer no longer exists are left out of the list and the
    totals, with a small "N entries of deleted customers hidden" note.
  - The list waits for names (spinner) instead of showing ids.
  - The lookup future is cached while the set of customer ids is unchanged.
  - The data itself is untouched (history kept).
- **Reports** (Delivery, Collection, Customer activity) show
  "Deleted customer" instead of the id.
- Open: needs on-device confirmation from the user.

## What's DONE — a quantity edit reaches unmarked past days (3 Dec 2026)

- **Problem:** H-968G was edited from 7 L to 6 L with start date 1 Dec. Delivery
  tracking still showed 7 L (Pending) on 1 Dec, because the sync after a save
  only touched rows from today onward.
- **Fix:** `refreshCustomer` now syncs from the earliest subscription start
  date (`syncDeliveries(includePast: true)`). A subscription has a single
  quantity for its whole span, so an unmarked, non-Admin-edited past row should
  match it.
  - Delivered / not-delivered and Admin-edited rows are still never touched.
  - Deactivating or removing the delivery boy still only hides rows from today.
  - Bills are unaffected (only delivered rows are billed).
- Existing rows update the next time the customer is saved (Edit → Save) or a
  request is approved. A tracking Refresh doesn't backfill past days.
- Test: `delivery_sync_test.dart` covers past unmarked rows changing while
  delivered rows stay. 119 shared tests pass.

## What's DONE — customer logins without a profile: flagged, deletable, prevented (4 Dec 2026)

- **Problem:** 9983792917 could log in, but the profile was empty and the
  customer could not be found in the Customers list. This means
  `users/{uid}` (role customer) exists but `customers/{uid}` does not. The
  exact path that left it like this could not be confirmed, since there is no
  data access from the dev machine.
- **Fixes:**
  - **Users & logins:** a customer login with no customer profile is listed
    first, in red: "No customer profile — delete this login and add the
    customer again". Delete uses the existing dialog, which needs that login's
    password and removes the Auth login, `users`, `customers` and
    subscriptions.
  - **Add customer:** if writing the customer profile fails after the login
    was created, the login is now deleted again (as Create login already
    did), so no half-made account is left. The message then says "Nothing was
    saved — tap Save to try again".
- **User action pending:** delete 9983792917 in Users & logins (needs its
  password), then add the customer again from scratch. Delivery, bill and
  payment history under the old uid is kept by design and doesn't attach to
  the new account.

## What's DONE — "All societies" / "All delivery boys" filters reset again (4 Dec 2026)

- **Problem:** in Delivery tracking, after choosing a society, choosing
  "All societies" did nothing; the filter stayed on.
- **Cause:** Flutter's `PopupMenuButton` treats an item whose value is `null`
  as a cancel, so `onSelected` never fired.
- **Fix:** those items now use `''`, and the handler maps `''` back to `null`.
  This applies to:
  - Delivery tracking (society and delivery boy);
  - the Customers list (society);
  - the Collection, Consumption, Delivery and Outstanding dues reports.
- **Rule for new code:** never use `value: null` for a PopupMenuItem.
- Open: on-device confirmation from the user.

## What's DONE — "already exists" number that can't log in (4 Dec 2026)

- **Problem:** adding a customer with +91 99837 92917 said "A login for this
  mobile number already exists", yet that number could not log in. The
  number had a Firebase Auth login but no customer profile. Possible causes:
  - an earlier create stopped after the login was made (the retry uid lived
    only in screen state, so leaving the screen lost it);
  - or a delete removed the profile, but its Auth step failed.
  The client SDK cannot delete or reset another user's login without its
  password.
- **Fix:** on `email-already-in-use`, Add customer now checks the entered
  password against the existing login (`AuthService.uidForExistingLogin`, on a
  temporary app).
  - **Password matches, and no customer has that uid:** `users/{uid}` is
    rewritten as an active customer (`FirestoreService.restoreCustomerLogin`)
    and the save continues normally, so the customer can log in.
  - **The customer already exists:** names them, and points to the Inactive
    filter.
  - **Delivery boy or admin login:** says so.
  - **Wrong password:** explains, and points to Firebase Console →
    Authentication to delete `<mobile>@ssdfarm.app` (user-only step).
- Test: `restore_customer_login_test.dart` (3 tests). 122 shared tests pass.
- ✅ Confirmed by the user on 4 Dec 2026: 9983792917 created and able to log
  in. Merged to `develop` and `main` and pushed, together with the 3 Dec work
  (tracking ids, past-day sync, any-day Admin edits with notifications).
  Those features still need explicit on-device confirmation.
- The Play Store build in review (1.0.0+3) has none of these; they ship in the
  next update (1.0.0+4) after Google approves the current release.

## AdMob after the Play launch (31 Dec 2026): store links done, verification pending

All three Play listings are public (checked 31 Dec 2026).

- **Store links:** all three AdMob apps are linked to their Play listings.
  Admin was the one still missing; linked today.
- **`app-ads.txt` deployed** to <https://ssd-farm.web.app/app-ads.txt>. It was
  committed earlier but never deployed, so AdMob's crawler got a 404 and could
  not verify the apps. Only that file was new in the hosting deploy.
- **Checked, no change needed:** App IDs and banner unit IDs match the code, the
  EU consent message is published for the 3 apps, Policy center has no issues,
  and each Play listing shows "Contains ads" and the ssd-farm.web.app website.
- **Open:** AdMob still shows "Requires review / limited ad serving" for all
  three, from its crawl before the deploy. Once it re-crawls, each app should
  verify; if not, AdMob → Apps → "Verify app" → "Check for updates". Real ads
  stay limited until the status is "Ready".
- **Open, user's decision:** no US state privacy message exists in AdMob
  (matters only for users in the US). iOS still uses test IDs.

## Release status, 31 Dec 2026 (version 1.0.0+8 of all three apps)

- The user asked to test everything on the phone and publish. All phone checks
  passed on the TEST apps (local emulator), "Approve instead" included.
- Contains the two features below: request periods and Admin request history.
- **Order:** Delivery and Admin go live first. The Customer App follows only
  once every driver and Admin phone runs +8 (see RELEASE ORDER below).
- **Submitted for Google review, 31 Dec 2026:** Delivery +8 and Admin +8
  (Production, 100%). They publish on their own once approved (managed
  publishing is off).
- **Customer +8: also submitted, 31 Dec 2026** (Production, 100%). The user
  chose not to wait for the other two, so the order above was not kept. Until
  every driver and Admin phone runs +8, do not approve a skip "Until I change
  it": older builds count it as one day.
- The Customer +8 bundle was built with formatting-only edits to the bill, home
  and delivery history screens; they are committed now, no change in behaviour.
- All three passed Google's quick checks and are in review (31 Dec 2026).
- Git: pushed to feature, develop and main. A 403 on push means the wrong GitHub
  account is active in `gh`; the repository owner's account must be active.

## BUILT, tested on the phone with test data, released as 1.0.0+8 — Admin request history (31 Dec 2026)

Same branch, `feature/customer-request-periods` (not merged). Client request:
see the approved requests of a day, so they can be modified if needed.
- **Admin → Approval queue** now has two tabs, **Pending** and **History**
  (`request_history_view.dart`): previous / next day or a date picker,
  Delivery day or Asked / answered, status filter. Cards show when it was
  asked and answered, and "Set by Admin" for calendar changes. Actions: Change
  quantity, Cancel approval, Approve instead, Approve / Reject (pending), Open
  calendar. Shift changes are listed view-only. Admin Web shares the screen.
- **Modifications apply from today** (`cancelApprovedRequests`,
  `changeApprovedQuantity`, `approveRejectedRequests`). A running open-ended
  change gets an `endDate` of yesterday instead of being rejected or deleted;
  otherwise the delivery sync would turn past skipped days back into milk due.
  The calendar's Remove had that same problem and now stops it from today.
- New fields: `answeredAt` (requests and shift requests; empty on ones answered
  before this build, so those are found by the day they were asked) and
  `endDate`. No Firestore rule or index change.
- A modified request keeps its place in "newest wins": changing the litres of
  an older request has no effect on days a newer one already covers. Use the
  calendar to set such a day directly.
- **Tests:** shared 189, Customer 10, Admin 23, Delivery 12 pass; analyze
  clean. Phone (TEST app, local emulator): filters, dates, quantity change,
  and stopping a skip begun 3 days earlier (past days stayed skipped, today's
  milk came back).
- **Release order** (below) applies here too: older Delivery and Customer
  builds ignore `endDate`, so they would keep applying a change Admin stopped.

## BUILT, tested on the phone with test data, released as 1.0.0+8 — requests for one day, several days or until changed (31 Dec 2026)

Branch `feature/customer-request-periods` (not merged). Client request:
customers could change quantity only for one day or permanently, not for a
fixed number of days; the user then asked for every option for skips too, and
for today to be allowed.
- **Customer App, Change / skip delivery:** "For how long" (One day / Several
  days up to 31 / Until I change it) for both Skip and Change quantity, and
  Today / Tomorrow / Other date. Today is refused once that milk is marked.
  An approved open-ended skip has a **Start milk again** button.
- **Overlap rule changed (user decision): the newest approved request wins**,
  by `createdAt`, replacing "latest start date wins". Skips are protected (see
  REQUIREMENTS §5.5 item 7 and `plannedDeliveriesForDate`): an open-ended
  quantity change never cancels a booked day/range skip.
  Side effect: it does replace a one-day *quantity* change booked earlier for
  a later date.
- **Shared:** a skip may now be `onward`; "start milk again" is an onward
  `quantityChange` with no `requestedQty` (`isResume`); `isReplacedBy`,
  `markedDeliveries`; `utils/request_text.dart` (`describeRequest`,
  `requestDates`) replaces the copies in the Customer and Admin screens.
  Approval notifications now say quantity or skip, and the period (a range
  always said "skip delivery" before).
- **Admin App:** the approval card notes a request that starts today; the
  calendar's Upcoming changes also lists running open-ended changes, and
  removing one updates today's list; a skipped upcoming day offers "Deliver
  this day: set quantity".
- No Firestore rule or index change. Existing data is unaffected in format.
- `fake_cloud_firestore` added to the Customer App as a dev dependency.
- **Tests:** shared 177, Customer 10, Admin 21, Delivery 12 pass; all five
  packages analyze clean.
- **RELEASE ORDER MATTERS:** Delivery and Admin must be updated on every phone
  **before** the Customer App goes out. Older builds read an open-ended skip as
  a one-day skip (milk would go out from the second day), and an older Admin
  cannot display a "start milk again" request for all milk.
- **Phone test (31 Dec, all three TEST apps on the Redmi against the local
  emulator, live data untouched; driven by Claude Code over USB):** range
  quantity, skip today → driver's "No milk today", today refused once marked,
  edit, cancel, open-ended skip + Start milk again, Admin removing a skip, and
  the planned quantity of 12 January days all correct. Fixed from it: calendar
  dots now cover every day an open-ended change runs (only its first day was
  marked), and the "already done" hint.
- **SSD Admin TEST app added:** `--android-project-arg ssdTest=true` now works
  for Admin too (`com.ssdfarm.admin.test`; needs a gitignored
  `src/debug/google-services.json` with that package, copied from the
  `com.ssdfarm.admin` client).
- **Open:** the user's own check; version bumps and release; the Admin
  calendar itself still creates only day-by-day changes. Cosmetic, existing in
  all apps: the tick on a selected chip is dark on navy, almost invisible.

## What's DONE — delivered with a different quantity at the door (25-26 Dec 2026, phone-tested; 1.0.0+7 submitted to Play)

Branch `feature/driver-delivered-quantity`. The user asked for this: a
customer who normally takes 2 L may take only 1 L when the delivery boy is
at the door. It is a delivery, just with another quantity.
- **Delivery Boy App:** "Delivered, different quantity" on each unmarked card
  and in the Change sheet. The dialog (`delivered_quantity_dialog.dart`) has
  quick amounts and a litres box; less or more is allowed, 0 L is refused,
  and more than 50 L (or twice the plan, if higher) is refused as a typing
  mistake. No Admin approval is needed.
- **Shared:** new optional `deliveries` field `plannedLitres`, set only when
  the given quantity differs; `quantityLitres` is what was given, so bills,
  reports and summaries need no change. `DeliveryModel.markedByDeliveryBoy`
  sets both plus the remark "Quantity changed at delivery: 2 L → 1 L", which
  Admin and the customer's delivery history already show. No rules change.
- **Undo / Not delivered / Skip** (Delivery Boy App and Admin) go back to the
  planned quantity.
- **Bottle packing** keeps counting the planned litres (that was packed).
- **Limits:** the customer gets no notification (only Admin may create them);
  a bill already generated for that period is not refreshed by the delivery
  boy's mark, Admin must re-generate it (same as every delivery boy mark).
- Tests: shared 160, Admin 21, Admin Web 1, Delivery 12, Customer 6 pass;
  `flutter analyze` clean in all five.
- **Two older bugs found by the phone test and fixed:**
  - Admin's customer day screen, the bill's day list and the list builder read
    `watchX(...).first`, which returns the phone's saved copy, so a delivery
    boy's newer mark was missed even after Reload (and an Admin edit could
    overwrite it). They now use one-time server reads (`getDeliveries`,
    `getExceptions`). Rule: never use a stream's `.first` for a one-time read.
    Bill totals were never affected.
  - `markDelivery` replaced the whole row and dropped `adminEdited`, so after
    an Undo the sync reset Admin's own quantity or extra delivery to the
    subscription. It now merges and keeps the flag.
- **Phone test (26 Dec, user's Redmi, live data, "Vishnu Test"):** 0 L
  refused; 2 L -> 1 L saved with the note; Admin day screen after Reload 1 L,
  Rs 85; Undo back to 2 L; entry survived an Admin restart (sync). Test
  entry removed. Not checked on the phone: the bill, Not delivered after a
  change, and bottle packing (automated tests or code only).
- Tests now: shared 162, Admin 21, Admin Web 1, Delivery 12, Customer 6.
- **adb over Wi-Fi:** this PC often misses the phone's announcement; the
  phone was reachable on its port all the time. Connect straight to
  `<phone ip>:<port>` instead of waiting for `adb mdns services`.
- **Release 1.0.0+7:** Delivery and Admin 7 (1.0.0) submitted for Play review
  on 26 Dec 2026 (100% rollout, managed publishing off, so each goes live once
  approved); quick checks were still running. Version 6 of both was published
  on 25 Dec. The Customer app stays on +5.
- **GitHub:** `main`, `develop` and this branch pushed 26 Dec 2026.
- **Open:** Play approval of version 7. **Admin Web has never been published
  online** (checked 26 Dec): `ssd-farm.web.app` holds only the privacy and
  account-deletion pages, which Google Play needs, and it has only been run
  locally. If it is ever published, use a separate Hosting site; deploying it
  over `ssd-farm.web.app` would remove those pages.
  **User decision (26 Dec 2026): don't publish Admin Web until they say so;
  only the apps are published.**

## What's DONE — undoing a skip brings the quantity back (24 Dec 2026)

Branch `fix/skip-restore-quantity`. The user reported that an entry skipped
by mistake and changed back to delivered / not delivered showed 0 L until the
quantity was typed again. **Cause:** a skipped row is stored with 0 L and
changing its status kept that 0; delivered at 0 L was billed as ₹0.
- **Shared:** new optional `deliveries` field `quantityBeforeSkip`, saved
  when Admin skips an entry and on rows made or synced as skipped. No rules
  change or migration needed. `DeliveryPlanningService.quantityToRestore`:
  own quantity, else `quantityBeforeSkip`, else the subscription with any
  approved quantity change. A skipped `PlannedDelivery` now carries that
  changed quantity too.
- **Admin (phone and Web):** Mark delivered / not delivered / Set to pending
  in the day screen, and both marks in Delivery tracking, put the quantity
  back; the message shows it ("Marked delivered (2 L)"). If none is known,
  the quantity box opens; Cancel changes nothing. Change milk on a skipped
  entry carries the quantity over.
- **Admin report "Delivered with 0 L (to correct)":** lists existing bad
  entries (all dates). Nothing is corrected automatically; tapping one opens
  that day, and correcting it refreshes the bill.
- **Delivery Boy App:** a row with 0 L gets the planned quantity when marked;
  if none is known, Delivered is refused with "Ask Admin to set it first".
- **Customer App:** no screen change needed; it shows the corrected row.
- **Known limit:** entries skipped before this fix use the subscription's
  *current* quantity, which may differ from that day's.
- Tests: `shared/ssd_shared/test/skip_restore_quantity_test.dart` (8) and
  `Admin App/Mobile app/test/skip_restore_screen_test.dart` (4, needs the new
  dev dependency `fake_cloud_firestore`).
- **Admin Web tested on live data (24 Dec 2026, local release build, test
  customer "Vishnu Test", 14 Dec Morning):** an entry skipped before the fix
  came back at 1 L, Rs 85 on Mark delivered; set to 3 L, then skip -> pending,
  skip -> not delivered, and skip -> delivered from Delivery tracking all
  gave 3 L. Entry left Skipped as before. The 0 L report found **no** live
  entries, so nothing needs correcting. The refreshed bill itself was not
  opened, and the "ask for quantity" box was only checked by automated tests.
- **Phone tested (25 Dec 2026, user's Redmi over wireless debugging, release
  APKs with the same code, versionCode 5):** Admin: Morning came back at 1 L
  ("Marked delivered (1 L)"), Evening at its own 1.5 L; both put back to
  Skipped; 0 L report opens, empty. Delivery Boy App: opens to today's list;
  its 0 L guard was not tried on the phone.
- **Release 1.0.0+6 (Admin and Delivery only; Customer stays on +5):** merged
  to `develop` and `main` locally; signed AABs in
  `E:\VsCodeWorkSpace\SSD-Farm-APKs\1.0.0-build6\play-upload\`; **Delivery
  and Admin 6 (1.0.0) submitted for Play review on 25 Dec 2026** (100%
  rollout, managed publishing off, so each goes live once approved). Delivery
  passed the quick checks; Admin's were still running. If an upload says
  "Couldn't upload", look in Add from library first: Admin's was there.
- **GitHub:** pushed 25 Dec 2026. Git's default login on this PC is an account
  without access (403); the owner account is also signed in to `gh` and was
  used for the push.
- **Open:** Play approval of both apps; Admin Web not deployed.

## What's DONE — Bottle or Bucket customers (18 Dec 2026, phone-tested on live data)

Branch `feature/customer-bucket-packing`. The user asked for a bucket option:
a bucket customer's milk goes in one bucket of exactly their quantity
instead of bottles, and the packing sheet counts it that way. Their only
bucket customer today is **Sagar Patel** (Flat 101, Floor 1: 9 L buffalo
morning, 20 L buffalo evening, one bucket each).
- **Decisions (user, 18 Dec):** bucket size = the exact quantity (no fixed
  sizes); each bucket is shown with its milk, "9 L Bucket (B)"; the
  automatic 6 L bottle rule is removed (it existed for Sagar Patel).
- **Shared:** `PackingType` (bottle / bucket, missing = bottle);
  `CustomerModel.packing` (`packing` field); `BottlePacking` rewritten:
  `PackingLine.bucket`, buckets per milk grouped by size, bucket customers
  listed by name in the litres part, `TOTAL BUCKETS` in the text, no 6 L.
- **Admin:** Add/Edit customer has a Packing picker (Bottle / Bucket) under
  Delivery shift; Customers list shows "Bucket".
- **Delivery:** card shows "· in 1 bucket"; Bottle packing page shows
  buckets per milk and total buckets.
- **Customer:** Profile shows Packing (read-only).
- **Rules:** a customer can't change their own `packing` (missing =
  bottle, like `shift`). Emulator checks 18/18. **Not deployed yet (needs
  the user's OK).** The live apps' profile save uses `update`, so it never
  removes the field.
- **Bills/prices:** unchanged (per litre).
- **Live data change (user-confirmed):** the bucket customer is saved as
  **"H-968G 1st Floor"**, Railway Colony (final address "H-968G, Sagar
  Patel, Railway Colony"; buffalo 9 L morning, 20 L evening). Set to
  Bucket with the new Admin app on 18 Dec; nothing else changed.
- **Phone test (release 1.0.0+5 on the user's Redmi, live data):** Admin
  form shows Packing; list shows "Buffalo · Evening shift · Bucket";
  Delivery packing for tomorrow morning: B (H-968G 1st Floor) 9 L,
  "9 L Bucket (B) 1", Total buckets 1, his milk not in bottles; evening:
  "20 L Bucket (B) 1", 0 bottles; his delivery cards show "in 1 bucket".
- Release APKs rebuilt with this and copied to
  `E:\VsCodeWorkSpace\SSD-Farm-APKs\1.0.0-build5\`.
- **Rules deployed** to ssd-farm on 18 Dec with the user's OK.

## Release status, 18 Dec 2026 (version 1.0.0+5 sent for review)

- 1.0.0+4 of all three apps was approved and is live (Customer and
  Delivery published 14 Dec, Admin 17 Dec).
- `develop` merged into `main` (bucket packing included); release AABs
  built from `main` and copied to
  `E:\VsCodeWorkSpace\SSD-Farm-APKs\1.0.0-build5\play-upload\`.
- Production releases **5 (1.0.0)** created for SSD Farm Admin, SSD Farm
  Delivery and SSD Farm (Customer) with release notes, and **sent for
  review** on 18 Dec (full rollout; managed publishing off, so each goes
  live by itself once approved). The user drag-dropped each AAB (the
  browser tool can't upload files over 10 MB).
- **Open:** watch for approval or rejection in Play Console. Admin's
  reviewer login ("Sign in details") must work, or it is rejected again.

## Release build 1.0.0+5 for checking (15 Dec 2026)

- `develop` now has everything (Bottle packing merged); all three apps
  bumped to **1.0.0+5**.
- Release APKs (live Firebase, release-signed) installed on the user's
  Redmi over the existing apps (data and logins kept; versionCode 5
  confirmed) and copied for sharing to
  `E:\VsCodeWorkSpace\SSD-Farm-APKs\1.0.0-build5\` (Customer, Delivery,
  Admin). Not uploaded to Play: 1.0.0+4 is still in review.
- Test apps removed from the phone; local emulator stopped.
- **Open:** the Bottle packing refresh fix is checked on the user's
  phone with this build (the emulator re-check was blocked by the PC's
  Wi-Fi being "Public" on a new network); the 6 L rule decision.

## What's DONE — Delivery Boy App: menu drawer and Bottle packing page (15 Dec 2026)

Branch `feature/delivery-bottle-packing`. The user asked for a page that
shows the day's packing sheet (litres per milk, 1 L / 0.5 L / 6 L bottles)
in the format they share on WhatsApp.
- **Menu drawer** on the main screen: Today's deliveries, Bottle packing,
  Summary, Log out (Summary and Log out moved out of the app bar; the
  notification bell and ad privacy button stay there).
- **Bottle packing** (`bottle_packing_screen.dart`): Tomorrow (default) or
  Today; **slot-wise, Morning or Evening, never both together** (user
  request: packing is done per slot; Morning is the default, the heading
  reads "Total for tomorrow morning" and the copied text matches); litres
  per milk, 6 L orders by customer, total; bottles per milk and totals;
  "Copy as text" in the shop format. Refresh and the Today / Tomorrow
  switch reload from the server (the page keeps its own load state; a
  `FutureBuilder` version kept showing the first result after refresh on
  the phone, and an older load can no longer overwrite a newer one).
- **Shared:** `getCustomersForDeliveryBoy` reads the server first (cache
  only when offline), so a customer Admin just paused or re-activated is
  counted correctly.
- **Shared:** `utils/bottle_packing.dart` (`BottlePacking.from`, rules: 6 L
  or more → 6 L bottles by customer, leftover and everything else → whole
  litres in 1 L, rest in 0.5 L rounded up; `toText`);
  `DeliveryPlanningService.finalDayForDeliveryBoy` (existing rows win, the
  plan fills customers without a row; writes nothing).
- **Rules:** none needed (reads only what the driver already may).
- **Tests:** shared 143 (5 new, incl. the user's sample sheet: 8 L cow,
  22.5 L buffalo, one 6 L → 24 × 1 L, 13 × 0.5 L, 37 bottles, 1 × 6 L);
  Delivery 9 pass; analyze clean. The user's sample said "TOTAL MILK -
  37.5" but its lines add to 36.5; the page adds them up itself.
- **Open (decision):** the 6 L rule is automatic by quantity (any order of
  6 L or more); if only some customers get 6 L bottles, a per-customer
  setting would be needed. Ships with 1.0.0+5.
- **Phone test (15 Dec, TEST app against the local emulator, live data
  untouched):** drawer and page open; tomorrow morning 1.5 L cow + 2 L
  buffalo = 3.5 L (1×1 L + 1×0.5 L cow, 2×1 L buffalo); a 6 L test
  customer shows as "B (Sagar Test) 6 L", total 9.5 L; Evening shows only
  the evening line (1 L cow). Refresh re-check after the reload fix: see
  below.

## What's DONE — Customer: multi-day skip, edit/cancel a pending request (15 Dec 2026)

Branch `feature/customer-request-edit-range`. The user reported a request
sent by mistake could not be edited or cancelled, and skipping 2-3 days
needed one request per day.
- **Customer App, Change / skip delivery:** a skip takes a first day and an
  optional last day (up to 31 days) and is sent as one request. Pending
  requests show **Edit** and **Cancel request**; answered ones don't. A
  multi-day skip shows as one entry ("Tue 16-Dec to Thu, 18-Dec-2026 (3
  days)").
- **Bug fixed:** a customer skip used to be saved as a *morning-only* skip
  for all milk (the milk and slot pickers were hidden, and the slot
  defaulted to Morning), so an evening delivery still went out and a
  customer with cow and buffalo could not skip just one. The skip form now
  shows **Milk** (Cow / Buffalo / Both — the picker appears when the
  customer takes more than one milk) and **Morning / Evening / Both**
  (default Both), like the quantity form. Planner tests added: a cow-only
  skip still delivers buffalo; a pending skip changes nothing.
- **Shared:** `DeliveryExceptionModel.groupId`; `groupRequests()`;
  `FirestoreService.submitRequests`, `cancelRequests`, `replaceRequests`
  (edit = withdraw + send, one batch), `respondToRequests` (one decision
  and one notification for a whole group). Stored one record per day, so
  the planner, the driver's app and old Admin builds need no change (old
  Admin builds just list each day separately).
- **Admin App, Approval queue:** a multi-day skip is one card; Approve /
  Reject answers every day of it.
- **Firestore rules:** a customer may delete their own request while it is
  `pending` (cancel / edit); still never update or approve it. Emulator
  checks 16/16. **Deployed to `ssd-farm` on 15 Dec 2026 with the user's
  OK.**
- **Customer App test build:** `--android-project-arg ssdTest=true` on a
  debug build installs a separate "SSD Customer TEST" app
  (`com.ssdfarm.customer.test`, debug-only google-services.json), same as
  the Delivery Boy App, so on-phone tests never replace the real app.
- **Tests:** shared 138 (7 new), Customer 6, Admin 16 pass; all apps
  analyze clean.
- **Open:** on-phone test (ships with 1.0.0+5).

## What's DONE — Driver can change or undo a mark (15 Dec 2026)

Branch `fix/delivery-boy-change-status`. The user reported a driver who
marks a delivery by mistake had no way to fix it.
- **Delivery Boy App:** a Delivered or Not delivered card now has a
  **Change** button. It opens a sheet offering the other status (Not
  delivered still asks for the reason) and **Undo: not marked yet**, which
  puts the row back to pending so the Delivered / Not delivered buttons show
  again. Skipped days still have no buttons (that is the customer's or
  Admin's decision). Only today's list is shown, so only today can be
  changed; Admin still corrects past days.
- **Shared:** new `FirestoreService.unmarkDelivery` (merge write: status
  pending, remark cleared, `markedAt` deleted, other fields kept). The
  driver's mark now also keeps the row's price `grade` (it used to reset it
  to the default when marking).
- **Rules:** no change needed; the deployed update rule already lets a
  driver change only his own rows. Emulator checks now 12/12 (added: undo
  own mark allowed, undo another driver's mark denied).
- **Tests:** shared 131 pass (1 new: mark, change, undo back to pending).
- **Open:** on-phone test of the Change button with the TEST app (blocked
  until the MIUI "Install via USB" prompt is tapped); ships with 1.0.0+5.

## What's DONE — Delivery Boy App builds its own day at 12 AM; live list; skip notes (15 Dec 2026)

Branch `fix/delivery-boy-live-day`. Asked for: the fixed milk (quantity) must
be on the delivery boy's list for each day from 12 AM; changes must show on his
phone at once; a skipped / cancelled / not-delivered delivery must still show,
with no buttons and a highlighted note.

- **Why it was missing before:** the day's rows were only created by the
  Admin app (on login/open, Delivery tracking, or saving a customer). If Admin
  didn't open the app after midnight, the driver had no rows for the day.
- **`DeliveryPlanningService.generateTodayForDeliveryBoy(boyId)`** (shared):
  creates the boy's missing rows for today from his own customers
  (`FirestoreService.getCustomersForDeliveryBoy`), their subscriptions and
  requests (`getExceptions`, a server read, not a possibly-stale listener) and
  prices. Existing rows are never touched (a row under another boy counts as
  existing, via permission-denied). The row-planning code is shared with
  `generateDeliveries` (`_plannedRows`, `_createAll`). 3 new tests
  (`delivery_boy_generation_test.dart`): own active customers only, approved
  skip → skipped 0 L row, a marked row is never overwritten.
- **Delivery Boy App `DailyDeliveryListScreen`:** builds the day on open, on
  coming back to the front (if the date changed or the last build is over 15
  min old) and by a timer just after 12 AM, and then switches the list to the
  new date (before, a list left open overnight kept showing yesterday).
  Customers are now a live listener (`watchCustomersForDeliveryBoy`) joined to
  the live rows, instead of one `get()` per row on every change, so updates
  show at once without the loading spinner.
- **Skipped / not delivered:** no buttons. Skipped: gold border and tint, "no
  milk" in place of the litres, and a note "No milk today. Do not deliver.".
  Not delivered: red note with the reason. Delivered: green chip only (the
  old "Change to Delivered" button is gone). The header shows "N skipped, no
  milk". (Superseded the same day: see "Driver can change or undo a mark"
  below.)
- **Firestore rules — deployed to `ssd-farm` on 15 Dec 2026 with the
  user's OK:** delivery boys may read `subscriptions` and
  `deliveryExceptions` (any customer's: accepted, low-stakes — milk type,
  quantity, dates); may `get` a delivery row that doesn't exist yet; may list
  customers filtered on their own `assignedDeliveryBoyId`; and may **update**
  only rows already under their own id (before, any row), so building the day
  can't overwrite a co-worker's row. Old app versions keep working with these
  rules (the Play 1.0.0 (4) apps are unaffected).
- **Tested on the real phone against a separate local test database**
  (Firebase emulators, `firebase/emulator/` — the live data was never
  touched): a separate "SSD Delivery TEST" app logged in as a test driver
  with no rows for the day; the app built today's list itself (A 2 L, B
  skipped with the gold note, C 1.5 L; inactive and other-driver customers
  hidden; rows priced 60/70). Tapping Delivered worked; a Not delivered mark
  and a new customer written from outside appeared live within seconds. The
  10 rule checks in `seed_and_check.py` pass (own customers only, no overwrite
  of another driver's row, …). Not device-tested: the switch at 12 AM itself
  (code path = the same build, then a new date). Fixed during the test: the
  skipped card's see-through tint looked grey; now a solid light gold.
- **Test tooling added:** `useEmulatorIfRequested()` in all three apps
  (only with `--dart-define=SSD_EMULATOR_HOST=…`; release builds unchanged);
  debug-only cleartext in each app's `src/debug` manifest; Delivery Boy App
  `ssdTest` gradle flag → separate `com.ssdfarm.delivery.test` app ("SSD
  Delivery TEST") with a debug-only `google-services.json` entry for it;
  emulator ports in `firebase.json`.
- **Call customer button** on each delivery card (next to Navigate): opens
  the dialer with the number filled in (`tel:`, no call permission needed);
  with an alternate number, a sheet asks which one; with none, a message says
  so. `DIAL tel:` added to the manifest `<queries>`. **Tested on the phone**
  (test app + local test database): one number → dialer opened with it
  prefilled; two numbers → picker, the alternate reached the dialer; none →
  the message. Nothing was actually called. The phone has two dialer apps, so
  Android asks which one (phone setting, not the app).
- **Delivery list scrolls as one list** (header, search and slot filters
  scroll away with the cards): in landscape the pinned header left almost no
  room for the cards. The number picker also scrolls now (it overflowed in
  landscape).
- **Left open:** if the phone is off/closed all night, the list is built the
  moment the driver opens the app (a closed app can't run at 12 AM without a
  server). A customer's *pending* (not yet approved) skip request does not
  show to the driver — milk still goes until Admin approves (Requirements
  §5.5). Ships with the next Play update (1.0.0 (5)); 1.0.0 (4) is in review.

## What's DONE — every customer defaults to the one delivery boy; lists built on Admin start (11 Dec 2026)

Branch `fix/default-delivery-boy` (cut from `fix/all-filter-reset`).

- **Problem:** the Delivery Boy App showed nothing for today, and nothing on
  some past days in its 7-day summary. The user wants every delivery to go to
  their one driver until they change it.
- **Causes (from the code; there's no data access from the dev machine):**
  - Rows are made only for customers with an `assignedDeliveryBoyId`. The
    Add/Edit customer field was "(optional)" and started as Unassigned, so
    those customers never got rows. A customer still pointing at a
    deactivated or deleted (recreated) delivery boy had rows under that old
    id, which the current driver can't see.
  - Rows were made only when Admin opened Delivery tracking, and only for the
    date shown. A day Admin didn't open it has no rows at all.
- **Fix:**
  - **Default delivery boy** (`FirestoreService.defaultDeliveryBoyId`): the only
    active delivery boy, when there is exactly one. With none or several,
    nothing is automatic and Admin picks per customer as before.
  - `DeliveryPlanningService.assignDefaultDeliveryBoy` runs at the start of
    `generateDeliveries` and `refreshCustomer`. A customer with no delivery
    boy, or one who is not an active delivery boy, is given the default one,
    **saved on the customer** (so it stays until Admin changes it, and the
    Firestore rules let the driver open that customer). Their unmarked rows
    since the subscription start follow (`refreshCustomer`), and the last 7
    days are filled in. Delivered / not-delivered rows keep their old boy.
  - **The Admin app builds the last 7 days' lists (today included) as soon as
    Admin logs in or the app opens with a saved session**
    (`generateRecentDeliveries`, in the background). Opening Delivery tracking
    is no longer needed for today's list, and a missed day is filled in.
    For all customers it now reads the existing rows in one date-range query
    instead of one read per row.
  - Add customer preselects the default boy; the field is no longer labelled
    optional. While there's one active boy, choosing Unassigned is overridden
    on save.
- Tests: `shared/ssd_shared/test/default_delivery_boy_test.dart` (5). 127
  shared and 16 Admin tests pass; all packages analyze clean.
- **Still true:** the Admin app has to be opened at least once on a day (or in
  the following week) for that day's rows to exist; there's no server job on
  Spark. Days more than 7 back are filled only by opening that date on
  Delivery tracking or saving the customer with a past start date. Backfilled
  past days are **pending**, and bills count only delivered rows (the open
  "mark past days in bulk" decision from Phase 6 follow-ups still applies).
- ✅ **Checked on the Redmi by Claude Code over adb (11 Dec 2026)**, release
  Admin APK installed over the existing app: one active delivery boy (Mohan
  Chaudhary). After the Admin app opened, the Delivery Boy App showed
  "0 of 37 delivered" for today, matching Admin tracking (37 entries,
  66.5 L). Admin tracking for 9 Dec, which had been empty, now has 37
  pending entries. Add customer preselects Mohan Chaudhary (not saved).
  The helper text was shortened afterwards because it was cut off; that
  wording is in the code but not in the installed APK.
- **Noticed, not changed:** the Delivery Boy App's 7-day summary counts only
  Completed / Missed / Skipped, so backfilled (pending) past days show 0
  there. The delivery boy can't mark past days; Admin marks them.

## What's DONE — Admin edits anything on any day, with notifications (3 Dec 2026)

- **Request:** Admin must be able to change any day's milk, delivery and
  quantity, and each change must notify the customer with what was changed.
- **Already there:** the day editor (`customer_day_screen.dart`) for status,
  quantity and skip on any day.
- **Added to the day editor:**
  - **Change milk to Cow/Buffalo…** on any day. On a past day or today, a new
    entry is made at the new milk's rate and the old one is flagged
    `removed`. On an upcoming day, a single-day skip exception is added for
    the old line and an Admin entry for the new milk.
  - **Add a delivery for this day:** pick milk, slot and quantity. Past days
    are saved as delivered; today and later as pending.
  - **Remove this entry:** flags it `removed`; nothing is deleted.
  - **Undo change for this day** on upcoming days, for single-day changes
    only. A customer's "onward" requests are not touched.
  - Upcoming days list Admin-added lines under the planned ones.
- **Notifications:** every change sends an in-app notification (type
  `deliveryChanged`) to the customer. The delivery boy gets one too when the
  day is today or later.
  - Quick Mark delivered / not delivered in Delivery tracking also notifies
    the customer.
  - These are bell notifications only, not phone push: the Spark plan has no
    FCM sender.
- Bills refresh after each change (`refreshBills`).
- Admin-made rows are `adminEdited`, so the sync never overwrites them.
- Open: on-device confirmation from the user.

## What's DONE — a day's value is the same everywhere, bills included (2 Dec 2026)

The user asked that a quantity change "reflect in all places including
billing", that Admin can change **any single day** (past, today, tomorrow;
not "apply to all days"), that the same value shows everywhere, and that
this stays Admin-only.

- Already the case: Admin's day editor (Delivery tracking → row → "Edit this
  day", or the customer calendar) changes one day's row (quantity, delivered,
  not delivered, skip, pending). That row feeds the delivery list, tracking,
  history and reports live. Customer-wide edits (Edit customer) still change
  only today's and future unmarked rows.
- New: `PricingService.refreshBills(customerId, day)` re-generates the
  existing bill whose period contains that day, plus every later bill (the
  `previousDue` chain). It never creates a bill and never erases a payment.
  Called after every Admin day change (day editor, and the Delivery tracking
  quick marks).
- New: the customer's bill screen computes **Net payable** from the live
  deliveries (like "This month's amount"), so the two lines can't disagree.
- New: the Customer home "Today / Tomorrow" card shows that day's **actual
  delivery row** (quantity or skip) when one exists, instead of only the
  subscription plan. Before, an Admin correction showed in the bill but
  not there.
- Checked on the Redmi with "Vishnu Test": marked 2 Dec morning delivered →
  December bill ₹85 → changed that day to 1.5 L → tracking 64.5 L planned /
  1.5 L delivered, customer Today 1.5 L (tomorrow still 1.0 L), outstanding
  ₹127.50. Then reverted (1.0 L, pending). A December bill document now
  exists for the test customer from this test (₹0), along with a "bill
  ready" notification.
- `shared/ssd_shared/test/bill_refresh_test.dart` (4). All suites pass.

## Device validation, 2 Dec 2026 (merged `main`, release APKs on the Redmi)

- Firestore rules deployed (customer can't change `shift`; `shiftRequests`).
- Why the user saw no banners: every ad request returned AdMob error 3 (no
  fill). The 3 AdMob apps are "Requires review / limited ad serving – add store
  to lift limit", and AdMob serves no or few real ads to apps not yet on a
  store. Not a code bug. Real ads should start once the Play listings are live
  and linked in AdMob (App settings → Add store).
- So the banner can be checked meanwhile, the owner's phone is an AdMob
  **test device** (`AdsBootstrap.ownTestDeviceIds`, hashed id from logcat).
  It now gets Google's "Test Ad" banners even in release builds, and taps on
  it never count as invalid clicks. Add staff phones there too.
- Checked on the phone by Claude Code over adb, with screenshots:
  - The banner shows on every screen visited and covers nothing: Admin home,
    Customers, Add customer, Approval queue, Delivery tracking; Customer home
    and Profile; Delivery list. FABs, buttons and snackbars stay above it.
    It hides while the keyboard is open.
  - The customer list shows "Morning shift" for existing customers, and the
    Morning/Evening filter chips are there.
  - Add customer: the shift selector works. Ticking Morning cow and then
    choosing Evening moved the line ("Moved 1 milk line to Evening"). Not
    saved.
  - Full shift-request round trip with the test customer "Vishnu Test"
    (9999999999, buffalo in both slots, so no lines move): request Evening →
    pending, shift unchanged → Admin approves → profile shows Evening; request
    Morning → Admin rejects with a note → shift unchanged, note shown;
    request Morning → approve → back to Morning (restored).
  - Delivery app: today's list, slot filter and per-row slot all fine.
- Pushed to GitHub (2 Dec 2026): `main`, `develop` and all post-launch
  branches. Note for next time: this PC has two `gh` logins. Pushes need
  **vishnusainidv27-hue** to be the active one (`gh auth switch`, then
  `gh auth setup-git`), because Destroyervishnu27 is read-only on the repo.

## DONE (merged to `main` 2 Dec 2026): customer delivery shift (Morning / Evening)

Branch `feature/customer-shift` (on top of `fix/delivery-list-sync`). The user
asked (2 Dec 2026) for a Morning/Evening shift on every customer, set on Add
customer, editable, used across the app, with existing customers defaulting to
Morning. The user chose the meaning: **shift = the customer's default slot**
(per-milk-line slots, Requirements §4.2, stay possible for split customers).

- `CustomerModel.shift` (`DeliverySlot`, stored as `shift`). A missing field
  reads as Morning, so **no data migration**: existing customers are Morning,
  which already was everyone's default slot.
- Add/Edit customer (Admin mobile + web): a Morning/Evening `SegmentedButton`
  ("Delivery shift") at the top of Milk subscription. Switching moves every
  subscribed line from the other slot into the new shift, keeping quantity,
  grade and start date. A milk already in both slots is left alone, and a
  snackbar says what moved. The shift's slot section is listed first and the
  other slot is labelled "(optional)". (Replaced the same day at the user's
  request: the two Morning/Evening milk sections duplicated the new tabs, so
  the screen now shows only the shift's milk list, plus an "Also delivered in
  the …" block only for an existing customer who already has milk in the
  other slot.) On save, the existing
  `refreshCustomer` moves today's and later planned rows: the old-slot row is
  flagged `removed`, and the new-slot row is created. History never changes.
- Customer list: "· Morning shift / Evening shift" on each row, plus
  Morning / Evening filter chips (`filterCustomers(shift:)`).
- Customer App: the home header subtitle shows "<Shift> delivery shift", and
  the profile has a read-only "Delivery shift" tile.
- Delivery App: unchanged. It already shows and filters each row's slot.
- Security: `updateOwnProfile` no longer writes `shift`. The rules check
  `request.resource.data.get('shift','morning') == resource.data.get('shift','morning')`
  for a customer's own update. **Edited in `firebase/firestore.rules` but not
  deployed yet** (needs the user's OK). Nothing breaks before the deploy.
- **Customer shift requests (added the same day at the user's request: "user
  also can change shift as per need, but it needs admin approval")**: new
  `shiftRequests` collection (`ShiftRequestModel`: customerId, fromShift,
  toShift, pending/approved/rejected, decidedBy, note). Deliberately **not**
  in `deliveryExceptions`: those are date-based and read by the planner,
  and an unknown type there parses as a *skip*.
  - Customer App, Profile → "Delivery shift" card: a "Request Evening /
    Morning shift" button and a confirm dialog saying the shift stays until
    approved. A pending request shows "waiting for SSD Farm to approve", and
    a rejected one shows Admin's note. One pending request at a time
    (`submitShiftRequest` returns false otherwise). The card watches the
    customer live (`watchCustomer`), so an approval shows straight away.
  - Admin Approval Queue: shift requests are listed first ("Shift change:
    Morning → Evening"), with Approve and Reject (+ optional note).
    `respondToShiftRequest` applies the same move rule as Edit customer in
    one batch (sets `shift`, moves other-slot lines to the new slot's ids,
    leaves a milk already in both slots alone), updates the request and
    notifies the customer. Then `refreshCustomer` moves today's and later
    rows. Rejecting changes nothing on the customer.
  - Rules: `shiftRequests` can be read by its own customer or Admin; a
    customer may create only their own, `pending`, with toShift
    morning|evening; only Admin can update or delete. Not deployed yet.
- Tests: `shared/ssd_shared/test/customer_shift_test.dart` (12: legacy reads
  Morning, round trip, copyWith, own-profile edit can't change or add shift,
  a morning→evening switch moves today's row, request pending/no change,
  duplicate refused, same-shift refused, approve moves line + keeps
  qty/grade + notifies, reject changes nothing + notifies + can re-ask, no
  merging of a milk in both slots) and 3 Admin filter tests. All tests pass
  (114 shared, 6 Customer, 9 Delivery, 13 Admin, 1 Web); analyze is clean
  in all 6 packages.

## What's DONE — post-launch: delivery list stays in sync with customer changes

Branch `fix/delivery-list-sync` (on top of `feature/admob-banners`). Written
by the user in a separate editor session; Claude Code reviewed it, ran analyze
and tests and committed it on 2 Dec 2026, at the user's request ("it's mine,
finish & include it").

- Problem: a delivery row made earlier in the day kept its old quantity,
  milk, grade or delivery boy after Admin edited the customer, and a
  deactivated customer stayed on the delivery boy's list until Admin next
  opened Delivery tracking.
- `DeliveryPlanningService.syncDeliveries(from, to, customer?)` brings
  existing rows from today onward in line with the current plan. It only
  touches rows that still follow the plan: pending or skipped, never marked
  (`markedAt` empty) and not `adminEdited`. Delivered, not-delivered and past
  rows are history and never change. `generateDeliveries` runs it first.
- Nothing is deleted. A row that no longer belongs (customer deleted,
  deactivated or without a delivery boy, or the milk line is gone) gets
  `removed: true`, status skipped, quantity 0 and a remark. It comes back if
  the customer is set up again. `FirestoreService._visibleDeliveries` hides
  removed rows from every read (delivery list, tracking, history, reports).
- `refreshCustomer(id)` = sync from today for a year, plus create today's
  missing rows. Called after add/edit customer, approving a request, and
  deactivate/reactivate.
- `saveDelivery` (Admin's manual correction) stamps `adminEdited: true`, so
  the sync never overwrites it.
- Delivery tracking: the row sheet now offers "Edit this day" (opens
  `CustomerDayScreen`) for any date; marking stays today and earlier.
  `CustomerDayScreen` applies a day's skip or quantity change through the sync.
- Tests: `shared/ssd_shared/test/delivery_sync_test.dart` (7 tests). All 102
  shared tests and 10 Admin tests pass; analyze is clean in all 5 packages.
  No Firestore rule change is needed (Admin can write any delivery field).
- Left open: a row Admin corrected by hand (`adminEdited`) no longer follows
  later planned changes for that same day. This is intentional (Admin's
  correction wins), but worth knowing.

## IN PROGRESS: post-launch, AdMob banner ads (all 3 Android apps)

Branch `feature/admob-banners` (cut from `feature/play-store-release`). The
user asked (1 Dec 2026) for an AdMob banner on every screen of all three apps
"without affecting current functionality or any button". Decisions the user
made, after being told the trade-offs:
- **All three apps**, including Admin and Delivery, even though only the owner
  and staff use those (AdMob invalid-click risk explained; accepted).
- **Worldwide** distribution, with Google's **UMP consent** form for EEA/UK users.
- AdMob setup was then done by Claude Code in the user's existing AdMob account
  (user's instruction: "use my account ... u have all the permission"):
  3 Android apps, one "Bottom banner" unit each, and a published EU consent
  message for the 3 apps. IDs are in RELEASE_GUIDE.md step 3b and in the code.
  Release builds use the real IDs; debug builds always use Google's test IDs.

What was built:
- New package `shared/ssd_ads` (`google_mobile_ads` ^9.2.0), kept separate
  from `ssd_shared` so Admin Web (which imports Admin Mobile's screens) never
  imports it. `AdsBootstrap.start()` (UMP consent, then `MobileAds.initialize`,
  never blocks start-up and never throws), `BannerAdHost` (the strip; see
  DESIGN_SYSTEM.md "Ad banner strip"), and `AdUnitIds` (debug builds always
  use test IDs; release IDs are TODOs).
- Each app's `main.dart`: `unawaited(AdsBootstrap.start())` after `runApp`, and
  `MaterialApp.builder` wraps everything in `BannerAdHost`. No screen changed.
- Android: `com.google.android.gms.ads.APPLICATION_ID` meta-data in each
  manifest, fed from `val admobAppId` in `android/app/build.gradle.kts`
  (each app's real AdMob App ID). iOS: `GADApplicationIdentifier` (test ID)
  in each Info.plist, so a future iOS build doesn't crash at launch.
- Privacy policy (`firebase/hosting/privacy.html`) now discloses AdMob (advertising
  ID, IP-based approximate location, ad interactions, EU consent). **Edited
  locally only; not yet redeployed.**
- `LISTINGS.md` Play answers changed: Ads = Yes, Advertising ID = Yes, and
  Data safety gains the AdMob data types (collected *and shared*).

Left open:
- AdMob payments: nothing to do. The account already has a working AdSense
  (India) payments profile (last payout Jan 2024), and it covers all apps.
  ~~AdMob "Add store" for each app~~: done for all 3 (31 Dec 2026).
- ~~EU "Privacy options" entry~~: done. `AdPrivacyOptionsButton` (shared/ssd_ads)
  sits before logout in each home app bar (Customer home, Delivery list,
  Admin home; none of these are imported by Admin Web). It renders only where
  UMP says privacy options are required (EEA/UK), so nothing changes in India.
- ~~Redeploy the privacy page~~: done, live on ssd-farm.web.app (1 Dec 2026).
- ~~Play Console Ads/Ad ID/Data safety for ads~~: done for all 3 apps.
- Device test by the user. Release APKs are built
  (`build/app/outputs/flutter-apk/app-release.apk`), but `adb install` was
  refused by MIUI (`INSTALL_FAILED_USER_RESTRICTED`): the user must approve
  the on-phone prompt or turn on Developer options → "Install via USB".

## Play Console progress (1 Dec 2026, developer account "Crackers & Gamer")

The user chose to publish under their existing personal developer account
"Crackers & Gamer" (ID 5116615049814325545; that name shows as the publisher).
Created: **SSD Farm** (`com.ssdfarm.customer`, app 4974095928015842109),
**SSD Farm Delivery** (`com.ssdfarm.delivery`, 4975019001179702722),
**SSD Farm Admin** (`com.ssdfarm.admin`, 4973108299384327167). All Free, App,
en-US. Done for **all three apps** (as in LISTINGS.md, ads included):
privacy policy URL, Ads = Yes, Advertising ID = Yes (Advertising + Analytics),
Government = No, Financial = none, Health = none, Content rating (applied:
Everyone / PEGI 3 / USK 0), Data safety (complete but saved as **draft**: it
can't be submitted until Target audience is done, and that's locked until Sign
in details has the reviewer test login), default store listing (name, short +
full description with a "shows a banner ad" line, icon, feature graphic; saved
as draft, **no phone screenshots yet**), store settings (category: SSD Farm
Food & Drink, others Business; contact email dairyfarmshreeshyam@gmail.com;
website ssd-farm.web.app), trader status (the developer account is already a
trader; each app confirms "trader status applies"; no ToS URL).
Closed testing - Alpha, all three apps: release `1.0.0 (1) - first closed test`
saved as a **draft** with the current signed `.aab` (uploaded by splitting it
into 9 MB chunks, rebuilt in the page and SHA-256-checked against the local
file before handing it to Play's input), plus release notes. Tester email
list "SSD Farm testers" (developer + dairy farm Gmail, 2 people) is created
(account-wide) and ticked on all three tracks.
Still needed before "Send for review":
- **Reviewer test logins** (Sign in details): the user creates the three test
  accounts in the Admin app, choosing the passwords, and types them into App
  access themselves, since Claude Code doesn't set or enter passwords. That
  unlocks Target audience (18+, not appealing to children) and the Data
  safety submit.
- **Phone screenshots** (2 to 8 per app): captured over adb once the new APKs
  are installed and the user is logged in to the test accounts.
- **Countries**: the Alpha tracks are "synced with production", and
  Production has 0 countries. The Production → Countries / regions table
  didn't respond to automation (select-all checkbox, then disabled Edit);
  the user picks the countries there, or unsyncs the track.
- **More testers**: personal accounts need 12+ opted-in testers for 14 days
  before Production access; only 2 are on the list.
Admin's short description in LISTINGS.md was 81 characters (Play's limit is 80);
it's now "…customers, deliveries, prices, billing."

## What's PENDING

**All 8 phases of the original Development Plan are done.** What's left falls
into two buckets: the release-readiness checklist immediately below (all
user-only actions — nothing further to code), and optional Future
Enhancements (Requirements §12) that were never scoped as phases and would
need the user to pick one before any work starts on it — see the end of this
section.

- **Release-readiness checklist (Android / Play Store)**: all code-side prep
  is done (see "post-launch: Play Store release prep" above). What's left is
  user-only, in order, step by step in `docs/play-store/RELEASE_GUIDE.md`:
  1. Create the Play developer account (personal accounts need a 12-tester,
     14-day closed test before Production).
  2. ~~Deploy privacy/deletion pages~~: done, live on ssd-farm.web.app.
  3. ~~Upload keystore~~: done (1 Dec 2026). Created by Claude Code on the
     user's explicit instruction ("you have all permission"), overriding the
     earlier "user creates it" rule. File: `%USERPROFILE%\ssd-farm-upload.jks`
     (alias `upload`, PKCS12, RSA 2048, 10000 days); the password is in
     `%USERPROFILE%\ssd-farm-upload-KEYSTORE-PASSWORD.txt`, and **the user
     must back up both files off this PC**. All three
     `android/key.properties` (gitignored) point at it. Upload cert SHA-256
     `5C:EE:00:D0:33:B7:9C:62:29:13:05:83:1A:F4:13:37:6A:92:D9:3F:8B:8E:A8:78:6C:93:E1:EE:1B:70:EC:E7`.
  4. Build the three `.aab`s, create the three apps in Play Console, fill in
     the forms from `docs/play-store/LISTINGS.md`, take screenshots, create
     reviewer test logins, upload to a testing track.
  5. If the Admin map is blank in the Play build: add `com.ssdfarm.admin` +
     the Play app-signing SHA-1 to the Maps API key's restrictions.
  3. **iOS build**: still needs a Mac (or a cloud Mac service — see
     PROJECT_STATUS.md's original recommendation), for `flutter build ios`,
     Xcode signing, and App Store Connect's own listing steps. Fully deferred
     until one is available; nothing here changes that.
  4. **A staged rollout decision**: whether to launch Android-only first (the
     Mac/iOS gap allows this) or hold for both platforms together — a
     business call, not a technical one.
- iOS has only been REGISTERED in Firebase, never actually built or run —
  needs a Mac, deferred until one is available.
- Storage / photo-upload features are on hold pending a Blaze-plan decision.
- **Optional Future Enhancements** (Requirements §12 — none of these are
  scoped or started; each would become its own `feature/phase-9-...`-style
  branch only once the user picks one): online payment gateway with
  auto-reconciliation, delivery-boy route optimization, multiple admin/staff
  roles with granular permissions, a customer referral/loyalty program, an
  inventory/procurement-planning module, WhatsApp-based notifications, and a
  delivery-quality rating/feedback flow from customers.

---

## How to keep working entirely in Claude Code from here

At the start of any new session, tell Claude Code:

> "Read docs/PROJECT_STATUS.md, then continue development from where it says
> we left off."

At the end of each phase, tell Claude Code:

> "Update docs/PROJECT_STATUS.md — move [phase] from Pending to Done with a
> summary of what was built, and note anything still open."

This keeps the file (and thus any future Claude Code session) accurate without
needing to come back to any other conversation.
