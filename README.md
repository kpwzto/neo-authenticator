# Neo Authenticator

<img src="assets/logo-1024.png" width="128" alt="Logo">

Ứng dụng mã xác thực hai lớp (TOTP / HOTP) cho iOS, Android, macOS và Windows, viết bằng Flutter. Mã nằm trong két mã hóa ngay trên máy; không có máy chủ, không tài khoản, không quảng cáo. Đồng bộ giữa các máy là tùy chọn, đi qua Google Drive của chính người dùng và được mã hóa đầu cuối.

## Tải về

**macOS:** [NeoAuthenticator-1.0.0.dmg](https://github.com/kpwzto/neo-authenticator/releases/download/v1.0.0/NeoAuthenticator-1.0.0.dmg) (12,6 MB, macOS 12 trở lên, Mac Apple Silicon). Các bản khác xem ở trang [Releases](https://github.com/kpwzto/neo-authenticator/releases/latest).

Mở dmg, kéo **Neo Authenticator** vào Applications. Bản này chưa được Apple công chứng, nên lần mở đầu macOS sẽ chặn: vào **Cài đặt hệ thống → Quyền riêng tư & Bảo mật**, bấm **Vẫn mở**. Hoặc chạy:

```bash
xattr -dr com.apple.quarantine "/Applications/Neo Authenticator.app"
```

iOS, Android và Windows: dựng từ mã nguồn, xem [Dựng](#dựng).

## Tính năng

- Thêm tài khoản bằng camera, ảnh chụp mã QR, liên kết `otpauth://` hoặc nhập tay khóa bí mật.
- Nhập mã xuất của Google Authenticator (`otpauth-migration://`), kể cả khi chia thành nhiều phần.
- Xuất bản sao: tệp mã hóa bằng mật khẩu, hoặc mã QR cho một vài tài khoản.
- Đồng bộ Google Drive, khôi phục từ phiên bản cũ, xóa bản trên Drive ngay trong ứng dụng.
- Mật khẩu két, khóa ứng dụng bằng Face ID / Touch ID / vân tay / mã khóa máy.
- Hai giao diện: Neon và Kính mờ.
- Ghim, sửa, xóa, tìm kiếm; ẩn mã cho đến khi chạm.

## Ảnh chụp

Dữ liệu trong ảnh là tài khoản mẫu.

| | Màn hình chính | Cài đặt | Khóa ứng dụng |
|---|---|---|---|
| **Neon** | <img src="docs/screenshots/neon-home.jpg" width="220" alt="Màn hình chính, giao diện Neon"> | <img src="docs/screenshots/neon-settings.jpg" width="220" alt="Cài đặt, giao diện Neon"> | <img src="docs/screenshots/neon-lock.jpg" width="220" alt="Ứng dụng đang khóa, giao diện Neon"> |
| **Kính mờ** | <img src="docs/screenshots/glass-home.jpg" width="220" alt="Màn hình chính, giao diện Kính mờ"> | <img src="docs/screenshots/glass-settings.jpg" width="220" alt="Cài đặt khóa Face ID, giao diện Kính mờ"> | <img src="docs/screenshots/glass-lock.jpg" width="220" alt="Ứng dụng đang khóa, giao diện Kính mờ"> |

| Nhập tay khóa bí mật | Dán liên kết `otpauth://` | Chọn ảnh mã QR |
|---|---|---|
| <img src="docs/screenshots/add-manual.jpg" width="220" alt="Thêm tài khoản bằng cách nhập tay"> | <img src="docs/screenshots/add-links.jpg" width="220" alt="Thêm nhiều tài khoản từ liên kết"> | <img src="docs/screenshots/add-qr-image.jpg" width="220" alt="Thêm tài khoản từ ảnh mã QR"> |

## Dựng

Cần Flutter 3.32, Xcode (iOS, macOS) và Android Studio hoặc Android SDK (Android). Không cần cấu hình gì thêm: lần chạy `make` đầu tiên tự tạo cấu hình riêng của máy.

```bash
make watch   # macOS debug
make prod    # macOS release → build/macos/Build/Products/Release/Neo Authenticator.app
make dmg     # đóng gói → dist/NeoAuthenticator-<phiên bản>.dmg
make icons   # vẽ lại logo (tool/app_icon_test.dart) và xuất icon cho mọi nền tảng
make test    # kiểm thử

make ios-sim # iPhone: chạy trên iOS Simulator đang mở
make ios     # iPhone: bản release (cần chọn Team ký mã trong Xcode, ios/Runner.xcworkspace)
make android # Android: chạy trên máy/emulator đang kết nối
make apk     # Android: build/app/outputs/flutter-apk/app-release.apk
make aab     # Android: gói .aab cho Google Play, ký bằng upload key (android/key.properties)
```

Google Drive cần một OAuth client loại Desktop: đặt `google-oauth.json` hoặc tệp `client_secret_*.json` tải từ Google Cloud Console vào thư mục gốc (đã có trong `.gitignore`), `make` sẽ đưa vào bản dựng qua `--dart-define`. Không có tệp này thì ứng dụng vẫn chạy, chỉ thiếu Drive.

Cấu hình Flutter của dự án nằm trong `.flutter-config/` (riêng từng máy, không đưa lên git; `make` trỏ `XDG_CONFIG_HOME` vào đó nên các dự án Flutter khác không bị ảnh hưởng):

- Plugin iOS và macOS liên kết bằng Swift Package Manager (không cần CocoaPods); `make` bật sẵn. Gọi `flutter` trực tiếp (IDE, terminal) sẽ khiến Flutter tạo lại Podfile; `make` tự gỡ đi.
- Android: Gradle 8.12 chỉ chạy trên JDK 17–21, trong khi Android Studio mới đi kèm JDK mới hơn. Lần đầu chạy `make android` / `apk` / `aab`, `tool/find_jdk.sh` tìm một JDK phù hợp (`JAVA_HOME`, `/usr/libexec/java_home`, Homebrew `openjdk@21`/`@17`, JDK của Android Studio, `/Library/Java/JavaVirtualMachines`…) và ghi nhớ. Không có thì cài `brew install openjdk@21`; muốn chọn bản khác: `make apk NEO_JDK=<thư mục JDK>`.
- Android SDK được tìm như mặc định của Flutter (thư mục của Android Studio hoặc `ANDROID_HOME`). SDK đặt chỗ khác: `XDG_CONFIG_HOME=.flutter-config flutter config --android-sdk <thư mục>`.

DMG được ký ad-hoc, chưa notarize: máy khác mở lần đầu phải chuột phải → Open (hoặc System Settings → Privacy & Security → Open Anyway). Muốn mở thẳng cần chứng chỉ Developer ID và notarize.

## Trên điện thoại

- Màn hình chính chỉ có danh sách mã: số tài khoản, ô tìm kiếm, thẻ mã có thanh thời gian. Chạm mã để chép, giữ lâu hoặc ⋯ để ghim, sửa, xóa.
- Nút tròn nổi góc dưới mở camera quét QR: một tài khoản thì thêm ngay; mã xuất nhiều tài khoản mở danh sách để duyệt.
- Mọi thứ khác nằm trong Cài đặt (bánh răng): giao diện, ẩn mã, chọn ảnh QR, nhập tay, mật khẩu, khóa ứng dụng, xuất/nhập bản sao, Google Drive.
- Nút khóa trên đầu màn hình khóa ngay. Kéo xuống để đồng bộ khi đã nối Drive.
- Tệp bản sao đi qua bảng chia sẻ (Lưu vào Tệp, Drive…); tệp tạm bị xóa ngay sau đó.

Trên máy tính, các mục này nằm ở cột bên trái; ⌘L / Ctrl+L để khóa.

## Xuất bản sao

Cài đặt → Xuất bản sao mở danh sách tài khoản, mặc định chọn tất cả; có nút "Chọn tất cả / Bỏ chọn tất cả" và ô tìm kiếm (khi hơn 6 tài khoản).

- **Toàn bộ** → nút chính là "Lưu tệp mã hóa": tệp JSON mã hóa bằng mật khẩu (PBKDF2 + AES-GCM).
- **Một vài tài khoản** → nút chính là "Hiện mã QR" để máy kia quét. Vẫn có thể lưu tệp cho phần đã chọn, và vẫn có thể hiện QR khi chọn toàn bộ.
- Mã QR theo định dạng `otpauth-migration://offline`, đọc được bằng ứng dụng này và Google Authenticator. Chọn số tài khoản mỗi mã (Một mã / 10 / 5 / 3 / 1); nhiều mã thì hiện "Phần i / n", bấm "Phần tiếp" hoặc vuốt để chụp lần lượt. Một mã quá dày (trên ~1600 ký tự) tự chia nhỏ để camera đọc được.
- Mã QR chứa khóa bí mật chưa mã hóa, nên đã đặt mật khẩu két thì phải nhập lại trước khi hiện (tính chung vào giới hạn 5 lần sai); chỉ bật khóa ứng dụng thì phải qua Face ID / vân tay.
- Chu kỳ khác 30 giây được ghi thêm ở trường 101 (ứng dụng khác bỏ qua, ứng dụng này đọc lại đúng).

Nhập nhiều phần: quét mã phần nào cũng được, thanh tiến trình đánh dấu các phần đã có; đủ phần thì mở danh sách để duyệt. Mã của đợt khác bị từ chối. Thiếu phần vẫn có thể bấm "Thêm phần đã quét".

## Giao diện

Cài đặt → Hiển thị → Giao diện. Lựa chọn lưu riêng từng máy (`shared_preferences`, khóa `authenticator.skin`), không nằm trong két.

- **Neon**: viền phát sáng trên nền lưới, có công tắc sáng/tối.
- **Kính mờ** (glassmorphism): nền tối `#0E0C1F` với ba đốm màu trầm: mận `#8A2F6B`, xanh đêm `#2C3F8F`, hổ phách tối `#6B4A1E`. Thẻ, hộp thoại, ô nhập và nút là kính mờ: nền trắng 8% (`rgba(255,255,255,0.08)`), làm mờ 16px phía sau, viền trắng mờ 1px (`rgba(255,255,255,0.18)`), bo góc 20px. Chữ trắng, font Inter. Luôn tối nên không có công tắc sáng/tối.

Font Inter (v4.1, giấy phép SIL OFL, `assets/fonts/Inter-LICENSE.txt`) đóng gói sẵn bốn độ đậm 400–700, khoảng 1,6 MB. Hiệu ứng mờ dùng `BackdropFilter` gộp trong một `BackdropGroup` để nhiều thẻ cùng lúc vẫn mượt.

## Khóa ứng dụng (Face ID / vân tay / mã khóa máy)

Cài đặt → Bảo mật → "Khóa ứng dụng bằng Face ID" (tên đổi theo máy: Touch ID, vân tay, Windows Hello, hoặc mã khóa máy khi chưa có sinh trắc học).

- Bật hay tắt đều phải xác thực trước. Máy chưa đặt mã khóa màn hình thì không bật được.
- Khi bật: mở ứng dụng, hoặc quay lại sau khi rời ứng dụng, phải qua Face ID / vân tay; không được thì dùng mã khóa máy (PIN, mật mã). Chọn "Khóa lại khi rời ứng dụng": Ngay / Sau 1 phút / Sau 5 phút.
- Màn khóa phủ lên mọi màn hình chứ không đóng chúng, nên hộp thoại đang dở (thêm tài khoản, xuất bản sao…) vẫn còn sau khi mở khóa.
- Nút khóa trên đầu màn hình (và ⌘L / Ctrl+L trên máy tính) khóa ngay; có mật khẩu két thì khóa luôn két.
- Đã đặt mật khẩu két thì màn khóa có thêm "Dùng mật khẩu két" (tính chung giới hạn 5 lần sai). Mở két bằng mật khẩu thì không hỏi Face ID nữa.
- Cài đặt lưu trong két đã mã hóa (không sửa được từ ngoài), riêng từng máy, không đi theo đồng bộ Drive.
- Nếu chủ máy gỡ hẳn khóa màn hình, ứng dụng bỏ qua khóa (không còn gì để đối chiếu) và báo cho biết.

Đây là lớp khóa giao diện: két vẫn được giải mã bằng khóa trong Keychain / Keystore. Muốn chặn cả khi dữ liệu bị lấy ra từ máy đã mở khóa, dùng thêm mật khẩu két. Dữ liệu sinh trắc học do hệ điều hành xử lý, ứng dụng chỉ nhận kết quả đúng/sai.

Chi tiết nền tảng: `local_auth` (iOS/macOS: LocalAuthentication với chính sách cho phép mật mã máy; Android: BiometricPrompt cho phép PIN/mẫu hình, `MainActivity` là `FlutterFragmentActivity`; Windows: Windows Hello). iOS cần `NSFaceIDUsageDescription` trong `Info.plist`.

## Google Drive

Đăng nhập Google (OAuth loopback 127.0.0.1 + PKCE, chỉ scope `drive.file`: ứng dụng chỉ thấy tệp do chính nó tạo). Két được đồng bộ vào tệp `authenticator-sync.json`, mã hóa bằng mật khẩu đồng bộ trước khi rời máy. Các máy cùng nối Drive gộp tài khoản của nhau; tài khoản lỡ xóa có thể tìm lại từ các phiên bản cũ mà Drive còn giữ.

Xóa bản trên Drive: hộp thoại Google Drive → "Xóa bản trên Drive" → "Xóa vĩnh viễn":

1. Tải bản trên Drive về và gộp vào két, để tài khoản mà chỉ máy khác đã đẩy lên không bị mất.
2. Xóa vĩnh viễn tệp `authenticator-sync.json` (cả các bản trùng tên nếu có), kéo theo mọi phiên bản Drive đang giữ.
3. Ngắt kết nối máy này và thu hồi token.

Nếu mật khẩu đồng bộ không mở được bản trên Drive, ứng dụng không xóa gì và báo rõ; chỉ khi bấm "Vẫn xóa" mới xóa. Máy khác còn kết nối sẽ tạo lại tệp ở lần đồng bộ sau, nên hãy ngắt kết nối ở các máy đó trước.

## Bảo mật

| | |
|---|---|
| Két | `vault.bin` = `MRD1` + nonce 12 byte + AES-256-GCM |
| Khóa két | 32 byte ngẫu nhiên; khi chưa đặt mật khẩu: tệp `vault.key` (0600) + Keychain / Keystore |
| Mật khẩu két | `vault.meta.json`: khóa két bọc AES-GCM bằng PBKDF2-SHA-256 600 000 vòng; đặt mật khẩu thì xóa khóa trần ở tệp và Keychain |
| Chống đoán | sau 5 lần sai, chờ 3 giây mỗi lần thử |
| Bản sao / Drive | PBKDF2-SHA-256 600 000 vòng + AES-GCM; số vòng ghi trong tệp |
| Google Drive | OAuth loopback + PKCE, chỉ `drive.file`; refresh token và mật khẩu đồng bộ nằm trong két đã mã hóa |

PBKDF2 chạy bằng CommonCrypto (macOS, iOS) / CNG (Windows) qua FFI, Java (Android, `Pbkdf2.java`), ngoài luồng giao diện.

Trên điện thoại:

- iOS: mục Keychain `first_unlock_this_device` (không theo iCloud Keychain hay bản sao lưu sang máy khác); `vault.key` đánh dấu loại khỏi bản sao lưu iCloud/Finder.
- Android: khóa két trong Android Keystore (flutter_secure_storage); `allowBackup=false` và `data_extraction_rules` loại toàn bộ dữ liệu khỏi sao lưu đám mây và chuyển máy; bản release bật `FLAG_SECURE` (chặn chụp màn hình, ẩn trong đa nhiệm).
- Cả hai: khi ứng dụng rời tiền cảnh, một lớp che phủ toàn màn hình để mã không hiện trong trình chuyển ứng dụng.
- Đăng nhập Google mở bằng trình duyệt trong ứng dụng (SFSafariViewController / Custom Tab).

Windows: khóa két lưu bằng DPAPI (flutter_secure_storage). Quét camera có trên macOS, iOS và Android (Windows dùng ảnh QR hoặc nhập tay).

## Ghi chú dựng

- Mã gói / bundle id: `io.github.kpwzto.neoauthenticator` trên Android, iOS và macOS.
- iOS: vòng đời UIScene (xem `ios/Runner/AppDelegate.swift`), tối thiểu iOS 15.0, bản Simulator chỉ arm64. Keychain cần entitlement `keychain-access-groups`, nên luôn dựng có ký (Simulator ký ad-hoc là đủ; máy thật cần Team).
- Android: compileSdk / targetSdk 36, minSdk 23, NDK 27.0.12077973 (Gradle tự tải nếu thiếu), Gradle 8.12 trên JDK 17–21 (xem phần Dựng).
- Bản release chỉ dựng cho kiến trúc của máy đang dựng.
- Phát hành Google Play: hình, mô tả và các bước Play Console nằm trong `store/` (xem `store/play-console.md`). Chính sách quyền riêng tư: https://kpwzto.github.io/neo-authenticator/privacy-policy.html
