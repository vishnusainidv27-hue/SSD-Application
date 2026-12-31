**SSD FARM**

**Milk Delivery Management Platform**

*Business & Software Requirements Specification (SRS)*

Customer App | Delivery Boy App | Admin App

Platforms: Android & iOS | Backend: Firebase

Version 1.0 | Prepared: September 2026

# Document Control

| **Field**            | **Details**                                                                                                                      |
|----------------------|----------------------------------------------------------------------------------------------------------------------------------|
| Document Title       | SSD Farm – Milk Delivery Application Requirements Specification                                                                  |
| Version              | 1.0 (Draft for Review)                                                                                                           |
| Prepared For         | SSD Farm                                                                                                                         |
| Applications Covered | 1. Customer App 2. Delivery Boy App 3. Admin App/Panel                                                                           |
| Target Platforms     | Android (phone), iOS (iPhone) – single codebase for all three apps                                                               |
| Backend              | Firebase Spark (free) plan: Authentication, Firestore, Hosting (optional web panel). See § 2.4 for the current backend decision. |
| Status               | Awaiting client sign-off before development start                                                                                |

# 1. Introduction & Project Overview

SSD Farm is a milk subscription and delivery management platform that digitizes the day-to-day operations of a home milk delivery business. The platform replaces manual registers and phone-call based order changes with three connected mobile applications and a shared real-time backend.

The platform manages recurring daily milk subscriptions (cow milk, buffalo milk, or both) in configurable quantities (e.g. 500 ml, 1 litre, 1.5 litre, 2 litre), tracks day-wise deliveries, supports date-wise changes and holidays, applies date-effective pricing, and generates accurate bills even when the price of milk changes mid-cycle.

## 1.1 Applications in Scope

| **#** | **App**               | **Primary User**               | **Purpose**                                                            |
|--------|-----------------------|--------------------------------|------------------------------------------------------------------------|
| 1      | Admin App / Web Panel | Business owner / office staff  | Master data, pricing, user & delivery-boy management, reports, billing |
| 2      | Customer App          | End customer (milk subscriber) | View deliveries & bills, request quantity change / skip a day          |
| 3      | Delivery Boy App      | Delivery staff                 | Daily delivery route, mark delivered/not-delivered, remarks            |

## 1.2 Goals

- Give the admin full, real-time visibility and control over customers, pricing, and deliveries.

- Let customers self-serve for quantity changes and leave/skip requests, with admin approval where required.

- Give delivery staff a simple, low-friction daily worklist that works even with patchy network.

- Ensure billing is always accurate, even when the milk price changes in the middle of a billing period.

- One shared codebase (recommended: Flutter) and one shared Firebase backend so all three apps stay in sync instantly.

# 2. Recommended Technology Stack

This section reflects the requirement that all apps run on both Android and iPhone, and that Firebase is used for all database needs.

| **Layer**                 | **Recommendation**                                                                            | **Notes**                                                                                                                                                                                                                                                               |
|---------------------------|-----------------------------------------------------------------------------------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Mobile framework          | Flutter (Dart) – 3 separate apps built from a shared internal package                         | One codebase per app compiles to both Android (.apk/.aab) and iOS (.ipa). Avoids maintaining two native codebases. Everything in this document — all 3 apps, Admin logic, Firebase integration — is fully buildable in Flutter alone, so no second framework is needed. |
| Authentication            | Firebase Authentication (email/password sign-in, used internally)                             | User only ever sees “mobile number + password”; see the finalized approach just below this table.                                                                                                                                                                       |
| Database                  | Cloud Firestore                                                                               | Real-time NoSQL database; all master data, subscriptions, deliveries, billing records.                                                                                                                                                                                  |
| File storage              | Firebase Storage — deferred (not enabled on the Spark plan; see § 2.4)                        | Profile photos, delivery-proof photos (optional), signed documents. Planned functionality, on hold until a future Blaze-plan decision.                                                                                                                                  |
| Server logic              | Handled inside the Flutter apps (Admin app) instead of Cloud Functions — see § 2.4            | Price-effective billing calculation, quantity-change approval, and delivery-list generation run as in-app Dart logic reading/writing Firestore directly, so no paid Cloud Functions plan is required.                                                                   |
| Push notifications        | In-app notification centre via Firestore (real-time listener), FCM added later only if needed | Delivery updates, approval status, and price-change alerts appear instantly inside the app without needing a paid backend; true “phone lock-screen” push (FCM) can be switched on later once the project is ready to move to the Blaze plan (see § 2.4).                |
| Maps & location           | Google Maps SDK / Places API                                                                  | Address pin-drop, landmark selection, delivery-boy route view.                                                                                                                                                                                                          |
| Admin web access          | Firebase Hosting + a responsive web panel (optional, in addition to an Admin mobile app)      | Recommended so office staff can work from a desktop as well as a phone.                                                                                                                                                                                                 |
| Analytics/crash reporting | Firebase Analytics + Crashlytics                                                              | Usage and stability monitoring across all three apps.                                                                                                                                                                                                                   |

