#!/usr/bin/env python3
"""Tải IPA lên App Store Connect bằng Individual API Key (buildUploads API).

Khóa cá nhân không dùng Issuer ID: JWT payload dùng {"sub": "user"}.
Script chỉ dùng thư viện chuẩn + PyJWT/cryptography (workflow cài trong venv).
Không in token hay nội dung khóa ra log.

Cách dùng:
  upload_testflight.py --ipa QuayTapHoa.ipa --key AuthKey.p8 \
      --key-id <KeyID> --app-id 6849853302 \
      --bundle-id com.tuanid.quaytaphoa.app --version 0.1.0
"""
import argparse
import json
import pathlib
import sys
import time
import urllib.error
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com"


def make_token(key_pem: str, key_id: str) -> str:
    now = int(time.time())
    return jwt.encode(
        {"sub": "user", "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
        key_pem,
        algorithm="ES256",
        headers={"kid": key_id},
    )


def api(token: str, method: str, path: str, body=None):
    req = urllib.request.Request(
        API + path,
        method=method,
        headers={"Authorization": "Bearer " + token, "Content-Type": "application/json"},
        data=json.dumps(body).encode() if body is not None else None,
    )
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return r.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")[:600]
        raise SystemExit(f"App Store Connect API {method} {path} -> {e.code}: {detail}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ipa", required=True)
    ap.add_argument("--key", required=True, help="File .p8 của Individual API Key")
    ap.add_argument("--key-id", required=True)
    ap.add_argument("--app-id", required=True)
    ap.add_argument("--bundle-id", required=True)
    ap.add_argument("--version", required=True, help="MARKETING_VERSION của build")
    args = ap.parse_args()

    ipa = pathlib.Path(args.ipa)
    if not ipa.is_file():
        raise SystemExit(f"Không thấy file IPA: {ipa}")
    data = ipa.read_bytes()
    token = make_token(pathlib.Path(args.key).read_text(), args.key_id)

    # 1. Tạo buildUpload.
    _, created = api(
        token,
        "POST",
        "/v1/buildUploads",
        {
            "data": {
                "type": "buildUploads",
                "attributes": {"version": args.version, "bundleId": args.bundle_id},
                "relationships": {
                    "app": {"data": {"type": "apps", "id": args.app_id}}
                },
            }
        },
    )
    upload_id = created["data"]["id"]
    operations = created["data"]["attributes"]["uploadOperations"]
    print(f"Đã tạo buildUpload {upload_id}: {len(operations)} phần, IPA {len(data)} byte")

    # 2. Tải từng phần theo uploadOperations của Apple.
    for i, op in enumerate(operations, 1):
        offset, length = op["offset"], op["length"]
        chunk = data[offset : offset + length]
        headers = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
        req = urllib.request.Request(op["url"], method=op["method"], headers=headers, data=chunk)
        try:
            with urllib.request.urlopen(req, timeout=300) as r:
                if r.status not in (200, 201, 204):
                    raise SystemExit(f"Phần {i}/{len(operations)}: HTTP {r.status}")
        except urllib.error.HTTPError as e:
            raise SystemExit(f"Phần {i}/{len(operations)}: HTTP {e.code}")
        print(f"Đã tải phần {i}/{len(operations)} ({length} byte)")

    # 3. Xác nhận hoàn tất tải lên.
    api(
        token,
        "PATCH",
        f"/v1/buildUploads/{upload_id}",
        {"data": {"type": "buildUploads", "id": upload_id, "attributes": {"uploaded": True}}},
    )
    print(f"Upload hoàn tất. buildUpload: {upload_id}")
    print("Apple sẽ xử lý build; kiểm tra trạng thái ở App Store Connect -> TestFlight.")


if __name__ == "__main__":
    main()
