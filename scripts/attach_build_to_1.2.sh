#!/bin/bash
# Attaches build 30 (already uploaded to TestFlight) to the 1.2 App Store version
# draft that `fastlane ship_prepare` created. deliver's `build_number` option does
# NOT actually attach an existing build to a version in this fastlane release (2.232.2)
# -- it only suppresses a *fresh* binary re-upload -- so this relationship PATCH is
# the missing step. Read-only verification before and after.
#
# Run it yourself (the auto-mode classifier blocks ASC state-changing writes):
#   ! bash scripts/attach_build_to_1.2.sh
set -euo pipefail

python3 - <<'PY'
import json, time, urllib.request, urllib.error, jwt

KID = "8APDGY74BZ"
ISS = "7642a25e-aca7-402d-8b7d-de18dfef1756"
KEY = "/Users/ianrichardson/.appstoreconnect/private_keys/AuthKey_8APDGY74BZ.p8"
APP = "6791683864"
VERSION_STRING = "1.2"
BUILD_VERSION = "30"

token = jwt.encode(
    {"iss": ISS, "iat": int(time.time()), "exp": int(time.time()) + 900,
     "aud": "appstoreconnect-v1"},
    open(KEY).read(), algorithm="ES256", headers={"kid": KID, "typ": "JWT"})

def call(method, path, body=None):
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
        raise SystemExit(f"{method} {path} -> {e.code}\n{detail}")

# Resolve the 1.2 version id fresh rather than hardcoding it.
versions = call("GET", f"v1/apps/{APP}/appStoreVersions?limit=5"
                       "&fields[appStoreVersions]=versionString,appStoreState")["data"]
version = next((v for v in versions if v["attributes"]["versionString"] == VERSION_STRING), None)
if not version:
    raise SystemExit(f"No {VERSION_STRING} version found — did ship_prepare run?")
print(f"version {VERSION_STRING} -> {version['id']} ({version['attributes']['appStoreState']})")

# Resolve build 30's id fresh rather than hardcoding it.
builds = call("GET", f"v1/builds?filter[app]={APP}&filter[version]={BUILD_VERSION}"
                     "&fields[builds]=version,processingState,buildAudienceType")["data"]
if not builds:
    raise SystemExit(f"No build {BUILD_VERSION} found for this app")
build = builds[0]
print(f"build {BUILD_VERSION} -> {build['id']} "
      f"({build['attributes']['processingState']}, {build['attributes']['buildAudienceType']})")
if build["attributes"]["processingState"] != "VALID":
    raise SystemExit("Build is not VALID yet — wait for ASC processing to finish and re-run")

call("PATCH", f"v1/appStoreVersions/{version['id']}/relationships/build",
     {"data": {"type": "builds", "id": build["id"]}})
print("attach PATCH sent")

check = call("GET", f"v1/appStoreVersions/{version['id']}/build"
                    "?fields[builds]=version,processingState")
attached = check.get("data")
if not attached or attached["attributes"]["version"] != BUILD_VERSION:
    raise SystemExit(f"EXPECTED build {BUILD_VERSION} attached — got {attached}")
print(f"confirmed: version {VERSION_STRING} now carries build {attached['attributes']['version']}")
PY
