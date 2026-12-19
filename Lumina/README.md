<p align="center">
  <img src="Resources/Icons/AppIcon-256.png" width="128" height="128" alt="Icon Lumina">
</p>

<h1 align="center">Lumina</h1>

<p align="center">App menu bar cho macOS: nhận diện màn hình, chỉnh độ sáng và độ phân giải cho từng màn.</p>

## Tính năng

- **Nhận diện màn hình** đang cắm (tên, hãng, kích thước), tự cập nhật khi cắm/rút hay đổi chế độ.
- **Độ sáng**: màn tích hợp qua DisplayServices; màn ngoài qua **DDC/CI phần cứng** (vd Kuycon P27G); màn không có DDC thì làm tối bằng gamma.
  - **Một thanh gộp như BetterDisplay** (cùng số đo với BetterDisplay 5.2.1): màn DDC — nửa dưới thanh (0–50%) đèn nền đứng ở 0 và làm tối thêm bằng bảng gamma, nửa trên (50–100%) chỉnh đèn nền; màn Apple — 25% dưới là làm tối thêm (đèn nền giữ 0,01), 25–100% chỉnh đèn nền. Nên tối được hơn mức đèn nền thấp nhất, tới đen hẳn. Thẻ màn ghi "Tối thêm" khi đang ở đoạn này.
  - **Phím độ sáng F1/F2 chỉnh màn dưới con trỏ chuột** (như "Screen with the mouse pointer" của BetterDisplay): event tap bắt phím hệ thống, lấy vị trí chuột lúc bấm để chọn màn, kể cả màn ngoài qua DDC. Mỗi lần 1 ô (16 ô); Shift + Option: ¼ ô; Option / Command + F1 vẫn để macOS (mở Cài đặt Màn hình / phản chiếu). Bảng độ sáng kiểu tai thỏ (như BetterDisplay + Alcove): dải đen nối liền tai thỏ, luôn ở màn chính có tai thỏ kể cả khi chỉnh màn phụ, chỉ có icon (mặt trời: màn tích hợp, màn hình: màn ngoài), chữ "Display" và thanh độ sáng. MacBook Pro OLED có đảo camera: viên thuốc ôm quanh đảo như Dynamic Island; không màn nào có phần khoét: viên thuốc nổi kiểu Dynamic Island giữa mép trên màn chính (xem trước: `LUMINA_FAKE_CUTOUT=island|none`). Khi mở Lumina mà phím chưa có quyền, Lumina hỏi một lần cho mỗi bản cài, kèm banner "Cấp quyền" trong popover. Đang đồng bộ thì phím chỉnh màn chuẩn để mọi màn cùng đi. Cần quyền Trợ năng — macOS 27: "System & App Protection Override" › Lumina › "Override System Protections" (quyền hẹp "Choose Apps" không tạo được event tap). Bản ký ad-hoc bị macOS coi là app mới sau mỗi lần build nên phải bật lại; chạy `scripts/make-signing-identity.sh` một lần để tạo chứng chỉ ký riêng trên máy, sau đó `scripts/bundle.sh --install` ký bản cài bằng nó (macOS hỏi mật khẩu keychain, bấm "Allow") và quyền được giữ qua các lần cập nhật. macOS tắt tap giữa chừng thì Lumina tự bật lại / tạo lại.
  - **Tăng sáng vượt 100%** trên màn XDR/HDR (như "Brightness Upscaling" của BetterDisplay; bật riêng từng màn trong cửa sổ): một ô Metal EDR 1×1 điểm bật chế độ EDR, rồi bảng gamma nhân nội dung lên trên 1. Thanh độ sáng có thêm đoạn trên 100%, nối tiếp cùng độ dốc; MacBook Pro XDR tới 1000 nit (×1,67 so với 600 nit — đọc `user-accessible-max-nits` của `backlight` / `backlight-override` trong IORegistry). Phím độ sáng có thêm nấc dừng ở đúng 100%.
  - **Nhớ làm tối / tăng sáng qua lần mở app** (như "Restore combined brightness and software adjustments"): chỉ áp lại khi đèn nền vẫn ở đáy (làm tối) hoặc đỉnh (tăng sáng) — macOS đã đổi độ sáng thì độ sáng đó thắng; không khôi phục đen hẳn.
  - Lệnh DDC dạng mức (độ sáng, tương phản, độ lợi màu) được đọc lại sau khi ghi và gửi lại nếu màn bỏ qua (đã gặp trên Kuycon P27G). Một lần đọc DDC lỗi tạm không còn làm mất kênh DDC của màn.
  - Đừng chạy cùng BetterDisplay: khi Lumina đổi độ sáng, BetterDisplay có thể đồng bộ nhóm và áp độ sáng, lớp làm tối của nó lên màn kia rồi giữ lại.
