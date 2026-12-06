<p align="center">
  <img src="Resources/Icons/AppIcon-256.png" width="128" height="128" alt="Icon Ledge">
</p>

<h1 align="center">Ledge</h1>

<p align="center">Kệ kéo-thả cho macOS: tạm đặt file lên một khối kính nổi, rồi kéo đi đâu cũng được. Giao diện Liquid Glass.</p>

## Tính năng

- **Mở kệ**: lắc chuột trong lúc đang kéo file (độ nhạy chỉnh được), phím tắt toàn cục **⌥⇧Space**, hoặc từ icon trên thanh menu. Kệ hiện cạnh con trỏ hoặc sát mép phải màn hình, nổi trên mọi cửa sổ và mọi Space, không cướp focus của app đang dùng.
- **Thả vào kệ**: file, thư mục, ảnh (kể cả ảnh kéo từ trình duyệt), link (lưu thành `.webloc`), đoạn chữ (lưu thành `.txt`). Kệ chỉ giữ tham chiếu, không sao chép file gốc.
- **Kéo ra**: kéo chồng file để mang tất cả đi một lần, hoặc mở rộng kệ (lưới/danh sách, sắp xếp theo ngày thêm/tên/loại/cỡ) để kéo từng mục hay nhóm mục đang chọn. Mục nào đã bị chuyển đi (vd. kéo sang Finder cùng ổ đĩa) tự rời kệ; kệ trống thì tự đóng, trừ khi đã **ghim**.
- **Instant Actions**: trong lúc kéo, dưới kệ hiện các ô **AirDrop, Zip, Copy, Reveal**. Thả file lên một ô để chạy ngay, hoặc bấm ô để chạy cho các mục trên kệ. File zip tạo ra được đặt luôn lên kệ.
- **Trên kệ**: Space để Quick Look, ⌫ để bỏ mục, ⌘A chọn tất cả, ⌘C chép, Esc thu gọn; menu chuột phải có Open, Reveal in Finder, Copy Path, Move to New Shelf…; đổi tên kệ, nút Share.
- **Kệ từ clipboard** (⌥⇧V), **mở lại kệ vừa đóng** (⌥⇧Z) và danh sách kệ gần đây trên thanh menu.
- **Nhẹ khi chạy nền**: lúc rảnh chỉ có một global monitor `leftMouseDragged`, nên click thường không đánh thức app. Monitor nhả chuột chỉ được gắn trong lúc đang kéo. Cú kéo không phải file (bôi chữ, kéo cửa sổ) chỉ được dò drag pasteboard vài lần rồi app ngừng nghe tới khi nhả chuột. Ảnh thu nhỏ nằm trong `NSCache`, file tạm cũ hơn 7 ngày tự được dọn. Đo trên máy thật: 13 MB, 4 thread, gần như không có lần đánh thức nào khi rảnh.
- Mở cùng máy (bật trong Settings). Không hiện ở Dock.

## Icon

| Icon app | Icon thanh menu |
|---|---|
| <img src="Resources/Icons/AppIcon-128.png" width="96" alt="Icon app"> <img src="Resources/Icons/AppIcon-64.png" width="48" alt=""> <img src="Resources/Icons/AppIcon-32.png" width="24" alt=""> <img src="Resources/Icons/AppIcon-16.png" width="16" alt=""> | Hai quyển vở nghiêng chéo nhau, nét mảnh, ảnh template |

Hai quyển vở kính đè lên nhau như biểu tượng copy: quyển sau xanh, quyển trước trắng mờ có gáy và khoen.

- `scripts/make-icon.swift`: nguồn của icon, vẽ bằng CoreGraphics, xuất `Resources/AppIcon.icns` và PNG các cỡ. Đổi icon: sửa file đó rồi chạy `swift scripts/make-icon.swift`.
- `Resources/AppIcon.icns`: icon đóng vào app (đã commit sẵn, build không cần sinh lại).
- Icon thanh menu vẽ bằng code trong `Sources/Ledge/System/MenuBarIcon.swift`, cùng hình học với icon app.

## Build

**Yêu cầu** (đã build và chạy với đúng cấu hình này):

| | |
|---|---|
| Máy | Apple Silicon (arm64) |
| macOS | 27.2 (chạy được từ macOS 26) |
| Công cụ | Command Line Tools với Swift 6.4.2, SDK macOS 27.2, **không cần Xcode** |
| Phụ thuộc ngoài | không có |

Build và đóng gói `build/Ledge.app` (ký ad-hoc):

```bash
scripts/bundle.sh
```

Build, cài vào `/Applications` (thay bản cũ) rồi mở:

```bash
scripts/bundle.sh --install && open /Applications/Ledge.app
```

Chạy test logic (15 test: nhận diện cú lắc, chỗ đặt kệ, đặt tên file):

```bash
scripts/test.sh
```

Khi phát triển, `Ledge --demo [file…] --snapshot out.png [--expanded] [--actions]` mở sẵn một kệ và tự chụp cửa sổ kệ ra PNG (app chụp cửa sổ của chính nó, không cần quyền Screen Recording).

## Cấu trúc

- `Sources/LedgeCore`: logic thuần, có test (`ShakeDetector`, `ShelfPlacement`, `FileNaming`).
- `Sources/Ledge`: AppKit và SwiftUI. `DragMonitor` theo dõi thao tác kéo toàn hệ thống, `ShelfWindowController` là panel kính nổi, `ShelfView` vẽ kệ bằng `glassEffect`, `DragSource` kéo nhiều file ra cùng lúc.
- `Resources/Info.plist`: bundle id `com.hoanganh.ledge`, `LSUIElement` (không hiện ở Dock).
- Nội dung thả vào mà không phải file (ảnh từ trình duyệt, chữ, link) được ghi ở `~/Library/Caches/com.hoanganh.ledge/Drops`.
- Phím tắt toàn cục dùng Carbon `RegisterEventHotKey` và global mouse monitor, nên **không cần quyền Accessibility**.
