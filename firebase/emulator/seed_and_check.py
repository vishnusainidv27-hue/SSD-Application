"""Seeds the LOCAL Firebase emulators with test logins and data, then checks
the Firestore rules for a delivery boy. Never talks to the live project: every
URL below is localhost (emulator ports from firebase.json).

Run (emulators must already be running, see firebase/emulator/README.md):
    python -I firebase/emulator/seed_and_check.py [seed|check|all]

Test logins (mobile / password), emulator only:
    Admin          9000000001 / test1234
    Delivery boy   9000000002 / test1234   (Test Driver)
    Delivery boy 2 9000000003 / test1234   (Other Driver)
    Customer       9000000011 / test1234   (Test Customer A)
"""
import datetime
import json
import sys
import urllib.error
import urllib.request

PROJECT = "ssd-farm"  # the apps' projectId; the emulator keeps data per id
AUTH = "http://127.0.0.1:9099"
FS = f"http://127.0.0.1:8080/v1/projects/{PROJECT}/databases/(default)/documents"
PASSWORD = "test1234"


def call(method, url, body=None, token="owner"):
    """One HTTP request. token 'owner' bypasses rules (emulator admin)."""
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(req) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def val(v):
    if v is None:
        return {"nullValue": None}
    if isinstance(v, bool):
        return {"booleanValue": v}
    if isinstance(v, int):
        return {"integerValue": str(v)}
    if isinstance(v, float):
        return {"doubleValue": v}
    if isinstance(v, datetime.datetime):
        return {"timestampValue": v.strftime("%Y-%m-%dT%H:%M:%SZ")}
    if isinstance(v, list):
        return {"arrayValue": {"values": [val(x) for x in v]}}
    return {"stringValue": str(v)}


def doc(fields):
    return {"fields": {k: val(v) for k, v in fields.items()}}


def day(d):
    """A calendar date stored as UTC midnight (PriceModel.dayToTimestamp)."""
    return datetime.datetime(d.year, d.month, d.day)


def put(path, fields, token="owner"):
    return call("PATCH", f"{FS}/{path}", doc(fields), token)


def user(mobile, password=PASSWORD):
    email = f"{mobile}@ssdfarm.app"
    st, r = call("POST", f"{AUTH}/identitytoolkit.googleapis.com/v1/"
                 f"accounts:signUp?key=fake", {"email": email,
                 "password": password, "returnSecureToken": True}, token=None)
    if st != 200:  # already there: sign in instead
        st, r = call("POST", f"{AUTH}/identitytoolkit.googleapis.com/v1/"
                     f"accounts:signInWithPassword?key=fake", {"email": email,
                     "password": password, "returnSecureToken": True}, token=None)
    assert st == 200, r
    return r["localId"], r["idToken"]


TODAY = datetime.date.today()


