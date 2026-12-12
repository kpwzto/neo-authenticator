# App Store – Neo Authenticator (iOS)

Bundle ID: `io.github.kpwzto.neoauthenticator` · Phiên bản 1.0.0 (1) · iOS 15.0 trở lên · iPhone và iPad

## Việc cần làm sau khi có tài khoản Apple Developer Program

1. Đăng ký Apple Developer Program (99 USD/năm) tại developer.apple.com/programs.
2. Mở `ios/Runner.xcworkspace` → Runner → Signing & Capabilities → chọn Team của tài khoản trả phí
   (dự án đang ghi Team cá nhân miễn phí, không phát hành lên App Store được).
3. App Store Connect → My Apps → New App: nền tảng iOS, tên `Neo Authenticator`, ngôn ngữ chính English (U.S.),
   Bundle ID như trên, SKU `neo-authenticator`.
4. `make ipa` → tải `build/ios/ipa/*.ipa` lên bằng ứng dụng Transporter.
5. Điền các mục bên dưới, chụp ảnh màn hình, gửi xét duyệt.

## Thông tin ứng dụng

- Danh mục chính: Utilities · Danh mục phụ: Productivity
- Giá: Miễn phí · Mua trong ứng dụng: Không
- Privacy Policy URL: https://kpwzto.github.io/neo-authenticator/privacy-policy.html
- Support URL / Marketing URL: https://kpwzto.github.io/neo-authenticator/
- Bản quyền: 2026 KPWZTO

## English (U.S.) – ngôn ngữ chính

**Name (30):** Neo Authenticator

**Subtitle (30):** Offline 2FA codes, encrypted

**Promotional text (170):**
Two-factor codes generated on your device. Encrypted vault, Face ID lock, optional end-to-end encrypted Google Drive sync. No ads, no tracking.

**Keywords (100):**
2fa,totp,hotp,otp,authenticator,two-factor,mfa,security,code,qr,token,verification,login,backup

**Description:**
Neo Authenticator generates two-factor authentication (2FA) codes for your accounts: GitHub, Google, Microsoft, Binance, banks and any service that uses TOTP or HOTP. Codes are generated on your device, even with no network.

ADD ACCOUNTS QUICKLY
• Scan a QR code with the round button in the corner
• Pick an existing image of a QR code
• Type the secret key or paste an otpauth:// link
• Import many accounts at once from a Google Authenticator export, including multi-part codes

MOVE TO ANOTHER DEVICE
• Export all accounts or only the ones you choose
• Show QR codes part by part for the other device to scan; readable by Neo Authenticator and Google Authenticator
• Or save everything to a password-encrypted file

SECURITY
• Lock the app with Face ID, Touch ID or the device passcode; lock at once or after 1 or 5 minutes
• AES-256-GCM encrypted vault, key kept in the iOS Keychain
• Optional vault password (PBKDF2, 600,000 rounds); after 5 wrong attempts you must wait before trying again
• Confirm again before a secret key or its QR code is shown
• App contents are hidden in the app switcher

GOOGLE DRIVE SYNC (OPTIONAL)
• The vault is encrypted with your sync password before it is uploaded to your own Drive; Google cannot read it
• Access only to files the app creates; it cannot see anything else in your Drive
• Share with the desktop app, restore from earlier versions, delete the Drive copy from inside the app

EASY TO USE
• Tap to copy a code; a countdown ring shows how long it stays valid
• Pin the accounts you use most, search by name
• Light and dark neon themes
• 7 languages: English, Tiếng Việt, 日本語, 简体中文, 한국어, Español, Русский

No ads, no analytics, no data collection. The developer runs no server and receives none of your data.

**What's New:** First release.

## Tiếng Việt

Tên và phụ đề: `Neo Authenticator` · `Mã 2FA ngoại tuyến, mã hóa` (≤ 30 ký tự).
Mô tả: dùng lại [listing-vi.md](listing-vi.md), đổi "vân tay hoặc mã khóa máy" thành "Face ID, Touch ID hoặc mật mã máy"
và "Android Keystore" thành "Chuỗi khóa (Keychain) của iOS"; bỏ hai dòng chỉ có trên Android
(chặn chụp màn hình, tắt sao lưu đám mây của hệ thống).

## App Privacy

- Data collection: **Data Not Collected** (ứng dụng không có máy chủ, không phân tích, không quảng cáo).
- Tracking: Không.
- Khớp với `ios/Runner/PrivacyInfo.xcprivacy`.

## Age Rating

Trả lời None/No cho mọi câu → 4+. Không có nội dung do người dùng tạo, không trình duyệt web, không cờ bạc.

## Export Compliance

`ITSAppUsesNonExemptEncryption = false` đã có trong Info.plist: chỉ dùng thuật toán chuẩn (AES-GCM, PBKDF2, HMAC)
để bảo vệ dữ liệu của chính người dùng → thuộc diện miễn trừ, App Store Connect sẽ không hỏi lại mỗi lần tải bản dựng.

## App Review Information

- Sign-in required: **No** (ứng dụng dùng được ngay, không cần tài khoản).
- Notes (tiếng Anh, dán nguyên văn):

  > Neo Authenticator works fully offline and needs no account. To test it, tap the round button, choose
  > "Manual" and use any name and the secret key JBSWY3DPEHPK3PXP.
  > Google Drive sync (Settings) is optional and uses the reviewer's own Google account; it is not needed for any
  > other feature. Face ID is used only when the user turns on app lock in Settings.

- Trước khi gửi duyệt: chuyển màn hình chấp thuận OAuth của Google sang chế độ chính thức (In production),
  nếu không người duyệt không đăng nhập Drive được.

## Ảnh chụp màn hình

Trong `store/graphics/ios/`, chụp trên simulator với dữ liệu mẫu, giao diện tiếng Anh, JPEG không có kênh alpha:

- iPhone 6.9" (1320 × 2868): `iphone-1-home`, `iphone-2-import`, `iphone-3-export`, `iphone-4-settings`
- iPad 13" (2064 × 2752): `ipad-1-home`, `ipad-2-import`, `ipad-3-export`, `ipad-4-settings`

Bộ ảnh trong `store/graphics/` (1080 × 1920) là của Google Play, App Store không nhận kích thước này.
