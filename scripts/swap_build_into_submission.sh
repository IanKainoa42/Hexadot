#!/bin/bash
# Swaps a new build into an app version that is already WAITING_FOR_REVIEW.
#
# WHY A SCRIPT: Claude Code's auto-mode permission classifier blocks ASC
# state-changing writes (cancel/submit). Run it yourself:
#   ! bash scripts/swap_build_into_submission.sh
#
# THE TRAP THIS AVOIDS (cost 2 days on 2026-07-19): cancelling a review
# submission marks EVERY item REMOVED, not just the app version. Hexadot's
# submission also carries the Full Game IAP, and an app's FIRST in-app purchase
# must be reviewed alongside an app version. Re-adding only the version silently
# orphans the IAP and the app sits in review with a purchase that can't complete.
# So: enumerate items BEFORE cancelling, re-add all of them, assert 2 at the end.
#
# Everything is resolved dynamically from the API — no ids hardcoded except the
# app. Safe to re-run: it reuses an existing unsubmitted submission if present.
set -euo pipefail

TARGET_BUILD="${1:-8}"
echo "==> Swapping build $TARGET_BUILD into the version under review"

python3 - "$TARGET_BUILD" <<'PY'
import json, sys, time, urllib.request, urllib.error, jwt

TARGET = sys.argv[1]
KID = "8APDGY74BZ"
ISS = "7642a25e-aca7-402d-8b7d-de18dfef1756"
KEY = "/Users/ianrichardson/.appstoreconnect/private_keys/AuthKey_8APDGY74BZ.p8"
APP = "6791683864"
BASE = "https://api.appstoreconnect.apple.com/v1/"

def call(method, path, body=None):
    tok = jwt.encode({"iss": ISS, "exp": int(time.time()) + 900, "aud": "appstoreconnect-v1"},
                     open(KEY).read(), algorithm="ES256", headers={"kid": KID, "typ": "JWT"})
    data = json.dumps(body).encode() if body else None
    r = urllib.request.Request(BASE + path, data=data, method=method,
                               headers={"Authorization": "Bearer " + tok,
                                        "Content-Type": "application/json"})
    try:
        resp = urllib.request.urlopen(r)
        raw = resp.read()
        return resp.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        return e.code, {"raw": e.read().decode()}

def die(msg):
    print("!! " + msg); sys.exit(1)

# --- resolve version + build -------------------------------------------------
st, vs = call("GET", f"apps/{APP}/appStoreVersions?limit=1")
if st != 200 or not vs.get("data"): die(f"cannot read versions: {vs}")
ver = vs["data"][0]
vid = ver["id"]
print(f"version {ver['attributes']['versionString']} ({vid}) state={ver['attributes'].get('appStoreState') or ver['attributes'].get('appVersionState')}")

st, bs = call("GET", f"builds?filter[app]={APP}&limit=20&sort=-uploadedDate")
match = [b for b in bs.get("data", []) if b["attributes"].get("version") == TARGET]
if not match: die(f"build {TARGET} not found")
if match[0]["attributes"].get("processingState") != "VALID":
    die(f"build {TARGET} is {match[0]['attributes'].get('processingState')}, not VALID")
bid = match[0]["id"]
print(f"build {TARGET} ({bid}) VALID")

# --- enumerate items of the active submission BEFORE cancelling --------------
st, subs = call("GET", f"apps/{APP}/reviewSubmissions?limit=10")
active = [s for s in subs.get("data", [])
          if s["attributes"].get("state") in ("WAITING_FOR_REVIEW", "IN_REVIEW", "READY_FOR_REVIEW", "UNRESOLVED_ISSUES")]