def seed():
    admin, _ = user("9000000001")
    boy, _ = user("9000000002")
    boy2, _ = user("9000000003")
    cust_a, _ = user("9000000011")
    put(f"users/{admin}", {"role": "admin", "name": "Test Admin",
                           "mobile": "9000000001", "active": True})
    put(f"users/{boy}", {"role": "deliveryBoy", "name": "Test Driver",
                         "mobile": "9000000002", "active": True})
    put(f"users/{boy2}", {"role": "deliveryBoy", "name": "Other Driver",
                          "mobile": "9000000003", "active": True})
    put(f"users/{cust_a}", {"role": "customer", "name": "Test Customer A",
                            "mobile": "9000000011", "active": True})
    for milk, rate in (("cow", 60.0), ("buffalo", 70.0)):
        put(f"priceList/{milk}_standard_20260101", {
            "milkType": milk, "grade": "standard", "ratePerLitre": rate,
            "effectiveFrom": day(datetime.date(2026, 1, 1)),
            "effectiveTo": None, "changedBy": admin,
            "changedByName": "Test Admin"})

    def customer(cid, name, flat, milk, litres, boy_id, active=True,
                 mobile="", alternate="", packing="bottle"):
        put(f"customers/{cid}", {
            "name": name, "mobile": mobile,
            "alternateMobile": alternate, "societyName": "Test Society",
            "blockName": "A", "floor": "1", "flatNumber": flat,
            "landmark": "", "finalAddress": "", "latitude": None,
            "longitude": None, "assignedDeliveryBoyId": boy_id,
            "milkTypes": [milk], "active": active, "shift": "morning",
            "packing": packing})
        put(f"subscriptions/{cid}_{milk}", {
            "customerId": cid, "milkType": milk, "grade": "standard",
            "quantityLitres": litres, "frequency": "daily",
            "startDate": day(datetime.date(2026, 1, 1)), "active": True,
            "timeSlot": "morning"})

    # Phone numbers for the Call button: A one, B two (picker), C none.
    customer(cust_a, "Test Customer A", "101", "cow", 2.0, boy,
             mobile="9000000011")
    # A also takes buffalo, to test skipping one milk or both.
    put(f"customers/{cust_a}?updateMask.fieldPaths=milkTypes",
        {"milkTypes": ["cow", "buffalo"]})
    put(f"subscriptions/{cust_a}_buffalo", {
        "customerId": cust_a, "milkType": "buffalo", "grade": "standard",
        "quantityLitres": 1.0, "frequency": "daily",
        "startDate": day(datetime.date(2026, 1, 1)), "active": True,
        "timeSlot": "morning"})
    customer("testCustB", "Test Customer B (skips today)", "102", "buffalo",
             1.0, boy, mobile="9000000012", alternate="9000000013")
    customer("testCustC", "Test Customer C (no phone)", "103", "cow", 1.5,
             boy)
    customer("testCustD", "Test Customer D (inactive)", "104", "cow", 1.0,
             boy, active=False)
    customer("testCustE", "Test Customer E (other driver)", "105", "cow",
             1.0, boy2)
    # Bucket customer, like Sagar Patel: 9 L buffalo morning, 20 L evening,
    # each in one bucket of that size.
    customer("testCustG", "Sagar Test (bucket)", "106", "buffalo", 9.0, boy,
             mobile="9000000016", packing="bucket")
    put("subscriptions/testCustG_buffalo_evening", {
        "customerId": "testCustG", "milkType": "buffalo", "grade": "standard",
        "quantityLitres": 20.0, "frequency": "daily",
        "startDate": day(datetime.date(2026, 1, 1)), "active": True,
        "timeSlot": "evening"})
    # Customer B's approved skip for today only.
    put(f"deliveryExceptions/testCustB_skip_{TODAY:%Y%m%d}", {
        "customerId": "testCustB", "date": day(TODAY), "type": "skip",
        "milkType": None, "slot": None, "requestedQty": None,
        "appliesFrom": "single", "status": "approved", "approvedBy": admin,
        "note": "Test skip"})
    # A row already under the other driver (rules check: can't overwrite it).
    put(f"deliveries/testCustE_{TODAY:%Y%m%d}_cow", {
        "customerId": "testCustE", "date": day(TODAY), "milkType": "cow",
        "grade": "standard", "quantityLitres": 1.0, "rateApplied": 60.0,
        "status": "pending", "remark": None, "deliveryBoyId": boy2,
        "timeSlot": "morning", "removed": False})
    print(f"Seeded. Driver uid {boy}. No delivery rows for Test Driver "
          "(as if nobody opened the Admin app).")


