#!/usr/bin/env python3
"""Kiểm tra tĩnh cho project XcodeGen (QuayTapHoa.xcodeproj không được track).

- project.yml: đủ 3 target (app/tests/widget), GRDB 7.x, bundle ID, Info.plist /
  entitlements / StoreKit config tồn tại, mọi thư mục nguồn khai báo đều tồn tại.
- Mọi file Swift nằm trong thư mục nguồn của một target; không có file Swift mồ côi.
- Tệp stub hợp nhất M0 (comment-only) không chứa code.
- Symbol chính (Money, AppDatabase, Shop, …) định nghĩa đúng một nơi.
- Fixture hợp nhất parse được, đủ scenario lõi + mở rộng, số lõi đúng;
  bản sao trong QuayTapHoaTests khớp bản hợp đồng.
- QuayTapHoa.xcodeproj không nằm trong git tracking.
"""
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
errors = []

SOURCE_ROOTS = ("QuayTapHoa", "QuayTapHoaWidget", "QuayTapHoaTests", "QuayTapHoaUITests", "Shared")

STUB_PATHS = [
    "QuayTapHoa/App/AppStore.swift",
    "QuayTapHoa/Data/AppDatabase.swift",
    "QuayTapHoa/Features/Cart/CartView.swift",
    "QuayTapHoa/Features/Cart/CheckoutSheet.swift",
    "QuayTapHoa/Features/Cart/DiscountSheet.swift",
    "QuayTapHoa/Features/Catalog/AddProductSheet.swift",
    "QuayTapHoa/Features/Catalog/CatalogView.swift",
    "QuayTapHoa/Features/Dashboard/DashboardView.swift",
    "QuayTapHoa/Features/Scan/ScanView.swift",
    "QuayTapHoaTests/MoneyTests.swift",
    "QuayTapHoaTests/StoreTests.swift",
]

KEY_SYMBOLS = ["Money", "AppDatabase", "Shop", "Product", "Order", "CartLine",
               "ThemePalette", "AppTheme", "AppStore", "CheckoutCalculator",
               "StoreRepository"]


def read(relpath):
    with open(os.path.join(ROOT, relpath), encoding="utf-8") as fh:
        return fh.read()


def disk_swift():
    found = []
    for dirpath, dirnames, files in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in (".git", "DerivedData", "build")]
        for name in files:
            if name.endswith(".swift"):
                found.append(os.path.relpath(os.path.join(dirpath, name), ROOT))
    return sorted(found)


# --- project.yml ---
yml = read("project.yml")
for needle in ("name: QuayTapHoa", "QuayTapHoaWidget", "QuayTapHoaTests",
               "com.tuanid.quaytaphoa.app", "com.tuanid.quaytaphoa.app.widget",
               "groue/GRDB.swift", 'from: "7.0.0"',
               "storeKitConfiguration: QuayTapHoa/Resources/QuayTapHoa.storekit",
               "type: app-extension", "embed: true"):
    if needle not in yml:
        errors.append(f"project.yml thiếu: {needle}")

declared_sources = re.findall(r"-\s+path:\s+(\S+)", yml)
for src in declared_sources:
    # Nguồn khai báo được là thư mục, hoặc tệp tài nguyên đóng gói riêng (buildPhase: resources).
    if not (os.path.isdir(os.path.join(ROOT, src)) or os.path.isfile(os.path.join(ROOT, src))):
        errors.append(f"project.yml khai báo nguồn không tồn tại: {src}")
for root in SOURCE_ROOTS:
    if root not in declared_sources:
        errors.append(f"project.yml chưa khai báo nguồn cho target: {root}")

for key in ("INFOPLIST_FILE", "CODE_SIGN_ENTITLEMENTS"):
    for relpath in re.findall(key + r":\s+(\S+)", yml):
        if not os.path.isfile(os.path.join(ROOT, relpath)):
            errors.append(f"project.yml {key} trỏ tới tệp không tồn tại: {relpath}")
if not os.path.isfile(os.path.join(ROOT, "QuayTapHoa/Resources/QuayTapHoa.storekit")):
    errors.append("Thiếu QuayTapHoa/Resources/QuayTapHoa.storekit")

# --- Swift files under declared sources; no orphans ---
swift_files = disk_swift()
for relpath in swift_files:
    if not any(relpath == root or relpath.startswith(root + "/") for root in SOURCE_ROOTS):
        errors.append(f"File Swift ngoài thư mục nguồn của target: {relpath}")