iap_ids, had_version = [], False
if active:
    sub = active[0]
    sid = sub["id"]
    print(f"active submission {sid[:8]} state={sub['attributes'].get('state')}")
    st, items = call("GET", f"reviewSubmissions/{sid}/items")
    for it in items.get("data", []):
        rel = it.get("relationships", {})
        if rel.get("appStoreVersion", {}).get("data"):
            had_version = True
        iap = rel.get("inAppPurchaseV2", {}).get("data")
        if iap:
            iap_ids.append(iap["id"])
    print(f"   items: version={had_version} iaps={iap_ids or 'none'}")
    if not iap_ids:
        print("   !! WARNING: no IAP item found. If this app's first IAP should ride")
        print("      along, stop and check before continuing.")

    print(f"==> cancelling {sid[:8]} (this REMOVES all items)")
    st, r = call("PATCH", f"reviewSubmissions/{sid}",
                 {"data": {"type": "reviewSubmissions", "id": sid, "attributes": {"canceled": True}}})
    if st not in (200, 204): die(f"cancel failed {st}: {r}")
    print("   cancelled")
else:
    print("no active submission; will resolve IAP from the app record")

# fall back to any IAP that still needs review
if not iap_ids:
    st, iaps = call("GET", f"apps/{APP}/inAppPurchasesV2?limit=10")
    for p in iaps.get("data", []):
        state = p["attributes"].get("state")
        if state not in ("APPROVED", "REMOVED_FROM_SALE"):
            iap_ids.append(p["id"])
            print(f"   IAP {p['attributes'].get('productId')} state={state} -> will submit")

# --- attach the new build ----------------------------------------------------
print(f"==> attaching build {TARGET} to version")
for attempt in range(10):
    st, r = call("PATCH", f"appStoreVersions/{vid}/relationships/build",
                 {"data": {"type": "builds", "id": bid}})
    if st in (200, 204):
        print("   attached"); break
    print(f"   attempt {attempt+1}: {st} {str(r)[:140]}")
    time.sleep(10)
else:
    die("could not attach build")

# --- new submission, re-adding EVERY item ------------------------------------
st, subs = call("GET", f"apps/{APP}/reviewSubmissions?limit=10")
draft = [s for s in subs.get("data", []) if s["attributes"].get("state") == "READY_FOR_REVIEW"
         and not s["attributes"].get("submittedDate")]
if draft:
    sid = draft[0]["id"]; print(f"==> reusing draft submission {sid[:8]}")
else:
    st, r = call("POST", "reviewSubmissions",
                 {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                           "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})
    if st not in (200, 201): die(f"create submission failed {st}: {r}")
    sid = r["data"]["id"]; print(f"==> created submission {sid[:8]}")

def add_item(rel, label):
    # items stay locked to the just-cancelled submission for 15-60s
    for attempt in range(12):
        st, r = call("POST", "reviewSubmissionItems",
                     {"data": {"type": "reviewSubmissionItems",
                               "relationships": dict(
                                   {"reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sid}}},
                                   **rel)}})
        if st in (200, 201):
            print(f"   + {label}"); return True
        blob = str(r)
        if "ITEM_PART_OF_ANOTHER_SUBMISSION" in blob or st == 409:
            print(f"   {label}: locked, retry {attempt+1}/12"); time.sleep(10); continue
        if "ALREADY" in blob.upper():
            print(f"   = {label} already present"); return True
        print(f"   {label}: {st} {blob[:200]}"); time.sleep(6)
    return False

if not add_item({"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}, "app version"):
    die("could not re-add the app version")
for iid in iap_ids:
    if not add_item({"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iid}}}, f"IAP {iid}"):
        die(f"could not re-add IAP {iid} — DO NOT submit; the app would review without it")

# --- verify item count BEFORE submitting -------------------------------------
st, items = call("GET", f"reviewSubmissions/{sid}/items")
n = len(items.get("data", []))
expected = 1 + len(iap_ids)
print(f"==> submission holds {n} item(s), expected {expected}")
if n != expected:
    die("item count mismatch — not submitting")

st, r = call("PATCH", f"reviewSubmissions/{sid}",
             {"data": {"type": "reviewSubmissions", "id": sid, "attributes": {"submitted": True}}})
if st not in (200, 204): die(f"submit failed {st}: {r}")

st, chk = call("GET", f"reviewSubmissions/{sid}")
print(f"==> DONE. submission {sid[:8]} state={chk.get('data',{}).get('attributes',{}).get('state')} items={n}")
PY