def check():
    boy, token = user("9000000002")
    boy2, _ = user("9000000003")
    results = []

    def expect(name, status, ok):
        allowed = status == 200
        results.append((name, allowed == ok, status))

    def query(collection, field, value):
        body = {"structuredQuery": {"from": [{"collectionId": collection}]}}
        if field:
            body["structuredQuery"]["where"] = {"fieldFilter": {
                "field": {"fieldPath": field}, "op": "EQUAL",
                "value": val(value)}}
        st, r = call("POST", f"{FS}:runQuery", body, token)
        return st, r

    expect("list own customers (assignedDeliveryBoyId == me)",
           query("customers", "assignedDeliveryBoyId", boy)[0], True)
    expect("list ALL customers", query("customers", None, None)[0], False)
    expect("read a customer's subscriptions",
           query("subscriptions", "customerId", "testCustC")[0], True)
    expect("read a customer's requests",
           query("deliveryExceptions", "customerId", "testCustB")[0], True)
    missing = f"deliveries/testCustC_{TODAY:%Y%m%d}_buffalo"
    st, _ = call("GET", f"{FS}/{missing}", token=token)
    results.append(("check a row that doesn't exist (404, not 403)",
                    st == 404, st))
    row = {"customerId": "testCustX", "date": day(TODAY), "milkType": "cow",
           "grade": "standard", "quantityLitres": 1.0, "rateApplied": 60.0,
           "status": "pending", "remark": None, "timeSlot": "morning",
           "removed": False}
    expect("create a row under my own id",
           put(f"deliveries/testCustX_{TODAY:%Y%m%d}_cow",
               {**row, "deliveryBoyId": boy}, token)[0], True)
    expect("create a row under another driver's id",
           put(f"deliveries/testCustY_{TODAY:%Y%m%d}_cow",
               {**row, "customerId": "testCustY", "deliveryBoyId": boy2},
               token)[0], False)
    expect("overwrite another driver's existing row",
           put(f"deliveries/testCustE_{TODAY:%Y%m%d}_cow",
               {**row, "customerId": "testCustE", "deliveryBoyId": boy},
               token)[0], False)
    expect("read another driver's row",
           call("GET", f"{FS}/deliveries/testCustE_{TODAY:%Y%m%d}_cow",
                token=token)[0], False)
    expect("update my own row",
           put(f"deliveries/testCustX_{TODAY:%Y%m%d}_cow",
               {**row, "deliveryBoyId": boy, "status": "delivered"},
               token)[0], True)
    # Undo a mistaken mark (the app's merge write: status/remark set,
    # markedAt removed, every other field kept).
    mask = "updateMask.fieldPaths=status&updateMask.fieldPaths=remark" \
           "&updateMask.fieldPaths=markedAt"
    undo = doc({"status": "pending", "remark": None})
    expect("undo my own mark (back to pending)",
           call("PATCH", f"{FS}/deliveries/testCustX_{TODAY:%Y%m%d}_cow?{mask}",
                undo, token)[0], True)
    expect("undo another driver's mark",
           call("PATCH", f"{FS}/deliveries/testCustE_{TODAY:%Y%m%d}_cow?{mask}",
                undo, token)[0], False)
    # Customer withdraws a request Admin hasn't answered (Customer App's
    # "Cancel request" / "Edit"); an answered one can't be removed.
    cust, ctoken = user("9000000011")
    req = {"customerId": cust, "date": day(TODAY + datetime.timedelta(days=3)),
           "type": "skip", "milkType": None, "slot": None,
           "requestedQty": None, "appliesFrom": "single", "status": "pending",
           "approvedBy": None, "note": None}
    put("deliveryExceptions/ruleCheckPending", req)
    put("deliveryExceptions/ruleCheckApproved", {**req, "status": "approved"})
    put("deliveryExceptions/ruleCheckOther",
        {**req, "customerId": "someoneElse"})
    expect("customer cancels own pending request",
           call("DELETE", f"{FS}/deliveryExceptions/ruleCheckPending",
                token=ctoken)[0], True)
    expect("customer deletes own APPROVED request",
           call("DELETE", f"{FS}/deliveryExceptions/ruleCheckApproved",
                token=ctoken)[0], False)
    expect("customer deletes another customer's request",
           call("DELETE", f"{FS}/deliveryExceptions/ruleCheckOther",
                token=ctoken)[0], False)
    expect("customer approves own request",
           put("deliveryExceptions/ruleCheckOther2",
               {**req, "status": "approved"}, ctoken)[0], False)
    # Packing (bottle / bucket) is Admin-only; the rest of the profile isn't.
    expect("customer edits own name",
           call("PATCH", f"{FS}/customers/{cust}?updateMask.fieldPaths=name",
                {"fields": {"name": {"stringValue": "Test Customer A"}}},
                ctoken)[0], True)
    expect("customer switches self to bucket packing",
           call("PATCH",
                f"{FS}/customers/{cust}?updateMask.fieldPaths=packing",
                {"fields": {"packing": {"stringValue": "bucket"}}},
                ctoken)[0], False)
    for d in ("ruleCheckApproved", "ruleCheckOther"):
        call("DELETE", f"{FS}/deliveryExceptions/{d}")
    # Clean up the rule-check row so it doesn't show on the test list.
    call("DELETE", f"{FS}/deliveries/testCustX_{TODAY:%Y%m%d}_cow")
    failed = 0
    for name, ok, st in results:
        failed += not ok
        print(f"{'PASS' if ok else 'FAIL'}  {name}  (HTTP {st})")
    print(f"{len(results) - failed}/{len(results)} rule checks passed")
    return failed == 0


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else "all"
    if mode in ("seed", "all"):
        seed()
    if mode in ("check", "all"):
        sys.exit(0 if check() else 1)
