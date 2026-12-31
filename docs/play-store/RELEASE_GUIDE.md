# Play Store release guide: SSD Farm (3 Android apps)

Everything in the code is ready. These are the steps only you can do, in order.
Copy-paste text for Play Console is in [LISTINGS.md](LISTINGS.md).

| App | Package ID (permanent once published) | Folder |
|---|---|---|
| SSD Farm | `com.ssdfarm.customer` | `Customer App/` |
| SSD Farm Delivery | `com.ssdfarm.delivery` | `Delivery Boy App/` |
| SSD Farm Admin | `com.ssdfarm.admin` | `Admin App/Mobile app/` |

> **The package IDs changed on 1 Dec 2026** (they were `com.ssdfarm.customer_app`,
> `…delivery_boy_app` and `…admin_mobile_app`). Phones with the old test APKs will
> show the new build as a *separate* app. Uninstall the old one. The new IDs are
> already registered in Firebase. The old Android apps are still listed in Firebase
> Console → Project settings; delete them there once nobody uses the old APKs.

---

## Step 1: Google Play developer account (one-time, $25)

<https://play.google.com/console/signup>, signed in with the developer's own
Google account (the user decided this; Firebase stays on the dairy farm account).

- **Personal** account: needs ID verification. **New personal accounts must run a
  closed test with at least 12 testers, opted in for 14 days in a row, before they
  can publish to Production.** Plan for this: about 2 weeks before going public.
- **Organization** account: needs a D-U-N-S number for the business (free, but can
  take days or weeks to get). It skips the 12-tester rule.

## Step 2: Publish the privacy policy and account-deletion pages ✅ DONE (1 Dec 2026, live)

Play requires both URLs. The pages are in `firebase/hosting/` and use Firebase
Hosting, which is free on the Spark plan. **First read them and confirm the contact
email (`dairyfarmshreeshyam@gmail.com`) is the one you want public.** Then, in
PowerShell:

```powershell
$env:NODE_OPTIONS="--dns-result-order=ipv4first"
cd "E:\VsCodeWorkSpace\SSD-Application\firebase"
firebase deploy --only hosting --project ssd-farm --account dairyfarmshreeshyam@gmail.com
```