- **Độ phân giải**: thanh trượt các mức cùng loại và cùng tỉ lệ + danh sách mọi chế độ; **công tắc HiDPI** (giữ kích thước nếu có); **chọn tỉ lệ** theo những gì màn hỗ trợ (5:4, 4:3, 16:10, 16:9, 21:9, 32:9…; "Gốc" là tỉ lệ tấm nền, vd MacBook có dải tai thỏ). Mọi thay đổi **tự hoàn tác sau 15 giây** nếu không bấm "Giữ"; hoàn tác trả cả vị trí các màn (đổi kích thước làm macOS dời màn bên cạnh và không dời lại — vd 4:3 rồi về 16:9 lệch 4 điểm).
- **HDR** — công tắc "Dải động cao" cho màn ngoài hỗ trợ HDR (như trong Cài đặt hệ thống › Màn hình), ở đầu thẻ màn cả popover và cửa sổ.
- **Màu cho tương xứng với Mac** (cửa sổ, màn ngoài): hồ sơ màu **Display P3** (cùng gam màu với màn Mac) và **điểm trắng R/G/B qua DDC** để chỉnh bằng mắt cho trắng giống Mac (D65), có nút Khôi phục về giá trị gốc. macOS chỉ có "chế độ màu" (preset tham chiếu) cho màn Apple; màn hãng khác chỉ có HDR + hồ sơ màu.
- Popover **Liquid Glass** (macOS 26+), neo đúng dưới icon kể cả khi đổi độ phân giải hay đổi màn chính; accordion; không cuộn giao diện chính — phần nào không đủ chỗ (danh sách chế độ, danh sách công cụ) thì tự co và cuộn bên trong.
- **Công cụ** — một mục thu gọn, bấm là sổ ra danh sách (cao có giới hạn, dài hơn thì cuộn bên trong). Công cụ có phần riêng (Sắp xếp, Xoay) mở thành trang thay chỗ danh sách, có nút quay lại. Công cụ nào đang có hiệu lực thì hiện icon phát sáng ở tiêu đề mục; bấm icon đó là tắt, không cần mở mục.
  - **Ngăn ngủ** — giữ màn hình và máy không tự ngủ khi để yên (IOPM assertion, tự gỡ khi tắt hoặc thoát app).
  - **Đồng bộ độ sáng** — các màn khác sáng bằng số nit (ước lượng) của màn tích hợp, bám theo cả phím độ sáng và chế độ tự chỉnh theo ánh sáng phòng. Mỗi màn có đường quy đổi riêng: MacBook Pro XDR ~1–600 nit theo cảm nhận (số đo: tối đa 540–646, tối thiểu 1,2 nit; 1000 nit chỉ khi môi trường sáng và bật tự chỉnh độ sáng — lúc đó Lumina không biết macOS đẩy thêm bao nhiêu), Kuycon P27G ~50–500 nit tuyến tính qua DDC (500 nit theo thông số bán lẻ). Màn chuẩn tối hơn đèn nền thấp nhất của màn kia thì màn kia làm tối thêm bằng phần mềm nên vẫn theo kịp (không còn "tối nhất"). Chỉnh nit tối đa/tối thiểu trong cửa sổ; khi đang đồng bộ, kéo thanh của màn phụ cho khớp mắt thì Lumina nhớ mức bù đó.
  - **Sắp xếp màn hình** — bản đồ thu nhỏ, kéo-thả một màn (tự hít vào cạnh màn bên cạnh, không chồng) và **chọn màn chính** (menu bar, Dock).
  - **Phản chiếu màn hình** — bật: mọi màn hiện giống màn chính; tắt: mở rộng (extend), mỗi màn một desktop.
  - **Tắt màn tích hợp** — tắt hẳn màn MacBook như khi gập máy, chỉ dùng màn ngoài (SkyLight `SLSConfigureDisplayEnabled`, hiệu lực tới khi đăng xuất). Không đếm ngược tự hoàn tác (màn còn lại vẫn dùng bình thường); bật lại bằng công tắc hoặc icon phát sáng. Ngủ dậy mà macOS tự bật lại màn tích hợp thì Lumina tắt lại (như tuỳ chọn "Disconnect reconnected displays upon wake" của BetterDisplay). Rút màn ngoài hoặc thoát Lumina thì màn tích hợp tự sáng lại. Cứu bằng dòng lệnh: `Lumina enable 1`.
  - **Xoay màn hình** — 0°/90°/180°/270° cho từng màn (MonitorPanel, private); cũng tự hoàn tác sau 15 giây.