*Login decision (finalized): mobile number + Admin-set password, using Firebase Authentication directly — no Cloud Function needed. Firebase Authentication's email/password sign-in is used under the hood: each mobile number is mapped to a fixed-format internal address (e.g. 9999999999@ssdfarm.app) purely so Firebase Auth can store it, while every screen the user actually sees only ever asks for their mobile number and password. When Admin creates a customer or delivery boy, the Admin app creates that Firebase Auth account via a secondary, temporary Firebase app instance so the Admin's own logged-in session is never disturbed. This keeps “admin sets the password, user logs in with mobile number + password” exactly as requested, while staying fully client-side and free (Spark plan, no Blaze/Cloud Functions required).*

## 2.1 Development Approach — Claude-Managed Codebase

All three applications will be built and maintained as a single Flutter codebase (with role-based app targets/flavors for Admin, Customer, and Delivery Boy), written, tested, and version-controlled with Claude's help throughout — from initial project scaffolding through feature development, bug fixes, and ongoing enhancements.

- Claude Code (Anthropic's agentic coding tool) is used to write and edit the Flutter/Dart source, wire up Firebase, run the app, run automated tests, and manage Git commits directly on the development machine — either from the terminal or from inside VS Code.

- Source code is kept in a Git repository (e.g. GitHub) from day one, so every change is tracked, reviewable, and easy to hand off or roll back.

- The same codebase is reused across all three apps via shared packages (common UI theme, shared data models, shared Firebase service layer), with only role-specific screens differing — this keeps three apps consistent and easier for Claude to maintain together rather than as unrelated projects.

## 2.2 Development & Testing Machine — Windows-First

The project is set up so that day-to-day development, building, and testing can be done entirely on a Windows PC, with a Mac needed only for the final iOS-specific steps.

| **What**                                                | **On Windows?** | **Details**                                                                                                                                               |
|---------------------------------------------------------|-----------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------|
| Write/edit Flutter code                                 | Yes             | Full Flutter + Dart development works natively on Windows                                                                                                 |
| Run & test the Android app                              | Yes             | Run on an Android emulator (via Android Studio's emulator manager) or on any real Android phone connected by USB — no Mac needed at any point for Android |
| Quick UI preview/testing                                | Yes             | Flutter can also run the same code as a Windows desktop app or in Chrome for fast hot-reload UI checks while building screens                             |
| Build Android release file (.apk / .aab) for Play Store | Yes             | Fully buildable and signable on Windows                                                                                                                   |
| Run & preview the iOS app during development            | No (Mac only)   | Apple only allows iOS builds/emulation through Xcode, which runs on macOS — this is an Apple platform restriction, not a Flutter limitation               |
| Build iOS release file (.ipa) for the App Store         | No (Mac only)   | Requires Xcode for final compilation, code signing, and App Store submission                                                                              |

- Practical workflow: build and validate all app logic, screens, and Firebase integration on Windows against Android first (this covers roughly 95% of development, since the Flutter code is shared). Once a feature/app is stable, do a periodic iOS build-and-check pass on a Mac.

- If a physical Mac is not available for those periodic iOS passes, cloud Mac build services (e.g. Codemagic, GitHub Actions macOS runners, or a rented/virtual Mac) can run `flutter build ios` and produce a signed .ipa without owning a Mac full-time — useful as a fallback, though a MacBook remains the simplest option when one is available, as you noted.

- Recommendation: keep an Apple Developer account ready (needed for any iOS release regardless of which Mac/service is used) so the iOS pass isn't blocked later by account setup.

## 2.3 Language & IDE

- Language/Framework: Flutter (Dart) — confirmed as the best fit, since it compiles one codebase to both Android and iOS and works fully on Windows for the Android side.

- Primary IDE: Visual Studio Code (VS Code) — lightweight, free, has excellent official Flutter and Dart extensions, and integrates cleanly with Claude Code for AI-assisted development directly inside the editor or its terminal.

### IDE Comparison

| **IDE**               | **Best For**                       | **Notes**                                                                                                                                                                                                                                       |
|-----------------------|------------------------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| VS Code (Recommended) | Day-to-day coding with Claude Code | Fast, lightweight, official Flutter/Dart extensions, best fit for an AI-assisted, terminal-driven workflow                                                                                                                                      |
| Android Studio        | Android-specific tooling           | Heavier but has the most complete built-in Android emulator manager, layout inspector, and Firebase Assistant — worth installing alongside VS Code just for its emulator manager and Android SDK manager, even if VS Code stays the main editor |
| Xcode                 | iOS-only, on Mac                   | Not an alternative to VS Code — only used on the Mac at release time for iOS-specific build/signing/App Store steps; cannot run on Windows                                                                                                      |

*Suggested setup: VS Code as the main editor for all Claude-assisted coding, with the Android SDK and an emulator installed via Android Studio's SDK/AVD Manager (Android Studio itself can remain closed day-to-day — it's only used to manage the SDK/emulator). This gives the lightweight VS Code workflow without losing Android Studio's device/emulator tooling.*

**Finalized for this project: Flutter (Dart) as the language/framework and VS Code as the primary IDE.**

## 2.4 Firebase on the Free (Spark) Plan

As requested, the project is designed to run entirely on Firebase's free “Spark” plan — no credit card and no paid plan required to build, launch, and run SSD Farm at a normal small-business scale.

| **Firebase Service**  | **Free (Spark) Plan Limit**                                                                                                                                             | **Fits This Project?**                                                                                                                 |
|-----------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------|
| Authentication        | Unlimited email/password & custom-token sign-ins, free                                                                                                                  | Yes — used for all 3 apps' login                                                                                                       |
| Cloud Firestore       | 1 GiB stored data; ~50,000 reads, 20,000 writes, 20,000 deletes per day, free, every day                                                                                | Yes — comfortably covers hundreds of customers with daily deliveries; scales further by optimizing how often each screen re-reads data |
| Firebase Storage      | Not enabled — new Firebase projects need the Blaze plan for Cloud Storage                                                                                               | Deferred — profile photos and delivery-proof photos are on hold pending a future Blaze-plan decision (see § 4.8, § 6.3)                |
| Firebase Hosting      | 10 GB storage, 360 MB/day transfer, free                                                                                                                                | Yes — if/when an Admin web panel is added                                                                                              |
| Cloud Messaging (FCM) | Free, but sending messages requires a small server-side trigger                                                                                                         | Deferred — see note below                                                                                                              |
| Cloud Functions       | Not available on Spark; requires upgrading to the Blaze (pay-as-you-go) plan and linking a billing method, even though Blaze still includes the same free monthly quota | Not used in Phase 1 (see approach below), so the project never needs to add a billing card                                             |

**How the app stays on Spark without losing the features you asked for:**

- Cloud Functions are the only Firebase piece that Google requires a billing account for (Blaze plan) — even if actual usage never costs anything. To avoid needing a card at all, the logic that would normally sit in a Cloud Function (date-effective price calculation, bill generation, approving a quantity-change request) is instead written as Dart code inside the Admin app itself, which reads/writes Firestore directly. This keeps 100% of the features described in this document — it only changes where the calculation code physically runs.

- Firestore Security Rules (which are free on Spark) still enforce who can read/write what — e.g. only Admin can write the price list, a customer can only write their own change-requests, a delivery boy can only update deliveries assigned to them — so moving logic out of Cloud Functions does not weaken security.

- Real “phone lock-screen” push notifications (FCM) technically work on Spark, but reliably triggering them automatically (e.g. “notify customer the moment Admin approves”) normally uses a small server — usually a Cloud Function. Phase 1 instead shows all alerts as an in-app notification list/badge (built on a live Firestore listener), which needs no server and is still instant while the app is open. If true push-to-lock-screen alerts become a must-have later, the project can upgrade to Blaze at that point — the Blaze free quota is generous enough that a business of this size would still typically pay ₹0/month, the card is just kept on file as a safeguard.

- Net result: the app can be fully built, tested, and run in production on Windows using only the Firebase Spark plan, with a clear, optional upgrade path later if the business grows large enough to need it.

# 3. User Roles & Access Levels

| **Role**            | **Created By**                          | **Login Credentials**                         | **Key Capabilities**                                                 |
|---------------------|-----------------------------------------|-----------------------------------------------|----------------------------------------------------------------------|
| Super Admin / Admin | Pre-provisioned (business owner)        | Email/mobile + password                       | Full access: users, delivery boys, pricing, reports, approvals       |
| Delivery Boy        | Created by Admin                        | Mobile number + password (set by Admin)       | View assigned delivery list, mark delivered/undelivered, add remarks |
| Customer            | Created by Admin only (no self sign-up) | Mobile number + password (generated by Admin) | View deliveries & bills, request quantity change / skip day          |

*Self-registration is intentionally disabled for both customers and delivery boys — every account is created by the Admin, matching the stated requirement.*

# 4. Admin App – Detailed Requirements

## 4.1 Admin Login

- Admin logs in with email/mobile number and password.

- Optional: PIN or biometric (fingerprint/Face ID) quick-unlock after first login.

- Multiple admin/staff logins with role-based permission (optional future enhancement, see § 12).

## 4.2 Customer (User) Creation

Only the Admin can create a customer account. The Admin fills in a structured onboarding form:

### 4.2.1 Login Credentials

- Customer's mobile number (used as the login ID), exactly 10 digits — the same rule applies to every mobile number in the apps

- System-generated or Admin-typed password (shown to Admin to share with the customer). Passwords are set and changed only by Admin; customers have no in-app option to change their own password

- After the account is created, Admin is shown the mobile number and password with Copy and Share buttons and a pre-filled message (e.g. “Your SSD Farm app login — Mobile: …, Password: …. Download the app and sign in with these details.”), so the credentials can be sent to the customer immediately (WhatsApp/SMS/etc.) and Admin keeps a record of what was set. The same step is shown after an Admin password reset

### 4.2.2 Profile Details

- Customer full name

- Mobile number (primary) + optional alternate number

### 4.2.3 Structured Address (as requested: society → block → floor → flat)

- Society / Colony name

- Block name

- Floor number

- Flat / House number

- Landmark (free text)

- Auto-generated “Final Address” – the system concatenates the above fields into one readable address string, e.g. “Flat 402, Floor 4, Block C, Green Valley Society, Near City Hospital”, shown to Admin for confirmation and editable if needed.

- Map pin-drop: Admin (or customer) drags a pin on Google Maps to the exact building/landmark location; the resulting latitude/longitude is stored and used by the Delivery Boy app for navigation.

### 4.2.4 Milk Subscription Setup (at the time of registration)

- Milk type: Cow / Buffalo / Both (if “Both”, quantity is captured separately for each type)

- Quantity per type, chosen from configurable options: 500 ml, 1 Litre, 1.5 Litre, 2 Litre, or a custom value

- Delivery frequency: Daily / Alternate days / Custom weekly pattern (e.g. skip Sundays)

- Subscription start date — chosen by Admin on Add/Edit customer. Any date is allowed, including a past date up to 366 days back; a past start creates that customer's delivery entries from that date to today, each at the rate effective on its own day

- Advance date-wise exceptions: Admin can mark specific upcoming dates as “no delivery” or “different quantity” directly while creating or later editing the customer (a simple calendar picker with multi-select)

- Delivery slots: each milk line is delivered in the Morning (default) or the Evening, and the customer can take both milk types in the same slot or split them across the two. Each line has its own quantity. Shown to Customer, Delivery Boy and Admin

- Packing (added Dec 2026): every customer is a **Bottle** or **Bucket** customer, chosen by Admin on Add/Edit customer (Bottle by default; existing customers count as Bottle). A bottle customer's milk is packed in 1 L and 0.5 L bottles. A bucket customer's milk goes in **one bucket of exactly their quantity, per milk and per slot** (no fixed bucket sizes; e.g. 9 L buffalo in the morning = one 9 L bucket (B)), and is not counted in bottles. A bucket follows the day's quantity, so an approved quantity change changes that day's bucket. Prices and bills are unchanged (per litre). Admin's customer list tags bucket customers; the Delivery Boy App shows "in 1 bucket" on their delivery card; the Customer App shows it (read-only) on Profile. Only Admin changes it (enforced in the Firestore rules too)
- Delivery shift (added Dec 2026): every customer has a shift, Morning or Evening, chosen by Admin on Add customer and editable on Edit customer. It is the customer's default slot: new milk lines start in it, and changing it moves all of the customer's milk lines to the new shift (a milk already taken in both slots is left as is). On Add/Edit customer, Admin picks the shift with Morning/Evening tabs and ticks the milk for that shift only (one milk list; the old separate Morning and Evening sections were replaced by the tabs). A customer who already took milk in both slots before shifts existed keeps it: their other-slot milk is shown under "Also delivered in the …" so it is never hidden, and unticking it removes it. New split customers are not set up any more. Today's and later planned deliveries follow the change; delivered and past days never change. Existing customers count as Morning, which matches their previous default, so their data is unaffected. Admin's customer list shows each customer's shift and can filter by it; the Customer App shows it (read-only) on the home header and profile. Only Admin changes it directly (enforced in the Firestore rules too). A customer can ask for the other shift from the Customer App (Profile → Delivery shift → Request …); the request goes to Admin's Approval Queue, the shift stays as it was until Admin approves, approving applies the same "move all milk lines" rule and refreshes today's and later deliveries, rejecting changes nothing, and the customer is notified either way. One pending shift request per customer at a time

- Assign a default Delivery Boy / route to this customer

## 4.3 Customer Master List & Search

- Full list of all registered customers with photo/initials, name, society, mobile number, active/inactive status

- Search by name, mobile number, society name, block, or flat number

- Filter by society, delivery boy/route, milk type, active vs. paused subscription, and date of joining

- Edit / deactivate / reactivate / delete a customer. Delete removes the customer's login, profile and subscriptions, requires the customer's current password (Firebase Auth can't delete another user without it on the Spark plan), and keeps their delivery, bill and payment history. The same mobile number can then be used to create the customer again, which creates a new account with a new password

- Admin can view every login (customers, delivery boys, admins) in one list and delete any of them except their own account, using the same rule above. After deletion, the login can be recreated with the same mobile number through Create login (or Add customer)

- Bulk actions: e.g. reassign all customers of Society X to a different delivery boy

## 4.4 Delivery Tracking (Admin view)

- Admin can mark any delivery as delivered or not delivered (with a reason) on the delivery boy's behalf, for today or a past day. Future days can't be marked. A skipped entry can be changed back to delivered, not delivered or pending: its quantity from before the skip comes back by itself (else the subscription's quantity with any approved change for that day), and Admin is asked only if none is known, so nothing is marked delivered at 0 L. Bills count only delivered rows

- From a customer's delivery calendar, tapping a date shows that day's status for each slot and milk (delivered, not delivered, pending, skipped), with quantity and rate. Admin can correct a past or today entry (status, quantity, skip, or back to pending), and can skip or change the quantity of an upcoming day for one milk and slot

- On any day (past, today or upcoming) Admin can also change a line's milk type (Cow ↔ Buffalo) for that day only, add an extra delivery (milk, slot, quantity), remove an entry, and undo an upcoming day's change. Every Admin change sends an in-app notification to the customer ("SSD Farm updated your delivery for <date>: <what changed>"), and to their delivery boy when the day is today or later. Marking from Delivery tracking also notifies the customer

- Day-wise, society-wise, and delivery-boy-wise delivery status: Delivered / Not Delivered / Skipped-by-customer / Pending

- Filters: date range, society, delivery boy, milk type, delivery status, customer

- Drill-down into a single delivery to see quantity, price applied, remark (if any) left by the delivery boy, and timestamp

- Live/near-real-time dashboard showing today's total planned litres vs. delivered litres

## 4.5 Pricing Management — Date-Effective Pricing (core rule)

This is one of the most important business rules and is treated as a first-class feature:

1.  Admin maintains a Price List per milk type (Cow, Buffalo) with rate per litre (or per configured unit).

2.  Every price change is saved as a new price record with an “Effective From” date — the old price is never overwritten, only closed off with an “Effective To” date equal to the day before the new price starts.

3.  All historical deliveries keep the price that was valid on the delivery date. When Admin changes today's price, it never changes the amount owed for past deliveries.

4.  Bill generation always looks up, for each delivered date, “which price was effective on that date” and multiplies it by the delivered quantity for that date — so one bill can correctly contain several different rates if the price changed mid-month.

5.  Admin can view a full Price History log (rate, effective-from, effective-to, changed-by, changed-on) for audit purposes.

| **Milk Type** | **Rate / Litre** | **Effective From** | **Effective To** |
|---------------|------------------|--------------------|------------------|
| Cow Milk      | ₹62              | 01-Jul-2026        | 14-Aug-2026      |
| Cow Milk      | ₹65              | 15-Aug-2026        | Current          |
| Buffalo Milk  | ₹78              | 01-Jul-2026        | Current          |

*Example: a customer's September bill with a price change on 15-Aug does not affect September at all — within one bill period, each day is simply priced at whatever was effective that day, so a mid-month change automatically produces a mixed-rate bill for that month.*

### 4.5.1 Milk Grades — multiple independently-priced rates per milk type (Admin-only)

A milk type is not limited to a single rate. Admin can define any number of named
**grades** per milk type (e.g. Cow — "Standard" and Cow — "Premium"), each with its
own completely independent date-effective price history, using the same rules as
§4.5 above (append-only, closed the day before a new rate starts, never rewrites
history). Changing one grade's rate never touches another grade's — including
other grades of the *same* milk type.

- Grades are created from the Prices screen: Admin gives the new grade a name and
  its first rate/effective date. There is no separate "manage grades" screen —
  a grade exists exactly when it has at least one price record.
- When onboarding or editing a customer (§4.2.4), Admin assigns each subscribed
  milk type to one of its existing grades. If a milk type has only ever had one
  grade, the grade picker doesn't appear at all — this keeps the common case
  (one rate per milk type, the default "Standard" grade) exactly as simple as
  before grades existed.
- **This is strictly an Admin-side pricing concept.** The customer's own app,
  and every customer-facing screen anywhere in the system, only ever shows the
  milk type ("Cow"/"Buffalo") — never the grade. Grade only appears on
  Admin-only screens (Prices, Add/Edit Customer, price-change notifications
  when more than one grade is in play).
- A delivery is always priced using its own customer's own subscribed grade for
  that milk type, looked up on the delivery's date — the effective-dating rule
  in §4.5 point 3 applies per grade exactly as it does per milk type.

## 4.6 Billing & Invoicing

- Auto-generate a bill per customer for a selected period (typically monthly, but any custom date range supported)

- Bill shows a day-wise breakup: date, milk type, quantity delivered, rate applied that day, amount

- Bill totals: total litres, total amount, previous dues (if any), payments received, net payable

- Mark payments as received (Cash / UPI / Bank transfer) and record partial payments

- Share the bill with the customer as a PDF / in-app view, and it also appears automatically inside the Customer App

- Outstanding-dues report across all customers, with filters (overdue, society, amount range)

## 4.7 Quantity-Change / Skip Approval Queue

- Central inbox of all pending requests raised by customers from their app (change quantity or skip, each for one day / several days / until changed; start milk again after an open-ended skip)

- Admin can Approve or Reject each request, with an optional note

- Approved changes automatically update the delivery plan and the Delivery Boy's list for that date

- Full history of who requested what and when, and the Admin's decision: the **History** tab (added 31 Dec 2026 at the client's request) shows any one day, past or upcoming, by **Delivery day** (what applies to that day's milk) or **Asked / answered** (what was handled that day, shift changes included), filtered by All / Pending / Approved / Rejected

- Admin can modify an answered request from History: change its quantity, cancel an approval, or approve a rejected one. A modification applies **from today**: days gone by, and deliveries already marked, stay as they were. The customer is notified

## 4.8 Delivery Boy Management

- Create/edit/deactivate/delete delivery boy accounts (name, mobile, password, assigned societies/routes, and a profile photo — photo upload is deferred: it needs Cloud Storage, which is not enabled on the Spark plan; on hold pending a future Blaze-plan decision, see § 2.4)

- Admin's Delivery boys screen lists every delivery boy and lets Admin edit the name, reset the password, deactivate or reactivate the login, and delete the login (same rule as §4.3: the current password is required, and history is kept). The mobile number cannot be edited, because it is the login id; to change it, delete and recreate the login

- A customer created through Create login gets a customer profile with blank address and no milk type, so they appear in the Customers list and can be completed with Edit (address, map pin, milk type). Use Add customer to set these up in one go

- Delivery boy logins are created through the same screen/flow as customer logins, so the same copy/share credentials step described in § 4.2.1 applies: after creation Admin gets the mobile number and password with Copy and Share buttons and a pre-filled message to send to the delivery boy. As with customers, passwords are set and changed only by Admin

- Assign or reassign customers to a delivery boy
- While there is exactly one active delivery boy, every customer without one (or assigned to a deactivated or deleted delivery boy) is assigned to that delivery boy automatically and stays so until Admin changes it. With several active delivery boys, Admin assigns each customer
- The Admin app builds the delivery lists for the last 7 days, today included, whenever Admin logs in or opens the app, so the delivery boy's list exists without Admin opening Delivery tracking

- View each delivery boy's daily performance: assigned vs. completed deliveries, remarks raised, punctuality

## 4.9 Reports (Admin)

| **Report**                       | **Filters Available**                                                         |
|----------------------------------|-------------------------------------------------------------------------------|
| Delivery report                  | Date range, society, delivery boy, customer, milk type, status                |
| Collection / payment report      | Date range, society, payment mode, customer                                   |
| Outstanding dues report          | Society, amount range, overdue days                                           |
| Milk consumption / demand report | Date, society, milk type — used to plan procurement quantity for the next day |
| Customer activity report         | New joins, paused/cancelled subscriptions, pending change requests            |
| Delivery boy performance report  | Date range, delivery boy, completion percentage                               |
| Delivered with 0 L               | Customer/society search — entries billed as ₹0, opened one by one to correct  |

- Every report is exportable (CSV/PDF/Excel) and has a global search box in addition to filters, as requested.

## 4.10 Notifications from Admin

- In-app notification (via the notification centre described in § 2.4 and § 7) to customers when price changes, when a bill is generated, or when their change request is approved/rejected

- In-app notification to delivery boys when their route/list is updated or reassigned

- Real lock-screen push and SMS alerts are a future upgrade path, available only if/when the project moves to the Blaze plan (see § 2.4)

# 5. Customer App – Detailed Requirements

## 5.1 Login

- Login using mobile number + password (as generated/shared by Admin)

- “Forgot password”: there is no self-service reset. No real email inbox exists behind the mobile-mapped login address, and SMS-based reset requires the Blaze plan (see § 2.4). A customer or delivery boy who forgets their password must contact Admin, who resets it from the Admin app using AuthService.changeUserPassword (implemented in Phase 1; it runs on a temporary secondary Firebase instance, so Admin's own session is not disturbed). Because passwords are set and changed only by Admin (there is no self-service password change anywhere in the apps), Admin always knows the user's current password, so this reset always works.

- Real self-service password reset or change (e.g. via SMS OTP) is a future upgrade path, available only if/when the project moves to the Blaze plan

## 5.2 Home / Dashboard

- Today's/tomorrow's scheduled delivery (milk type + quantity + Morning/Evening)

- Current outstanding amount and last payment date

- Quick actions: Change quantity, Skip a day, View bill

## 5.3 Delivery History

- Calendar/list view of every delivered date with milk type, quantity, rate applied, and amount for that day

- Status shown per day: Delivered / Not Delivered / Skipped by me / Upcoming

- Filters: date range, milk type, status — as requested, “all see all type of filter on report”

## 5.4 Billing View

- Month-wise bill with full day-wise breakup and applied rate per day (reflecting date-effective pricing)

- Running total of “how much money is due till now” shown prominently

- Payment history (what was paid, when, mode)

- Download/share bill as PDF

## 5.5 Change Quantity / Skip Delivery (Upcoming Dates Only)

Any change asks how long it applies, and always requires Admin approval before taking effect. (Extended 31 Dec 2026 at the client's request: every option for both kinds of request, and today allowed.)

1.  Customer chooses “Skip” (no milk) or “Change quantity”, and the milk and slot (Morning, Evening or Both) it is for. A skip can be for one milk or all milk.

2.  The app asks “For how long”: **One day**, **Several days** (first and last day, up to 31 days) or **Until I change it**. All three work for both kinds.

3.  Customer picks the (first) day: Today, Tomorrow or another date. Today is refused if that milk is already marked delivered or not delivered.

4.  Customer enters/selects the new quantity (500 ml / 1 L / 1.5 L / 2 L / custom) and submits.

5.  Request status shows as “Pending Admin Approval”; the old/default quantity remains in effect until approved.

6.  Once Admin approves, the delivery plan updates automatically and the customer is notified; if rejected, the customer is notified with the Admin's note and the original plan continues.

7.  A several-day request is sent as one request (one record per day under a shared group id); Admin approves or rejects the whole range at once, with one notification. After the last day the usual quantity comes back by itself.

    - **Overlaps: the newest approved request wins** (user decision, 31 Dec 2026), e.g. “1 L until I change it” from the 8th replaces the rest of an older 5th–14th change. A skip is only undone on purpose: by a newer one-day/range quantity on that date, or, for an open-ended skip, by a newer “until I change it” quantity starting on or after its first day. An open-ended quantity change never cancels a booked one-day/range skip.
    - An approved open-ended skip shows **Start milk again**: the customer picks the first day, Admin approves, and the earlier quantity comes back. Admin can also remove it under Upcoming changes on the customer's calendar.

8.  While a request is still pending, the customer can **Edit** it (withdraw and send again) or **Cancel** it (it is removed; an unanswered request never affected a delivery). Once Admin has answered, it can no longer be edited or cancelled and stays in the history.

- Customer can view the status and history of all their past requests (Pending / Approved / Rejected).

## 5.6 Address & Profile

- View/request edit of saved address (society, block, floor, flat, landmark, map pin) — edits to core address may also route through Admin approval to prevent delivery errors

- Update alternate contact number. (Password changes are not available here — passwords are set and changed only by Admin.)

## 5.7 Notifications

- Delivery completed today, price change alert, bill generated, request approved/rejected, payment received acknowledgement — all shown in the in-app notification centre (see § 2.4 and § 7)

- Real lock-screen push and SMS delivery of these alerts is a future upgrade path, available only if/when the project moves to the Blaze plan

# 6. Delivery Boy App – Detailed Requirements

## 6.1 Login

- Login with mobile number + password set by Admin

## 6.2 Daily Delivery List

- List of all deliveries assigned for the day, grouped by Society → Block, so the route is easy to follow physically

- Each entry shows: customer name, flat/floor/block, milk type, quantity, and a map/navigate button using the saved landmark/pin location

- A Call button on each entry opens the phone's dialer with the customer's number (asks which one if an alternate number is saved; says so if none is saved)

- List automatically reflects Admin-approved skip/quantity changes for that date — the delivery boy always sees the final, correct quantity. The list is live: a change shows on the delivery boy's phone straight away, without reopening the app

- The day's list is ready from 12 AM: the Delivery Boy App builds it itself when it opens, when it comes back to the front, and at midnight while open, so it does not depend on Admin opening the Admin app (Spark has no scheduled jobs)

- A skipped day (by the customer's approved request or by Admin) and a row already marked Not delivered stay on the list, with a highlighted note (gold "No milk today. Do not deliver." / red "Not delivered today" with the reason) and no buttons; the header counts skipped rows separately
- A driver who marks a delivery by mistake taps **Change** on the card: switch Delivered ↔ Not delivered (with reason) or undo back to not marked yet (today's list only; Admin corrects past days)

- Search/filter the day's list by society or customer name

## 6.3 Mark Delivered / Not Delivered

- One-tap “Mark as Delivered” button per customer per day

- **“Delivered, different quantity”** (added Dec 2026): when the customer takes more or less at the door, the delivery boy enters the litres really given. It applies to that delivery only (that day, milk and slot), never to the subscription. The bill uses the litres given; Admin and the customer see “Quantity changed at delivery: 2 L → 1 L”. 0 L is refused (use Not Delivered). It can be corrected or undone with **Change**; undo and Not Delivered bring the planned quantity back

- “Not Delivered” option with a mandatory reason (e.g. customer not home, gate locked, customer refused)

- Optional remark/note field on every entry (delivered or not) — e.g. “left with neighbour,” “customer asked to increase quantity tomorrow”

- Optional photo-proof of delivery (configurable, off by default) — deferred: it needs Cloud Storage, which is not enabled on the Spark plan; on hold pending a future Blaze-plan decision (see § 2.4)

- All marks and remarks sync to the Admin app immediately (Firestore real-time listener), exactly as requested (“admin can see it immediately”)

## 6.4 Delivery Summary

- End-of-day summary: total deliveries completed, missed, and total litres delivered by milk type

- History of previous days' completed rounds

## 6.5 Offline Support

- Local caching so the delivery boy can mark deliveries even with a weak signal in a basement/society with poor network; entries auto-sync once connectivity returns

## 6.6 Bottle Packing (menu drawer)

- The app has a menu drawer: Today's deliveries, **Bottle packing**, Summary, Log out
- Bottle packing shows, for **Tomorrow** (default) or Today, from the final delivery list (rows already made, with Admin's changes, plus the plan with approved requests for customers without a row yet; skipped deliveries not counted):
  - litres per milk (C = Cow, B = Buffalo) for bottle customers, each bucket customer by name (e.g. "B (Sagar Patel) - 9"), and total milk
  - bottles per milk (bottle customers only): whole litres in 1 L bottles, the rest in 0.5 L bottles (rounded up)
  - buckets per milk (bucket customers only), grouped by size, e.g. "9 L Bucket (B) - 1"
  - total 1 L, 0.5 L and all bottles, and total buckets
  - there are no 6 L bottles any more (Dec 2026): the automatic "6 L or more → 6 L bottles" rule was replaced by bucket customers
- Slot-wise: **Morning** (default) or **Evening**; the two slots are never added together, since each is packed separately
- Refresh and the Today / Tomorrow switch reload the latest list
- "Copy as text" copies the sheet in the shop's WhatsApp format ("TOTAL FOR TOMORROW MORNING … TOTAL BUCKETS - 1")

# 7. Cross-Cutting / Common Features

- Firebase Authentication for all three apps, with role stored in each user's Firestore profile document to route them to the correct app experience/permissions

- In-app notification centre across all apps, built on a live Firestore listener (see § 2.4); FCM lock-screen push is deferred until the project moves to the Blaze plan, if ever needed

- Multi-language support ready (English + Hindi, extensible) — recommended given the target user base

- Dark/light theme (optional, low priority)

- Consistent date-effective pricing engine used by both the Admin billing screen and the Customer bill view, so numbers always match

- Centralized audit log for sensitive actions: price changes, approvals/rejections, account creation/deactivation

# 8. Proposed Firestore Data Model (High-Level)

Illustrative collection structure; final field-level schema to be confirmed during technical design.

| **Collection**     | **Key Fields**                                                                                                                           | **Notes**                                                        |
|--------------------|------------------------------------------------------------------------------------------------------------------------------------------|------------------------------------------------------------------|
| users              | uid, role (admin/customer/deliveryBoy), name, mobile, passwordHash/authRef, status                                                       | One collection for all roles, filtered by role                   |
| customers          | userRef, societyName, blockName, floor, flatNumber, landmark, finalAddress, geo(lat,lng), assignedDeliveryBoyRef, defaultSubscription    | Linked 1:1 with a users doc                                      |
| subscriptions      | customerRef, milkType, quantity, frequency, startDate, status                                                                            | One or two docs per customer if “Both” milk types                |
| deliveryExceptions | customerRef, date, type (skip/quantityChange), requestedQty, appliesFrom (single/onward), endDate (an onward change Admin stopped), status (pending/approved/rejected), approvedBy, createdAt, answeredAt | Drives both the approval queue and the delivery-boy's daily list |
| deliveries         | customerRef, date, milkType, quantity, rateApplied, status (delivered/notDelivered/skipped), remark, deliveryBoyRef, timestamp           | One doc per customer per day — the core transactional record     |
| priceList          | milkType, rate, effectiveFrom, effectiveTo, changedBy                                                                                    | Append-only; never edit a closed price record                    |
| bills              | customerRef, periodFrom, periodTo, lineItems[], totalAmount, previousDue, amountPaid, netPayable, status                                 | Generated from `deliveries` + `priceList`                        |
| payments           | customerRef, billRef, amount, mode, date, recordedBy                                                                                     |                                                                  |
| deliveryBoys       | userRef, assignedSocieties[], active                                                                                                     |                                                                  |
| notifications      | targetUserRef, type, message, read, createdAt                                                                                            |                                                                  |

# 9. Worked Example – Date-Effective Billing

To make the pricing rule concrete for development and testing:

| **Date**       | **Milk Type** | **Qty (L)**          | **Rate/L Applied** | **Amount**                     |
|----------------|---------------|----------------------|--------------------|--------------------------------|
| 01–14 Aug 2026 | Cow           | 1.0 / day (14 days)  | ₹62                | ₹868.00                        |
| 15–31 Aug 2026 | Cow           | 1.0 / day (16 days, 20 Aug excluded) | ₹65                | ₹1,040.00                      |
| 20 Aug 2026    | Cow           | 0 (customer skipped) | —                  | ₹0.00 (already excluded from the 16 days above) |

*August bill total for this customer = ₹868.00 + ₹1,040.00 = ₹1,908.00, correctly split across the old and new price even though it is a single monthly bill, and correctly excluding the one day the customer skipped.*

# 10. Non-Functional Requirements

| **Category**      | **Requirement**                                                                                                                                                                                                                                       |
|-------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Platform coverage | Every app (Admin, Customer, Delivery Boy) must run natively on Android and iOS from one shared codebase                                                                                                                                               |
| Performance       | Delivery list and dashboard should load within 2–3 seconds on a typical 4G connection                                                                                                                                                                 |
| Reliability       | Delivery Boy app must tolerate intermittent connectivity with local caching and auto-sync                                                                                                                                                             |
| Security          | Passwords stored using Firebase Auth's secure hashing; Firestore Security Rules enforce that a customer can only read/write their own data, a delivery boy can only see their assigned deliveries, and only Admin can write pricing/master data       |
| Scalability       | Firestore scales automatically; on the Spark plan the design targets hundreds of customers with daily deliveries within the free daily quotas (§ 2.4), with an upgrade path to the Blaze plan for growth toward tens of thousands of daily deliveries |
| Auditability      | All price changes, approvals, and account changes are logged with user and timestamp                                                                                                                                                                  |
| Backup            | Data export from the Admin app (CSV/PDF/Excel reports, § 4.9); automated scheduled Firestore backups would need the Blaze plan and are deferred (§ 2.4)                                                                                               |
| Localization      | UI text structured for easy translation (English/Hindi at minimum)                                                                                                                                                                                    |

# 11. Assumptions & Open Questions

- Billing cycle is assumed monthly (calendar month) unless the client specifies a different default cycle.

- Only Admin can create/deactivate customer and delivery-boy accounts; there is no public sign-up screen in this version.

- Payment collection itself (online payment gateway) is assumed to be recorded manually by Admin/delivery boy in v1; online payment (UPI/Razorpay/Stripe) can be added as a later phase if required — please confirm if needed for launch.

- One delivery boy can be assigned to multiple societies/blocks; one customer has exactly one assigned delivery boy at a time.

- “Date customer does not want milk” and “Admin blocking a date in advance” are treated as the same underlying delivery-exception mechanism, viewable/manageable from both the Admin and Customer apps as per each one's permissions.

- Exact list of quantity presets (500 ml, 1 L, 1.5 L, 2 L, etc.) will be confirmed and made configurable by Admin rather than hard-coded.

- Please confirm whether the Admin app should also have a desktop/web panel in addition to the mobile app — recommended given the volume of data entry and reporting an office typically does.

# 12. Future Enhancements (Not in Phase 1 unless prioritized)

- Online payment gateway integration (UPI/cards) with auto-reconciliation against bills

- Route optimization for delivery boys (auto-sequencing stops by distance)

- Multiple admin/staff roles with granular permissions (e.g. “billing-only” staff role)

- Customer referral / loyalty program

- Inventory & procurement planning module (how much raw milk to source based on next day's demand report)

- WhatsApp-based notifications in addition to push/SMS

- Rating/feedback from customer on delivery quality

# 13. Approval & Sign-Off

This document is intended to be reviewed and confirmed by the client before design and development begin. Please mark against each major section: Approved / Needs Change, and add notes for anything that should be adjusted.

| **Section**                     | **Approved (Y/N)** | **Comments** |
|---------------------------------|--------------------|--------------|
| 4. Admin App                    |                    |              |
| 5. Customer App                 |                    |              |
| 6. Delivery Boy App             |                    |              |
| 8. Data Model                   |                    |              |
| 10. Non-Functional Requirements |                    |              |
