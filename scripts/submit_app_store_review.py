#!/usr/bin/env python3
"""Submit the existing iOS version 1.0.1 build 2 for App Review."""

import base64
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = "https://api.appstoreconnect.apple.com"
BUNDLE = "com.cabouezzi.BeeKeeper"
VERSION = "1.0.1"
BUILD = "2"


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def jwt():
    names = ("APP_STORE_CONNECT_PRIVATE_KEY", "APP_STORE_CONNECT_KEY_ID", "APP_STORE_CONNECT_ISSUER_ID")
    if any(not os.environ.get(name) for name in names):
        raise RuntimeError("Missing App Store Connect credentials in the App Store Connect environment.")
    header = {"alg": "ES256", "kid": os.environ[names[1]], "typ": "JWT"}
    claims = {"iss": os.environ[names[2]], "iat": int(time.time()), "exp": int(time.time()) + 1200, "aud": "appstoreconnect-v1"}
    payload = ".".join(b64(json.dumps(part, separators=(",", ":")).encode()) for part in (header, claims))
    # OpenSSL returns DER; JWT requires fixed-width r and s integers.
    key = os.environ[names[0]].replace("\\n", "\n").encode()
    import tempfile
    with tempfile.TemporaryDirectory() as directory:
        path = os.path.join(directory, "key.p8")
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "wb") as file:
            file.write(key)
        result = subprocess.run(["openssl", "dgst", "-sha256", "-sign", path], input=payload.encode(), capture_output=True)
    if result.returncode:
        has_header = b"-----BEGIN PRIVATE KEY-----" in key
        has_footer = b"-----END PRIVATE KEY-----" in key
        has_lines = b"\n" in key
        raise RuntimeError(
            f"Could not sign the App Store Connect token (PEM header present: {has_header}, "
            f"PEM footer present: {has_footer}, line breaks present: {has_lines})."
        )
    der = result.stdout
    if len(der) < 8 or der[0] != 0x30 or der[1] != len(der) - 2 or der[2] != 2:
        raise RuntimeError("Unexpected signature format.")
    n = der[3]
    r = der[4:4 + n]
    pos = 4 + n
    if pos + 2 > len(der) or der[pos] != 2 or pos + 2 + der[pos + 1] != len(der):
        raise RuntimeError("Unexpected signature format.")
    s = der[pos + 2:]
    try:
        signature = int.from_bytes(r, "big").to_bytes(32, "big") + int.from_bytes(s, "big").to_bytes(32, "big")
    except OverflowError as exc:
        raise RuntimeError("Unexpected signature size.") from exc
    return payload + "." + b64(signature)