- **Cửa sổ Lumina** — bấm Lumina.app trong Applications (hoặc nút cửa sổ trên popover) để mở cửa sổ tuỳ chỉnh đầy đủ kiểu Cài đặt hệ thống (Form grouped gốc của macOS): từng màn (số liệu, độ sáng, độ phân giải, bố cục, HDR và màu, độ sáng thật), công cụ, cài đặt chung. Cửa sổ và popover **dùng chung một trạng thái** nên đổi ở đâu cũng hiện ngay ở chỗ kia. Khi cửa sổ mở app hiện ở Dock; đóng cửa sổ thì trở lại chạy nền.
- Không hiện ở Dock khi chạy nền, **mở cùng máy** (mở cùng máy thì chỉ chạy nền, không bật cửa sổ).
- CLI: `Lumina list | get-brightness | set-brightness | set-resolution | arrange | login-item | vcp`.

## Icon

| Icon app | Icon menu bar |
|---|---|
| <img src="Resources/Icons/AppIcon-128.png" width="96" alt="Icon app"> <img src="Resources/Icons/AppIcon-64.png" width="48" alt=""> <img src="Resources/Icons/AppIcon-32.png" width="24" alt=""> <img src="Resources/Icons/AppIcon-16.png" width="16" alt=""> | <img src="Resources/Icons/MenuBarIcon@4x.png" width="36" alt="Icon menu bar"> <img src="Resources/Icons/MenuBarIcon@2x.png" width="18" alt=""> |

Khối kính ba cánh màu chuyển cyan → xanh → tím trên nền sáng pastel, lõi phát sáng trắng (kiểu icon macOS 26/27).

- `scripts/make-icon.swift` — nguồn của icon: vẽ bằng CoreGraphics + CoreImage (lớp kính, ánh phản chiếu, quầng sáng, bóng đổ), xuất `Resources/AppIcon.icns` và PNG các cỡ.
- `Resources/AppIcon.icns` — icon đóng vào app (đã commit sẵn, build không cần sinh lại).
- `Resources/Icons/` — PNG các cỡ để xem. Icon menu bar vẽ bằng code trong `MenuBarIcon.draw()` (app) và `glyph()` (script), cùng hàm hình học `trefoil`.

Đổi icon: sửa `scripts/make-icon.swift`, rồi

```bash
swift scripts/make-icon.swift
```

## Build

**Yêu cầu** (đã build và chạy với đúng cấu hình này):

| | |
|---|---|
| Máy | Apple Silicon (arm64) |
| macOS | 27.2 (chạy được từ macOS 14; Liquid Glass cần macOS 26+) |
| Công cụ | Command Line Tools với Swift 6.4.2, SDK macOS 27.2 — **không cần Xcode** |
| Phụ thuộc ngoài | không có |

Build và đóng gói `build/Lumina.app` (ký ad-hoc):

```bash
scripts/bundle.sh
```

Build, cài vào `/Applications` (thay bản cũ) rồi mở:

```bash
scripts/bundle.sh --install && open /Applications/Lumina.app
```

