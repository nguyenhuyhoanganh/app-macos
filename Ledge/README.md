<p align="center">
  <img src="Resources/Icons/AppIcon-256.png" width="128" height="128" alt="Icon Ledge">
</p>

<h1 align="center">Ledge</h1>

<p align="center">Kệ kéo-thả cho macOS: tạm đặt file lên một khối kính nổi, rồi kéo đi đâu cũng được. Giao diện Liquid Glass, tiếng Việt và tiếng Anh.</p>

## Tính năng

### Mở kệ
- **Lắc chuột** trong lúc đang kéo file (độ nhạy 1–5), hoặc **giữ một phím bổ trợ** (⌘ / ⌃ / ⌥ / ⇧) khi kéo.
- **Thả file vào notch**: trong lúc kéo, notch sáng lên và nở ra khi rê file tới; thả vào là mở kệ ngay dưới notch. Tuỳ chọn hiện "notch ảo" ở mép trên các màn không có notch.
- Phím tắt toàn cục (đổi được): kệ mới **⌥⇧Space**, kệ từ clipboard **⌥⇧V**, mở lại kệ vừa đóng **⌥⇧Z**, thêm clipboard vào kệ gần nhất, chụp màn hình, đóng mọi kệ.
- **Danh sách app bỏ qua**: kéo từ các app này không bao giờ mở kệ.

### Kệ
- Kệ nổi trên mọi cửa sổ, không cướp focus; tuỳ chọn **chỉ hiện ở Space hiện tại**.
- **Gắn vào mép trái/phải**: thả kệ sát mép thì kệ gắn vào đó, trượt khuất chỉ chừa một dải, rê chuột hoặc kéo file tới thì trượt ra. Kệ **tự hít và căn hàng** với mép màn hình và các kệ khác khi di chuyển (giữ ⌘ để đặt tự do). Tuỳ chọn **kệ tự lùi sang bên sau lần thả đầu tiên**.
- **Tô màu** kệ (9 màu, hoặc mỗi kệ mới một màu tự động).
- Thả vào: file, thư mục, ảnh từ trình duyệt, link (`.webloc`), đoạn chữ (`.txt`). Kệ chỉ giữ tham chiếu, không sao chép file gốc.
- Kéo ra: cả chồng hoặc các mục đang chọn. Mục đã bị chuyển đi tự rời kệ; kệ trống tự đóng nếu không ghim. Tuỳ chọn **luôn sao chép khi kéo ra** và **đóng kệ sau bất kỳ lần kéo ra nào**.
- Kệ mở rộng: lưới/danh sách, sắp xếp, đổi tên kệ, Share. Chọn kiểu Finder: click, ⌘-click, **⇧-click chọn liền một dãy**.
- **Giữ kệ khi tắt app**: kệ đang mở được mở lại ở đúng chỗ lần sau. Danh sách kệ gần đây trên thanh menu.
- Bàn phím trên kệ: Space Quick Look, ⌫ bỏ mục, ⌘A, ⌘C, ⌘W, Esc; **giữ ⌥ để hiện các hành động vừa dùng** và bấm để chạy lại.

### Hành động (Instant Actions, menu chuột phải, phím tắt riêng trong kệ)
- **Chia sẻ**: AirDrop, Chép, Chép đường dẫn, Hiện trong Finder, Mail, Mở bằng… (danh sách app).
- **File**: Nén Zip, **Đổi tên** (một file, hoặc hàng loạt: thay chữ / thêm chữ / đánh số, có xem trước và báo trùng), Chuyển vào thư mục, Bỏ vào Thùng rác, **Thông tin** (cỡ, kích thước ảnh, số trang PDF, ngày tạo/sửa), Chép nội dung chữ (txt, rtf, docx, pdf…).
- **Ảnh**: đổi cỡ (cạnh dài hoặc %), đổi định dạng (JPEG/HEIC/PNG/TIFF), nén theo chất lượng, ảnh thành PDF, ghép dọc/ngang, xoá metadata (EXIF/GPS), đặt làm hình nền, **lấy chữ trong ảnh (OCR, có tiếng Việt)**, **chú thích & che** (che đen, làm mờ pixel, tô sáng, khung, mũi tên, chữ).
- **PDF**: gộp nhiều file, đặt mật khẩu.
- Chọn tối đa 5 ô Instant Actions và gán phím tắt cho từng hành động trong Settings › Hành động. File kết quả được lưu cạnh file gốc (hoặc thư mục tuỳ chọn) và đặt luôn lên kệ.