class API:
    def __init__(self):
        self.token = jwt()

    def request(self, path, method="GET", body=None, params=None):
        url = BASE + path
        if params:
            url += "?" + urllib.parse.urlencode(params)
        data = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(url, data=data, method=method, headers={"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                return json.load(response) if response.status != 204 else {}
        except urllib.error.HTTPError as exc:
            # Report Apple error codes only; response details can contain private metadata.
            try:
                errors = json.load(exc).get("errors", [])
                codes = ", ".join(str(e.get("code", "UNKNOWN")) for e in errors)
            except (ValueError, TypeError):
                codes = "UNKNOWN"
            raise RuntimeError(f"App Store Connect returned HTTP {exc.code} during {method} ({codes}). Resolve the issue in App Store Connect and retry.") from None
        except urllib.error.URLError:
            raise RuntimeError("Could not reach App Store Connect.") from None

    def collection(self, path, params=None):
        rows = []
        while path:
            result = self.request(path, params=params)
            rows.extend(result["data"])
            next_url = result.get("links", {}).get("next")
            if next_url and not next_url.startswith(BASE + "/"):
                raise RuntimeError("Unexpected pagination URL.")
            path = next_url[len(BASE):] if next_url else None
            params = None
        return rows


def one(rows, description):
    if len(rows) != 1:
        raise RuntimeError(f"Expected one {description}; found {len(rows)}.")
    return rows[0]


def ref(kind, identifier):
    return {"data": {"type": kind, "id": identifier}}


def complete_required_declarations(api, app_id, build_id):
    build = api.request(f"/v1/builds/{build_id}", params={"fields[builds]": "usesNonExemptEncryption"})["data"]
    if build.get("type") != "builds" or build.get("id") != build_id:
        raise RuntimeError("Unexpected build response from App Store Connect.")
    build_attributes = build.get("attributes", {})
    if "usesNonExemptEncryption" not in build_attributes:
        raise RuntimeError("The build encryption answer was not returned. Check App Store Connect.")
    encryption = build_attributes["usesNonExemptEncryption"]
    if encryption is not None and encryption is not False:
        raise RuntimeError("The build encryption answer conflicts with the release audit. Check App Store Connect.")

    infos = api.collection(f"/v1/apps/{app_id}/appInfos")
    editable = [info for info in infos if info.get("attributes", {}).get("state") in {"PREPARE_FOR_SUBMISSION", "READY_FOR_REVIEW"}]
    info = one(editable, "editable app info")
    declaration = api.request(f"/v1/appInfos/{info['id']}/ageRatingDeclaration", params={"fields[ageRatingDeclarations]": "sharedLocation,datingAndRelationships"})["data"]
    if not isinstance(declaration, dict) or declaration.get("type") != "ageRatingDeclarations" or not declaration.get("id"):
        raise RuntimeError("The editable app info has no age rating declaration. Check App Store Connect.")
    attributes = declaration.get("attributes", {})
    missing = {}
    for field in ("sharedLocation", "datingAndRelationships"):
        if field not in attributes:
            raise RuntimeError(f"The age rating answer {field} was not returned. Check App Store Connect.")
        if attributes[field] is None:
            missing[field] = False
        elif attributes[field] is not False:
            raise RuntimeError(f"The age rating answer {field} conflicts with the release audit. Check App Store Connect.")

    if encryption is None:
        api.request(f"/v1/builds/{build_id}", "PATCH", {"data": {"type": "builds", "id": build_id, "attributes": {"usesNonExemptEncryption": False}}})
        print("Completed the build encryption answer.")
    if missing:
        declaration_id = declaration["id"]
        api.request(f"/v1/ageRatingDeclarations/{declaration_id}", "PATCH", {"data": {"type": "ageRatingDeclarations", "id": declaration_id, "attributes": missing}})
        print("Completed the missing age rating answers.")


def main():
    api = API()
    app = one(api.collection("/v1/apps", {"filter[bundleId]": BUNDLE}), "matching app")
    app_id = app["id"]
    versions = api.collection(f"/v1/apps/{app_id}/appStoreVersions", {"filter[platform]": "IOS", "filter[versionString]": VERSION})
    if len(versions) > 1:
        raise RuntimeError("Multiple matching iOS versions require attention in App Store Connect.")
    build = one(api.collection("/v1/builds", {"filter[app]": app_id, "filter[version]": BUILD, "filter[preReleaseVersion.version]": VERSION, "filter[preReleaseVersion.platform]": "IOS"}), "iOS build 1.0.1 (2)")
    if build.get("attributes", {}).get("processingState") != "VALID" or build.get("attributes", {}).get("expired") is not False:
        raise RuntimeError("The target build is not valid and unexpired.")
    if versions:
        version = versions[0]
    else:
        version = api.request("/v1/appStoreVersions", "POST", {"data": {"type": "appStoreVersions", "attributes": {"platform": "IOS", "versionString": VERSION, "releaseType": "AFTER_APPROVAL"}, "relationships": {"app": ref("apps", app_id)}}})["data"]
        print(f"Created iOS version {VERSION} for release after approval.")
    version_id = version["id"]
    state = version.get("attributes", {}).get("appVersionState")
    linked = api.request(f"/v1/appStoreVersions/{version_id}/relationships/build").get("data")
    if state in {"WAITING_FOR_REVIEW", "IN_REVIEW", "PENDING_DEVELOPER_RELEASE", "PENDING_APPLE_RELEASE", "PROCESSING_FOR_DISTRIBUTION", "READY_FOR_DISTRIBUTION"}:
        if not linked or linked["id"] != build["id"]:
            raise RuntimeError("The version is already submitted with a different build.")
        print(f"Version {VERSION} build {BUILD} is already in state {state}.")
        return
    if state not in {"PREPARE_FOR_SUBMISSION", "READY_FOR_REVIEW"}:
        raise RuntimeError(f"Version state {state!r} requires attention in App Store Connect.")
    if linked and linked["id"] != build["id"]:
        raise RuntimeError("A different build is already selected. Resolve it in App Store Connect.")
    submissions = api.collection("/v1/reviewSubmissions", {"filter[app]": app_id, "filter[platform]": "IOS"})
    active = [s for s in submissions if s.get("attributes", {}).get("state") not in {"COMPLETE"}]
    if len(active) > 1:
        raise RuntimeError("Multiple active review submissions require attention in App Store Connect.")
    if active and active[0].get("attributes", {}).get("state") != "READY_FOR_REVIEW":
        raise RuntimeError("An existing review submission is not ready for changes.")
    submission = active[0] if active else None
    items = api.collection(f"/v1/reviewSubmissions/{submission['id']}/items", {"include": "appStoreVersion"}) if submission else []
    for item in items:
        target = item.get("relationships", {}).get("appStoreVersion", {}).get("data")
        if not target or target.get("id") != version_id:
            raise RuntimeError("The existing review submission contains other items. Submit it manually.")
        if item.get("attributes", {}).get("state") != "READY_FOR_REVIEW":
            raise RuntimeError("The existing review item is not ready for review. Resolve it manually.")
    if len(items) > 1:
        raise RuntimeError("The review submission has duplicate items. Resolve it manually.")
    complete_required_declarations(api, app_id, build["id"])
    if not linked:
        api.request(f"/v1/appStoreVersions/{version_id}/relationships/build", "PATCH", ref("builds", build["id"]))
        print("Selected the existing build.")
    localizations = api.collection(f"/v1/appStoreVersions/{version_id}/appStoreVersionLocalizations")
    english = one([item for item in localizations if item.get("attributes", {}).get("locale") == "en-US"], "English (U.S.) localization")
    attributes = english.get("attributes", {})
    if "whatsNew" not in attributes:
        raise RuntimeError("English release notes were not returned. Check App Store Connect.")
    if not attributes["whatsNew"]:
        localization_id = english["id"]
        api.request(f"/v1/appStoreVersionLocalizations/{localization_id}", "PATCH", {
            "data": {
                "type": "appStoreVersionLocalizations",
                "id": localization_id,
                "attributes": {"whatsNew": "Explore a refreshed shop, updated apiary controls, and improved bee and settings panels."}
            }
        })
        print("Added English release notes.")
    if not submission:
        print("Creating a review submission.", flush=True)
        submission = api.request("/v1/reviewSubmissions", "POST", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"}, "relationships": {"app": ref("apps", app_id)}}})["data"]
    submission_id = submission["id"]
    if not items:
        print("Adding the app version to review.", flush=True)
        api.request("/v1/reviewSubmissionItems", "POST", {"data": {"type": "reviewSubmissionItems", "relationships": {"reviewSubmission": ref("reviewSubmissions", submission_id), "appStoreVersion": ref("appStoreVersions", version_id)}}})
    print("Submitting for review.", flush=True)
    api.request(f"/v1/reviewSubmissions/{submission_id}", "PATCH", {"data": {"type": "reviewSubmissions", "id": submission_id, "attributes": {"submitted": True}}})
    print(f"Submitted version {VERSION} build {BUILD} for App Review.")


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, KeyError, ValueError, OSError) as error:
        print(f"Submission stopped: {error}", file=sys.stderr)
        sys.exit(1)
