#!/bin/bash
# Merges hexadot's two half-submissions into one reviewable submission.
#
# STATE THIS FIXES:
#   750ef907  app version 1.0 only, WAITING_FOR_REVIEW
#   34b20dc5  the Full Game IAP only, draft (created by "Add for Review")
# An app's FIRST in-app purchase must be reviewed alongside an app version, so
# neither submission can go through alone — hence ASC's "needs a version".
#
# WHAT IT DOES: cancels the version-only submission (freeing version 1.0), moves the
# version into the existing IAP draft, submits that draft with BOTH items.
#
# COST: loses the queue position held since Jul 17. Unavoidable — items cannot be
# added to a submission that is already WAITING_FOR_REVIEW.
#
# Run it yourself (the auto-mode classifier blocks ASC state-changing writes):
#   ! bash native/CascadeHex/scripts/attach_iap_to_submission.sh
set -euo pipefail

python3 - <<'PY'
import json, time, urllib.request, urllib.error, jwt

KID = "8APDGY74BZ"
ISS = "7642a25e-aca7-402d-8b7d-de18dfef1756"
KEY = "/Users/ianrichardson/.appstoreconnect/private_keys/AuthKey_8APDGY74BZ.p8"
APP = "6791683864"
IAP = "6791707329"

token = jwt.encode(
    {"iss": ISS, "iat": int(time.time()), "exp": int(time.time()) + 900,
     "aud": "appstoreconnect-v1"},
    open(KEY).read(), algorithm="ES256", headers={"kid": KID, "typ": "JWT"})

def call(method, path, body=None, retry_on_409=0):
    """retry_on_409: cancelling a submission does not free its items immediately —
    ASC keeps reporting ITEM_PART_OF_ANOTHER_SUBMISSION for a while afterwards."""
    for attempt in range(retry_on_409 + 1):
        req = urllib.request.Request(
            "https://api.appstoreconnect.apple.com/" + path, method=method,
            data=json.dumps(body).encode() if body else None,
            headers={"Authorization": "Bearer " + token, "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req) as r:
                raw = r.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as e:
            detail = e.read().decode()
            if e.code == 409 and attempt < retry_on_409:
                print(f"  409, waiting for ASC to release the item "
                      f"({attempt + 1}/{retry_on_409})")
                time.sleep(15)
                continue
            raise SystemExit(f"{method} {path} -> {e.code}\n{detail}")

# --- Survey: classify every live submission by what it actually carries. ---
version_sub = iap_sub = None
for sub in call("GET", f"v1/reviewSubmissions?filter[app]={APP}&limit=20")["data"]:
    if sub["attributes"]["state"] == "COMPLETE":
        continue
    items = call("GET", f"v1/reviewSubmissions/{sub['id']}/items?include=appStoreVersion")["data"]
    has_version = any(i.get("relationships", {}).get("appStoreVersion", {}).get("data") for i in items)
    print(f"submission {sub['id']}  {sub['attributes']['state']}  "
          f"{'version' if has_version else 'iap-only'}  items={len(items)}")
    if has_version:
        version_sub = sub
    elif items:
        iap_sub = sub

# Resolve the version from the app itself, not from a submission — on a re-run the
# version is already free and belongs to no submission at all.
VERSION = call("GET", f"v1/apps/{APP}/appStoreVersions?limit=1"
                      "&fields[appStoreVersions]=versionString,appStoreState")["data"][0]
print(f"version {VERSION['attributes']['versionString']} "
      f"{VERSION['attributes']['appStoreState']}")
VERSION = VERSION["id"]

# --- 1. Free the version by cancelling the submission holding it (if any). ---
if version_sub:
    print("cancelling", version_sub["id"])
    call("PATCH", f"v1/reviewSubmissions/{version_sub['id']}",
         {"data": {"type": "reviewSubmissions", "id": version_sub["id"],
                   "attributes": {"canceled": True}}})
    time.sleep(15)
else:
    print("version is not held by any submission — nothing to cancel")

# --- 2. Reuse the IAP draft if it exists, else make one. ---
if iap_sub:
    sub_id = iap_sub["id"]
    print("reusing IAP draft", sub_id)
else:
    sub_id = call("POST", "v1/reviewSubmissions",
                  {"data": {"type": "reviewSubmissions",
                            "attributes": {"platform": "IOS"},
                            "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}}
                  )["data"]["id"]
    print("created submission", sub_id)
    call("POST", "v1/reviewSubmissionItems",
         {"data": {"type": "reviewSubmissionItems", "relationships": {
             "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub_id}},
             "inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": IAP}}}}})
    print("  added iap")

# --- 3. Put the version in alongside the IAP. ---
call("POST", "v1/reviewSubmissionItems",
     {"data": {"type": "reviewSubmissionItems", "relationships": {
         "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub_id}},
         "appStoreVersion": {"data": {"type": "appStoreVersions", "id": VERSION}}}}},
     retry_on_409=6)
print("  added version")

# --- 4. Submit, then verify both items really are in there. ---
call("PATCH", f"v1/reviewSubmissions/{sub_id}",
     {"data": {"type": "reviewSubmissions", "id": sub_id,
               "attributes": {"submitted": True}}})

items = call("GET", f"v1/reviewSubmissions/{sub_id}/items?include=appStoreVersion")["data"]
state = call("GET", f"v1/reviewSubmissions/{sub_id}")["data"]["attributes"]["state"]
iap_state = call("GET", f"v2/inAppPurchases/{IAP}")["data"]["attributes"]["state"]
print(f"\nsubmission={state}  items={len(items)}  iap={iap_state}")
if len(items) < 2:
    raise SystemExit("EXPECTED 2 ITEMS (version + iap) — check ASC before walking away")
print("both items submitted together")
PY