### Theo dõi
- **Thư mục**: file mới xuất hiện (tải về, xuất file…) tự lên kệ. Mỗi thư mục chọn được: gồm thư mục con, chỉ một số đuôi file, cùng một kệ hay mỗi file một kệ. Bỏ qua file đang tải dở (`.crdownload`, `.part`…).
- **Ảnh chụp màn hình**: tự nhận thư mục chụp của macOS, đưa ảnh mới lên kệ (một kệ chung hoặc mỗi lần một kệ), tuỳ chọn chép luôn vào clipboard.
- **Chụp màn hình** từ menu hoặc phím tắt: một vùng, một cửa sổ, cả màn hình, ra thẳng kệ.

### Tích hợp
- **URL scheme** `ledge://` (`new`, `clipboard`, `add?path=…&last=1`, `reopen`, `capture?mode=area`, `close-all`, `settings`) cho app Phím tắt (Shortcuts), Terminal, script.
- **Services menu**: chuột phải vào file/chữ › Dịch vụ › *Thêm vào Ledge* / *Thêm vào kệ Ledge gần nhất*.
- **Share Extension**: mục *Ledge* trong menu Chia sẻ của mọi app.
- **Widget** *Kệ gần đây* (nhỏ/vừa/lớn) và **Control** *Kệ Ledge mới* cho Control Center.
- **Alfred** workflow (File Action *Add to Ledge*, từ khoá `ledge`, `ledgeclip`, `ledgelast`) và **Raycast** script commands (kệ mới, kệ từ clipboard, thêm mục đang chọn trong Finder, mở lại kệ, chụp vùng). Cài từ Settings › Tích hợp.
- Thả file lên icon Ledge ở Dock (khi bật hiện ở Dock).

### App
- Settings kiểu System Settings: Chung, Mở kệ, Kệ, Hành động, Phím tắt, Theo dõi, Tích hợp, Dữ liệu.
- **Tiếng Việt / tiếng Anh** (theo hệ thống hoặc chọn trong Settings).
- **Dữ liệu**: xem dung lượng file tạm và xoá, xoá danh sách kệ gần đây, khôi phục cài đặt mặc định.
- Mở cùng máy, tuỳ chọn hiện ở Dock.

## Tối ưu khi chạy nền

Cùng cơ chế với Dropover (global monitor `leftMouseDragged` + `changeCount` của drag pasteboard, đã đối chiếu bằng REA trên binary Dropover), nhưng thu gọn:

- Lúc rảnh chỉ có **một** global monitor. Click thường không đánh thức app; monitor nhả chuột và `flagsChanged` chỉ gắn trong lúc đang kéo.
- Cú kéo không phải file (bôi chữ, kéo cửa sổ) chỉ dò drag pasteboard tối đa 16 lần / 64 pt rồi app ngừng nghe tới khi nhả chuột. Kéo từ app bị bỏ qua: không làm gì.
- Vùng notch chỉ tồn tại trong lúc kéo. Theo dõi thư mục dùng FSEvents (không thăm dò định kỳ), không có luật nào thì không chạy gì.
- Không có timer chạy nền. Ảnh thu nhỏ nằm trong `NSCache`, file tạm cũ hơn 7 ngày tự được dọn.

Đo trên cùng máy (MacBook, macOS 27.2), app rảnh, không mở kệ nào:

| | Ledge 0.2 | Dropover 5.4 |
|---|---|---|
| Bộ nhớ (footprint) | **13 MB** | 63 MB |
| Thread | **3** | 9 |
| CPU khi rảnh | 0% | 0% |
| Số lần đánh thức khi rảnh | 0 trong 30 giây (2 lần lúc mở app) | hơn 21.000, cộng dồn từ lúc mở |

## Icon

| Icon app | Icon thanh menu |
|---|---|
| <img src="Resources/Icons/AppIcon-128.png" width="96" alt="Icon app"> <img src="Resources/Icons/AppIcon-64.png" width="48" alt=""> <img src="Resources/Icons/AppIcon-32.png" width="24" alt=""> <img src="Resources/Icons/AppIcon-16.png" width="16" alt=""> | Hình vuông bo tròn viền liền, một cục vuông bo tròn ở góc trên bên trái; một màu (ảnh template), tự đổi theo thanh menu sáng/tối |

Icon app là hai quyển vở nghiêng chéo nhau, đè lên nhau như biểu tượng copy/paste, tất cả một tông than chì: nền đậm, quyển sau xám nhạt hơn, quyển trước gần trắng ánh xám có gáy và dòng chữ cùng màu nền. Hai quyển cùng cỡ, nghiêng đối xứng một góc như nhau và cả cụm được căn vào đúng tâm nên icon cân; cỡ nhỏ bỏ chi tiết để không bị nhoè.

