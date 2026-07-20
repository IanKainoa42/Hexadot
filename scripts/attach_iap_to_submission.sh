#!/bin/bash
# Re-attaches the Full Game in-app purchase to hexadot's App Store review submission.
#
# WHY: the first in-app purchase for an app must be reviewed alongside an app version.
# The current submission contains only the app version, so the IAP sits at
# READY_TO_SUBMIT and would never be reviewed.
#
# COST: the pending submission is already WAITING_FOR_REVIEW and items cannot be added
# to a submitted submission. This cancels it and builds a new one containing BOTH the
# app version and the IAP — which LOSES the current queue position.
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
VERSION = "6b2498e4-ac64-4b1b-9185-227785522e02"

token = jwt.encode(
    {"iss": ISS, "iat": int(time.time()), "exp": int(time.time()) + 900,
     "aud": "appstoreconnect-v1"},
    open(KEY).read(), algorithm="ES256", headers={"kid": KID, "typ": "JWT"})

def call(method, path, body=None):
    req = urllib.request.Request(
        "https://api.appstoreconnect.apple.com/" + path,
        method=method,
        data=json.dumps(body).encode() if body else None,
        headers={"Authorization": "Bearer " + token,
                 "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        raise SystemExit(f"{method} {path} -> {e.code}\n{e.read().decode()}")

# 1. Cancel whatever is currently in flight.
for sub in call("GET", f"v1/reviewSubmissions?filter[app]={APP}&limit=10")["data"]:
    if sub["attributes"]["state"] in ("WAITING_FOR_REVIEW", "IN_REVIEW", "READY_FOR_REVIEW"):
        print("cancelling submission", sub["id"], sub["attributes"]["state"])
        call("PATCH", f"v1/reviewSubmissions/{sub['id']}",
             {"data": {"type": "reviewSubmissions", "id": sub["id"],
                       "attributes": {"canceled": True}}})
        time.sleep(3)

# 2. Fresh submission carrying both items.
sub_id = call("POST", "v1/reviewSubmissions",
              {"data": {"type": "reviewSubmissions",
                        "attributes": {"platform": "IOS"},
                        "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}}
              )["data"]["id"]
print("new submission", sub_id)

def add(rel, kind, ident):
    call("POST", "v1/reviewSubmissionItems",
         {"data": {"type": "reviewSubmissionItems",
                   "relationships": {
                       "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub_id}},
                       rel: {"data": {"type": kind, "id": ident}}}}})
    print("  added", rel)

add("appStoreVersion", "appStoreVersions", VERSION)
add("inAppPurchaseV2", "inAppPurchases", IAP)

# 3. Submit.
call("PATCH", f"v1/reviewSubmissions/{sub_id}",
     {"data": {"type": "reviewSubmissions", "id": sub_id,
               "attributes": {"submitted": True}}})
print("submitted")

state = call("GET", f"v1/reviewSubmissions/{sub_id}")["data"]["attributes"]["state"]
iap_state = call("GET", f"v2/inAppPurchases/{IAP}")["data"]["attributes"]["state"]
print(f"submission={state}  iap={iap_state}")
PY
