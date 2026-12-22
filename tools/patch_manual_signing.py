#!/usr/bin/env python3
"""Gán ký thủ công (Manual) cho cấu hình Release của hai target trong pbxproj.

Dùng trong CI TestFlight: project.yml giữ ký tự động cho máy phát triển,
workflow chạy script này sau xcodegen để chuyển Archive/Export sang ký thủ
công bằng chứng chỉ phân phối + provisioning profile cài sẵn trên runner.

Cách dùng:
  patch_manual_signing.py --project QuayTapHoa.xcodeproj \
      --app-profile "Ten profile app" --widget-profile "Ten profile widget" \
      --team 599L37744U
"""
import argparse
import pathlib
import re
import sys


def find_target_config_list(text: str, target_name: str) -> str:
    """Trả về ID của XCConfigurationList thuộc target có tên cho trước."""
    # PBXNativeTarget block: <ID> /* <name> */ = { isa = PBXNativeTarget; ... buildConfigurationList = <ID> /* ... */;
    pattern = re.compile(
        r"([0-9A-F]{24}) /\* " + re.escape(target_name) + r" \*/ = \{\s*isa = PBXNativeTarget;(.*?)\n\t\t\};",
        re.S,
    )
    m = pattern.search(text)
    if not m:
        raise SystemExit(f"Không tìm thấy target {target_name} trong pbxproj")
    lst = re.search(r"buildConfigurationList = ([0-9A-F]{24})", m.group(2))
    if not lst:
        raise SystemExit(f"Target {target_name} không có buildConfigurationList")
    return lst.group(1)


def config_ids_in_list(text: str, list_id: str) -> list:
    pattern = re.compile(
        re.escape(list_id) + r" /\* Build configuration list for PBXNativeTarget \"[^\"]+\" \*/ = \{\s*isa = XCConfigurationList;\s*buildConfigurations = \((.*?)\);",
        re.S,
    )
    m = pattern.search(text)
    if not m:
        raise SystemExit(f"Không tìm thấy XCConfigurationList {list_id}")
    return re.findall(r"([0-9A-F]{24}) /\* (\w+) \*/", m.group(1))


def set_build_setting(block: str, key: str, value: str) -> str:
    """Đặt một build setting trong khối buildSettings của một XCBuildConfiguration."""
    bs = re.search(r"(buildSettings = \{)(.*?)(\n\t\t\t\};)", block, re.S)
    if not bs:
        raise SystemExit("Khối XCBuildConfiguration không có buildSettings")
    inner = bs.group(2)
    line = f'\n\t\t\t\t{key} = "{value}";'
    existing = re.search(r"\n\t\t\t\t" + re.escape(key) + r" = [^;]+;", inner)
    if existing:
        inner = inner[: existing.start()] + line + inner[existing.end():]
    else:
        inner = inner + line
    return block[: bs.start(2)] + inner + block[bs.end(2):]


def patch_config(text: str, config_id: str, settings: dict) -> str:
    pattern = re.compile(
        re.escape(config_id) + r" /\* \w+ \*/ = \{\s*isa = XCBuildConfiguration;.*?\n\t\t\};",
        re.S,
    )
    m = pattern.search(text)
    if not m:
        raise SystemExit(f"Không tìm thấy XCBuildConfiguration {config_id}")
    block = m.group(0)
    for key, value in settings.items():
        block = set_build_setting(block, key, value)
    return text[: m.start()] + block + text[m.end():]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--project", required=True, help="Đường dẫn .xcodeproj")
    ap.add_argument("--app-profile", required=True)
    ap.add_argument("--widget-profile", required=True)
    ap.add_argument("--team", required=True)
    args = ap.parse_args()

    pbxproj = pathlib.Path(args.project) / "project.pbxproj"
    text = pbxproj.read_text()

    targets = {
        "QuayTapHoa": args.app_profile,
        "QuayTapHoaWidget": args.widget_profile,
    }
    for target_name, profile in targets.items():
        list_id = find_target_config_list(text, target_name)
        for config_id, config_name in config_ids_in_list(text, list_id):
            if config_name != "Release":
                continue
            text = patch_config(
                text,
                config_id,
                {
                    "CODE_SIGN_STYLE": "Manual",
                    "CODE_SIGN_IDENTITY": "Apple Distribution",
                    "PROVISIONING_PROFILE_SPECIFIER": profile,
                    "DEVELOPMENT_TEAM": args.team,
                },
            )
            print(f"Đã gán ký thủ công: {target_name} [{config_name}] -> profile \"{profile}\"")

    # Tự kiểm tra: cả hai profile phải xuất hiện đúng một lần ở cấu hình Release.
    for profile in targets.values():
        count = text.count(f'PROVISIONING_PROFILE_SPECIFIER = "{profile}"')
        if count != 1:
            raise SystemExit(f"Kiểm tra thất bại: profile \"{profile}\" xuất hiện {count} lần (cần đúng 1)")

    pbxproj.write_text(text)
    print("patch_manual_signing: OK")


if __name__ == "__main__":
    main()
