# Play Store listing content: copy and paste into Play Console

Three separate apps in Play Console. Everything here is ready to paste. Graphics
are in `docs/play-store/graphics/`. Screenshots have to be taken by you on a real
phone (see RELEASE_GUIDE.md step 6).

Privacy policy URL (all three apps): `https://ssd-farm.web.app/privacy.html`
Account deletion URL (all three apps): `https://ssd-farm.web.app/delete-account.html`
(Both are live only after the hosting deploy in RELEASE_GUIDE.md step 2.)

---

## 1. SSD Farm (customer app): `com.ssdfarm.customer`

- **App name** (max 30): `SSD Farm`
- **Category**: Food & Drink · **Type**: App · **Free**
- **Contact email**: dairyfarmshreeshyam@gmail.com
- **Icon**: `graphics/icon_512.png` · **Feature graphic**: `graphics/feature_graphic_customer.png`

**Short description** (max 80):
```
Track your daily milk delivery, bills and payments from Shree Shyam Dairy Farm.
```

**Full description**:
```
SSD Farm is the official app for customers of Shree Shyam Dairy Farm.

See exactly what's coming to your door and what you owe, any time:

• Today & tomorrow: see which milk and how much will be delivered, morning or evening.
• Skip a day or change quantity: send a request for tomorrow or later; we confirm it in the app.
• Delivery history: every delivery, with filters by date, milk type and status.
• Monthly bill: a day-by-day breakup with rates, previous dues, payments and the amount payable.
• Notifications: when your bill is ready, a payment is recorded, a request is approved or a price changes.
• Profile: keep your address and alternate number up to date.

Your login is created by Shree Shyam Dairy Farm. Log in with your mobile number and
the password we share with you. Not a customer yet? Contact us to start a delivery.
```

---

## 2. SSD Farm Delivery: `com.ssdfarm.delivery`

- **App name**: `SSD Farm Delivery`
- **Category**: Business · **Free**
- **Feature graphic**: `graphics/feature_graphic_delivery.png` (same icon)

**Short description**:
```
Daily delivery list for Shree Shyam Dairy Farm delivery staff.
```

**Full description**:
```
SSD Farm Delivery is the work app for delivery staff of Shree Shyam Dairy Farm.

• Today's list: every customer on your route with milk type, quantity and slot (morning/evening).
• One-tap marking: mark each delivery as Delivered or Not delivered (with a reason).
• Directions: open a customer's location in Google Maps.
• Daily summary: delivered, pending and not-delivered counts at a glance.

For SSD Farm staff only. Your login is created by the farm office.
```

---

## 3. SSD Farm Admin: `com.ssdfarm.admin`

- **App name**: `SSD Farm Admin`
- **Category**: Business · **Free**
- **Feature graphic**: `graphics/feature_graphic_admin.png` (same icon)

**Short description**:
```
Office app for Shree Shyam Dairy Farm: customers, deliveries, prices and billing.
```

**Full description**:
```
SSD Farm Admin is the office management app for Shree Shyam Dairy Farm.

• Customers: add and edit customers, addresses and map location, milk subscriptions and slots.
• Logins: create and manage logins for customers and delivery staff.
• Delivery tracking: generate each day's delivery list and follow it live as staff mark deliveries.
• Requests: approve or reject customers' skip and quantity-change requests.
• Prices: rate history per milk type and grade, effective from any date.
• Billing & payments: generate monthly bills and record payments.
• Reports: daily deliveries, outstanding dues, collections and more.

For SSD Farm office staff only.
```

---

## Play Console forms: same answers for all three apps unless noted

### App access
"All or some functionality is restricted" → add instructions:
```
Log in with the mobile number and password below. Accounts are created by the
business, so there is no public sign-up.
Mobile number: <10-digit test number>
Password: <test password>
```
Use a dedicated **test login per app** that you create in the Admin app: a test
customer for SSD Farm, a test delivery boy for SSD Farm Delivery, and a test
admin for SSD Farm Admin. Give the test customer a subscription and the test
delivery boy at least one assigned test customer, so reviewers see real screens.

### Ads
**Yes, my app contains ads.** All three apps show a Google AdMob banner under every
screen (added 1 Dec 2026, see PROJECT_STATUS.md). The store page will show
"Contains ads".

### Advertising ID
**Yes**, the app uses advertising ID (the Google Mobile Ads SDK adds the
`com.google.android.gms.permission.AD_ID` permission automatically). Purposes:
**Advertising or marketing** and **Analytics**.

### Content rating (IARC questionnaire)
Category: **"All Other App Types"** (utility/productivity). Answer **No** to every
question (violence, sexuality, language, drugs, gambling, user-to-user
interaction/chat, sharing location with other users, digital purchases).
Expected rating: **Everyone / 3+**.

### Target audience and content
Age groups: **18 and over** only. "Could this app unintentionally appeal to
children?" **No**.

### News app: No. · Government app: No. · Health app: No.
### Financial features: "My app doesn't provide any financial features."
(It only records cash/offline payments; there's no payment processing.)
### COVID-19 contact tracing: No. · Data/VPN/permissions declarations: none needed.

### Data safety
- Does your app collect or share any of the required user data types? **Yes**
- Is all data encrypted in transit? **Yes**
- Do you provide a way for users to request that their data is deleted? **Yes**,
  URL: `https://ssd-farm.web.app/delete-account.html`
- Account creation method: **"My app does not allow users to create an account"**
  for SSD Farm and SSD Farm Delivery (logins are created by the business).
  SSD Farm Admin creates accounts *for other people*. If the form asks, choose the
  option that accounts are created by the business, and give the deletion URL above.
  Then "Can users login with accounts created outside of the app?" **Yes** →
  SSD Farm: **Out of app identification (service subscription)**; Delivery and
  Admin: **Through employment, or enterprise accounts**.

**App data** (all: **Collected = Yes, Shared = No, Processed ephemerally = No,
Required, Purposes = App functionality + Account management**):

| Category | Data type | Customer | Delivery | Admin |
|---|---|---|---|---|
| Personal info | Name | ✔ | ✔ | ✔ |
| Personal info | Phone number | ✔ | ✔ | ✔ |
| Personal info | Address | ✔ | ✔ (reads customers') | ✔ |
| Personal info | User IDs | ✔ | ✔ | ✔ |
| Financial info | Purchase history (deliveries, bills, payments) | ✔ | — | ✔ |
| App activity | Other user-generated content (skip/quantity requests, not-delivered reasons) | ✔ | ✔ | ✔ |

**AdMob data** (all three apps; this is what Google documents the Mobile Ads SDK
collecting. All: **Collected = Yes, Shared = Yes** (sent to Google AdMob),
**Processed ephemerally = No, Required, Purposes = Advertising or marketing +
Analytics + Fraud prevention, security, and compliance**):

| Category | Data type |
|---|---|
| Location | Approximate location (from IP address) |
| App activity | App interactions (ad views and taps) |
| App info and performance | Crash logs, Diagnostics |
| Device or other IDs | Device or other IDs (advertising ID) |

Do **not** tick *Precise* location: the apps never read the device's GPS. The
customer's home map pin is typed in by Admin and counts as part of their
Address. Google Firebase is a *service provider* processing data on your
behalf, so the app data above is **not** "shared"; AdMob uses the ad data for
its own purposes, so that *is* shared.