Chạy test logic (83 test):

```bash
scripts/test.sh
```

Kiểm tra trên máy thật (cần một màn ngoài; mọi thay đổi được trả lại như cũ khi xong):

```bash
build/Lumina.app/Contents/MacOS/Lumina --tools-test    # bấm thật vào mục Công cụ, xoay, HiDPI, tỉ lệ, màn chính, phản chiếu
build/Lumina.app/Contents/MacOS/Lumina --icon-test     # bấm icon menu bar: mở ↔ đóng, không nháy mở lại
build/Lumina.app/Contents/MacOS/Lumina --window-test   # cửa sổ ↔ popover đồng bộ
build/Lumina.app/Contents/MacOS/Lumina --builtin-off-test   # tắt màn tích hợp: vẫn tắt khi popover đóng, bật lại bằng icon và từ cửa sổ, giả lập ngủ dậy
build/Lumina.app/Contents/MacOS/Lumina --fit-test      # popover vừa màn tích hợp khi mở hết
build/Lumina.app/Contents/MacOS/Lumina --sync-test     # đồng bộ độ sáng, đọc ngược DDC của màn ngoài, làm tối thêm dưới đèn nền
build/Lumina.app/Contents/MacOS/Lumina --keys-test     # phím độ sáng theo màn dưới con trỏ (sự kiện phím giả), bước 1 ô / ¼ ô, OSD, bảng gamma
build/Lumina.app/Contents/MacOS/Lumina --boost-test    # tăng sáng vượt 100% (đèn nền thật, khoảng EDR, nấc dừng 100%), nhớ mức gamma khi mở lại app
build/Lumina.app/Contents/MacOS/Lumina --color-test    # HDR (popover ↔ cửa sổ), điểm trắng qua DDC, Display P3
build/Lumina.app/Contents/MacOS/Lumina --profile       # đo bộ nhớ khi mở/đóng popover và cửa sổ nhiều lần (PROFILE_WINDOWS, PROFILE_IDLE)
build/Lumina.app/Contents/MacOS/Lumina --main-trace [--builtin]   # đổi màn chính qua lại khi popover mở, kiểm tra popover vẫn neo dưới icon
build/Lumina.app/Contents/MacOS/Lumina vcp <id> <mã hex> [giá trị]   # đọc/ghi một mã DDC/CI
```

### Lưu ý khi build bằng Command Line Tools

- Trên SDK macOS 27, `@State` của SwiftUI là macro mà plugin chỉ có trong Xcode, nên code dùng alias `@ViewState` (`Sources/Lumina/UI/ViewState.swift`). Đừng đổi lại thành `@State`.
- Chạy test bằng `scripts/test.sh`, không dùng `swift test` trần: với Command Line Tools, SwiftPM không tự nạp plugin macro của swift-testing (nằm trong `host/plugins/testing/`), nên `swift test` có lúc báo `plugin for module 'TestingMacros' not found`. Script chỉ thẳng đường dẫn plugin cho trình biên dịch.
- App ký ad-hoc (`codesign -s -`): chạy được trên máy build. Sang máy khác macOS sẽ chặn vì không có chữ ký Apple.
- Private API (DisplayServices, IOAVService) được nạp bằng `dlsym`; thiếu hàm nào thì tính năng đó tự ẩn, app không crash.

## Cấu trúc

```
Sources/LuminaCore/   logic thuần, có test: chế độ hiển thị, gói DDC, ghép DDC theo EDID, vị trí popover, tự hoàn tác, hít cạnh khi sắp xếp màn, thanh độ sáng gộp, phím độ sáng, tăng sáng vượt 100%, nhớ mức gamma, trả vị trí màn khi hoàn tác
Sources/Lumina/       app: System/ (CoreGraphics, DDC, độ sáng, login item), UI/ (popover, thẻ màn hình), CLI
Tests/                swift-testing
Resources/            Info.plist, icon
scripts/              bundle.sh, sinh icon
docs/                 tài liệu thiết kế và kế hoạch
```

Thiết kế UI trên Claude Design: https://claude.ai/artifact/KUfGxci9hwnDPHiwVaCRtm