Then check <https://ssd-farm.web.app/privacy.html> and
<https://ssd-farm.web.app/delete-account.html> open on your phone.
(Or ask Claude Code to run the deploy for you once you've approved the text.)

## Step 3: Create the upload keystore (one keystore for all three apps) ✅ DONE

> Already created on 1 Dec 2026: `%USERPROFILE%\ssd-farm-upload.jks`, with its
> password in `%USERPROFILE%\ssd-farm-upload-KEYSTORE-PASSWORD.txt`. The three
> `key.properties` files are in place. **Back up both files.** The steps below
> are only for re-creating it on a new machine.

```powershell
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkey -v `
  -keystore "$env:USERPROFILE\ssd-farm-upload.jks" `
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

It asks for a password and your name/organisation. Use the same password for the
key when asked.

**Back up `ssd-farm-upload.jks` and the password now**, for example to Google Drive
plus a password manager, never to git. With Play App Signing, which is compulsory for
new apps, Google holds the real signing key, so losing this upload key is
*recoverable* through Play support. It is still a slow, painful process.

Then create a file named `key.properties` in **each** of these three folders:
`Customer App\android\`, `Delivery Boy App\android\`, `Admin App\Mobile app\android\`.
Each file has the same content:

```properties
storeFile=C:/Users/admin/ssd-farm-upload.jks
storePassword=YOUR_PASSWORD
keyAlias=upload
keyPassword=YOUR_PASSWORD
```

(Use forward slashes. `key.properties` and `*.jks` are already gitignored.)

## Step 3b: AdMob (banner ads in all three apps) ✅ DONE (1 Dec 2026)

> Done by Claude Code in the developer's existing AdMob account (publisher
> `pub-8836193211558393`). Apps, banner units and the EU consent message
> ("SSD Farm apps - EU consent", published, with a "Do not consent" button)
> all exist, and the IDs are in the code:
>
> | App | AdMob App ID | Banner ad unit ID |
> |---|---|---|
> | SSD Farm | `ca-app-pub-8836193211558393~8152028467` | `ca-app-pub-8836193211558393/8301248453` |
> | SSD Farm Delivery | `ca-app-pub-8836193211558393~1227527466` | `ca-app-pub-8836193211558393/5483513428` |
> | SSD Farm Admin | `ca-app-pub-8836193211558393~4212783456` | `ca-app-pub-8836193211558393/6756679603` |
>
> **Store links and `app-ads.txt`** (31 Dec 2026): all three apps are linked to
> their Play listings, and `firebase/hosting/app-ads.txt` is live at
> <https://ssd-farm.web.app/app-ads.txt>. Keep that file, and keep
> ssd-farm.web.app as the website on each Play listing: AdMob uses both to verify
> the apps. Until verified, AdMob shows "Requires review / limited ad serving";
> re-check with AdMob → Apps → **Verify app** → **Check for updates**.

The steps below are for reference only (re-creating this on another account):

1. Go to <https://admob.google.com>, sign in with the Google account that should
   receive ad payments, and create the AdMob account (country India, time zone,
   currency INR). Add payment details later under Payments; that part is yours only.
2. **Apps → Add app → Android → "No, it isn't listed on a supported app store yet"**
   (choose "Yes" once the Play listing is live). App name `SSD Farm`. Repeat for
   `SSD Farm Delivery` and `SSD Farm Admin`.
3. In each app: **Ad units → Add ad unit → Banner**, name it `Bottom banner`.
4. For each app, copy:
   - the **App ID** (`ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY`, under App settings)
   - the banner **ad unit ID** (`ca-app-pub-XXXXXXXXXXXXXXXX/ZZZZZZZZZZ`)
5. **Privacy & messaging → GDPR → Create message**, select the three apps,
   link the privacy policy `https://ssd-farm.web.app/privacy.html` and publish.
   This is the consent popup EU/UK users see (the app already calls Google's
   UMP SDK; without a published message it simply shows nothing).
6. After the apps are live on Play, link each AdMob app to its Play listing
   (App settings → App store details), and add an `app-ads.txt` if AdMob asks.

Where the IDs go (Claude Code can do this once you send them):
- App ID → `val admobAppId = ...` in each app's `android/app/build.gradle.kts`
- Ad unit ID → `_releaseCustomerAndroid` / `_releaseDeliveryAndroid` /
  `_releaseAdminAndroid` in `shared/ssd_ads/lib/src/ad_unit_ids.dart`
  (debug builds always keep Google's test IDs).

⚠ **Never tap your own ads**, and tell staff not to either. AdMob suspends
accounts for invalid clicks, and the Admin and Delivery apps are used only by
you and your staff. Debug builds use test ads, so tapping those is safe.

## Step 4: Build the release bundles

```powershell
cd "E:\VsCodeWorkSpace\SSD-Application\Customer App";        flutter build appbundle --release
cd "E:\VsCodeWorkSpace\SSD-Application\Delivery Boy App";    flutter build appbundle --release
cd "E:\VsCodeWorkSpace\SSD-Application\Admin App\Mobile app"; flutter build appbundle --release
```

Each produces `build\app\outputs\bundle\release\app-release.aab`, which is the file
you upload. Check it's signed with your key, not the debug key:

```powershell
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -printcert -jarfile build\app\outputs\bundle\release\app-release.aab
```

The owner should show the name you typed in step 3, **not** `CN=Android Debug`.

**Every later update**: raise `version:` in that app's `pubspec.yaml`
(`1.0.0+1` → `1.0.1+2`; the number after `+` must always go up), then rebuild.

## Step 5: Create each app in Play Console

Do this three times: Play Console → **Create app** → name from the table above,
App, Free, accept the declarations. Then work through **Dashboard → "Set up your
app"** using [LISTINGS.md](LISTINGS.md):
privacy policy URL, app access with a test login, ads, content rating, target
audience, news/government/financial/health declarations, data safety, store
listing (descriptions, icon, feature graphic, screenshots), category and contact
details.

**Test logins for Google's reviewers**: in the Admin app, create one test customer
(with a milk subscription), one test delivery boy (assigned to that customer) and
one test admin. Put their mobile number and password under **App access**.
⚠ The test admin login can see all your real customers. If you don't want that,
publish SSD Farm Admin only to the **Internal testing** track. It stays private to
up to 100 email addresses you list, gets no public store page, and you never need to
send it to Production.

## Step 6: Screenshots (2 to 8 per app, phone)

On your Redmi, log in to each app (the test accounts are ideal, because they show no
real customer data) and take screenshots of the main screens:
- **Customer**: home, delivery history, bill, requests
- **Delivery**: today's list, summary
- **Admin**: home, customer list, delivery tracking, a report

Upload them under Store listing → Phone screenshots.

## Step 7: Upload and roll out

For each app: **Testing → Closed testing** (or **Internal testing** for a quick
first try) → Create release → upload `app-release.aab` → release notes
("First release") → Review → Roll out. Add testers by email list.
Testers install through the opt-in link Play gives you.

- Personal account: keep at least 12 testers opted in for 14 days, then apply for
  **Production** access from the Dashboard, and promote the release.
- First review usually takes 1 to 7 days.

## Step 8: Admin app maps key (only if the map stays blank in the Play build)

If your Google Maps API key is restricted to Android apps (Google Cloud Console →
APIs & Services → Credentials → the key → Application restrictions), add:
- package `com.ssdfarm.admin` + SHA-1 from **Play Console → SSD Farm Admin →
  Test and release → App integrity → App signing key certificate**
- package `com.ssdfarm.admin` + SHA-1 of your upload key (`keytool -list -v -keystore
  %USERPROFILE%\ssd-farm-upload.jks -alias upload`)

## Not covered here
- **iOS / App Store**: still needs a Mac; unchanged.
- **Admin Web**: not a Play Store app. It can be hosted on the same Firebase
  Hosting later if you want it on a public URL.