# --- No duplicate Swift basenames within one target (Swift compiler rejects) ---
for root in SOURCE_ROOTS:
    seen = {}
    for relpath in swift_files:
        if relpath.startswith(root + "/"):
            base = os.path.basename(relpath)
            if base in seen:
                errors.append(
                    f"Tên file Swift trùng trong target {root}: {base} "
                    f"({seen[base]} và {relpath})")
            seen[base] = relpath

# --- Stubs are comment-only ---
for relpath in STUB_PATHS:
    if not os.path.isfile(os.path.join(ROOT, relpath)):
        errors.append(f"Thiếu tệp stub hợp nhất: {relpath}")
        continue
    for lineno, line in enumerate(read(relpath).splitlines(), 1):
        stripped = line.strip()
        if stripped and not stripped.startswith("//"):
            errors.append(f"{relpath}:{lineno}: stub phải comment-only, gặp: {stripped[:60]}")

# --- Key symbols defined exactly once (non-stub files) ---
stub_set = set(STUB_PATHS)
definitions = {name: [] for name in KEY_SYMBOLS}
pattern = re.compile(r"^(?:public\s+)?(?:final\s+)?(?:struct|enum|class|actor)\s+(" +
                     "|".join(KEY_SYMBOLS) + r")\b", re.MULTILINE)
for relpath in swift_files:
    if relpath in stub_set:
        continue
    for match in pattern.finditer(read(relpath)):
        definitions[match.group(1)].append(relpath)
for name, places in definitions.items():
    if len(places) != 1:
        errors.append(f"Symbol {name} định nghĩa {len(places)} nơi (cần đúng 1): {places}")

# --- Swift brace balance (crude, catches truncated files) ---
for relpath in swift_files:
    text = read(relpath)
    if text.count("{") != text.count("}"):
        errors.append(f"{relpath}: ngoặc nhọn không cân bằng ({text.count('{')} vs {text.count('}')})")

# --- Fixture ---
fixture = json.loads(read("docs/contracts/qa-fixtures-v1.json"))
scenarios = {s["id"]: s for s in fixture["scenarios"]}
required = ["cart-total", "cash-exact-change", "cash-with-discount",
            "cash-insufficient-with-discount", "discount-bounds",
            "barcode-leading-zeros", "duplicate-barcode", "double-confirm",
            "checkout-transfer-confirmed", "price-snapshot",
            "cancel-excluded-from-revenue", "lan-replay-dedupe"]
for scenario_id in required:
    if scenario_id not in scenarios:
        errors.append(f"Fixture thiếu scenario {scenario_id}")
core_checks = [
    ("cart-total", "subtotalVnd", 57500),
    ("cash-exact-change", "changeVnd", 42500),
    ("cash-with-discount", "totalVnd", 55000),
    ("cash-insufficient-with-discount", "canSave", False),
    ("double-confirm", "ordersCreated", 1),
]
for scenario_id, key, want in core_checks:
    got = scenarios.get(scenario_id, {}).get("expected", {}).get(key)
    if got != want:
        errors.append(f"Fixture {scenario_id}.expected.{key} phải là {want}, gặp {got}")
for scenario in fixture["scenarios"]:
    if "expected" not in scenario and "cases" not in scenario:
        errors.append(f"Fixture scenario {scenario.get('id')} thiếu cả expected lẫn cases")
products = {p["barcode"]: p["priceVnd"] for p in fixture["products"]}
if products != {"000001": 4500, "000002": 10000, "000003": 15000}:
    errors.append(f"Fixture products sai: {products}")

test_fixture = json.loads(read("QuayTapHoaTests/Resources/qa-fixtures-v1.json"))
if test_fixture != fixture:
    errors.append("qa-fixtures-v1.json trong QuayTapHoaTests khác bản hợp đồng")

# --- xcodeproj must not be tracked ---
try:
    tracked = subprocess.run(["git", "-C", ROOT, "ls-files"], capture_output=True,
                             text=True, timeout=30)
    if tracked.returncode == 0:
        for line in tracked.stdout.splitlines():
            if line.startswith("QuayTapHoa.xcodeproj/"):
                errors.append(f"QuayTapHoa.xcodeproj không được track: {line}")
except Exception:
    pass  # git unavailable: skip, .gitignore still guards

if "QuayTapHoa.xcodeproj/" not in read(".gitignore"):
    errors.append(".gitignore thiếu QuayTapHoa.xcodeproj/")

if errors:
    print("KIỂM TRA TĨNH THẤT BẠI:")
    for error in errors:
        print(" -", error)
    sys.exit(1)

print(f"KIỂM TRA TĨNH ĐẠT: project.yml 3 target, {len(swift_files)} file Swift trong nguồn, "
      f"{len(STUB_PATHS)} stub comment-only, symbol chính duy nhất, fixture hợp nhất hợp lệ.")