- `scripts/make-icon.swift`: nguồn của icon, vẽ bằng CoreGraphics, xuất `Resources/AppIcon.icns`, PNG các cỡ và icon cho Alfred, Raycast. Đổi icon: sửa file đó rồi chạy `swift scripts/make-icon.swift`.
- `Resources/AppIcon.icns`: icon đóng vào app (đã commit sẵn, build không cần sinh lại).
- Icon thanh menu vẽ bằng code trong `Sources/Ledge/System/MenuBarIcon.swift` (khung 15 pt, viền 1,25 pt, cục vuông 4,5 pt, canh đúng điểm ảnh trên màn Retina).

## Build

**Yêu cầu** (đã build và chạy với đúng cấu hình này):

| | |
|---|---|
| Máy | Apple Silicon (arm64) |
| macOS | 27.2 (chạy được từ macOS 26) |
| Công cụ | Command Line Tools với Swift 6.4.2, SDK macOS 27.2, **không cần Xcode** |
| Phụ thuộc ngoài | không có |

Build và đóng gói `build/Ledge.app` (ký ad-hoc), gồm Share Extension và Widget được biên dịch thẳng bằng `swiftc`:

```bash
scripts/bundle.sh
```

Build, cài vào `/Applications` (thay bản cũ, đăng ký lại extension và Services) rồi mở:

```bash
scripts/bundle.sh --install && open /Applications/Ledge.app
```

Chạy test logic (32 test: lắc chuột, chỗ đặt kệ, hít mép, đổi tên hàng loạt, phím tắt, URL scheme, luật thư mục, đặt tên file):

```bash
scripts/test.sh
```

Lệnh dùng khi phát triển (app tự chụp cửa sổ của mình, không cần quyền Screen Recording):

- `Ledge --demo [file…] --snapshot out.png [--expanded] [--actions] [--recent]`: mở một kệ rồi chụp.
- `Ledge --action <id> <file…>`: chạy một hành động (vd. `ocr`, `toPDF`, `stitchV`, `mergePDF`, `zip`) rồi in file kết quả.
- `Ledge --settings-snapshot out.png <pane>`: chụp một mục của Settings. Thêm `-AppleLanguages '(vi)'` để xem bản tiếng Việt.

**Giới hạn khi không có Xcode**: action riêng trong app Phím tắt (App Intents) cần công cụ `appintentsmetadataprocessor` chỉ có trong Xcode, nên Ledge dùng URL scheme cho Shortcuts. Control widget dùng `OpenURLIntent` có sẵn của hệ thống.

## Cấu trúc

- `Sources/LedgeCore`: logic thuần, có test (`ShakeDetector`, `ShelfPlacement`, `ShelfSnapping`, `BatchRename`, `KeyCombo`, `LedgeCommand`, `FolderRule`, `FileNaming`).
- `Sources/Ledge`: AppKit và SwiftUI.
  - `System/`: `DragMonitor` (theo dõi kéo toàn hệ thống), `NotchZone`, `Monitors` (FSEvents, ảnh chụp màn hình, chụp màn hình, Services), `HotKeys`, `Drops`, `Archiver`.
  - `Actions/`: hệ thống hành động dùng chung cho Instant Actions, menu và phím tắt; `ImageOps` (ImageIO, Vision), PDF, hộp thoại tham số.
  - `UI/`: kệ (`ShelfView`), Settings, đổi tên, thông tin, trình chú thích ảnh, ô ghi phím tắt.
- `Extensions/Share`, `Extensions/Widgets`: Share Extension và WidgetKit (widget + Control), mỗi cái một `Info.plist` và entitlements sandbox.
- `Integrations/`: Alfred workflow và Raycast script commands (đóng vào app khi build).
- `Resources/`: `Info.plist` (bundle id `com.hoanganh.ledge`, URL scheme `ledge`, Services), `en.lproj` / `vi.lproj`.
- Dữ liệu: cài đặt trong UserDefaults; kệ đang mở và dữ liệu widget ở `~/Library/Application Support/Ledge`; nội dung thả vào mà không phải file ở `~/Library/Caches/com.hoanganh.ledge/Drops`.
- Phím tắt toàn cục dùng Carbon `RegisterEventHotKey` và global mouse monitor, nên **không cần quyền Accessibility**. Chụp màn hình cần quyền Ghi màn hình (macOS hỏi lần đầu).
