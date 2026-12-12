# Quầy Tạp Hóa V7 — iOS

App tính tiền tại quầy dùng được khi mất Internet. Swift/SwiftUI, iOS 17+, GRDB/SQLite, AVFoundation, StoreKit 2, WidgetKit.

- Handoff: `QuayTapHoa-V7-2027-AI-Coder-Handoff.md` (file bàn giao)
- Figma: https://www.figma.com/design/m7KFWwIzvTyW3gRuvLOnbi/Quay-Tap-Hoa-V7-Product-Design
- Hợp đồng dùng chung (giống hệt repo Android): `docs/contracts/` — `domain-v1.md`, `lan-v1.md`, `qa-fixtures-v1.json`
- Màu chủ đạo (đã chốt): Aqua 2027 — primary `#075D56`, canvas `#F3F8F6`

## Mốc

- M0: khung S03/S05/S08/S09, theme sáng/tối, điều hướng compact/expanded, SQLite migration 1, fixture demo
- M1: bán offline một quầy (S01–S03, S05–S06, S08–S13)
- M2: công cụ cửa hàng · M3: ghép quầy + Pro · M4: in + widget
