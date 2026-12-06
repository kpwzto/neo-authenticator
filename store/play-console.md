# Đưa Neo Authenticator lên Google Play

Mọi thứ trong thư mục `store/` là phần chuẩn bị. Các bước ở Play Console cần tài khoản nhà phát triển đã xác minh xong.

## 0. Xác minh tài khoản (bạn tự làm)
Play Console chưa cho tạo ứng dụng cho tới khi xong cả bốn mục:
1. Xác minh danh tính (tải giấy tờ tùy thân)
2. Khai báo tư cách người bán
3. Xác minh có quyền truy cập một thiết bị Android thật (đăng nhập ứng dụng Play Console trên điện thoại Android)
4. Xác minh số điện thoại liên hệ

## 1. Tệp cần tải lên
| Mục | Tệp |
|---|---|
| Gói ứng dụng | `build/app/outputs/bundle/release/app-release.aab` (dựng lại bằng `make aab`) |
| Biểu tượng 512×512 | `store/graphics/icon-512.png` |
| Ảnh bìa 1024×500 | `store/graphics/feature-graphic-1024x500.jpg` |
| Ảnh chụp điện thoại (1080×1920) | `store/graphics/screen-1-home.png` … `screen-5-settings.png` |
| Mô tả | `store/listing-vi.md` |
| Chính sách quyền riêng tư | https://kpwzto.github.io/neo-authenticator/privacy-policy.html (GitHub Pages, repo kpwzto/neo-authenticator) |

## 2. Tạo ứng dụng
- Tên: Neo Authenticator · Ngôn ngữ mặc định: Tiếng Việt · Ứng dụng · Miễn phí
- Mã gói nằm trong tệp .aab: `io.github.kpwzto.neoauthenticator` (không đổi được sau lần tải lên đầu)
- Chấp nhận dùng Play App Signing (Google giữ khóa ký ứng dụng; upload key của bạn chỉ để tải lên)

## 3. Nội dung ứng dụng (App content)
- Chính sách quyền riêng tư: https://kpwzto.github.io/neo-authenticator/privacy-policy.html
- Quyền truy cập ứng dụng: Mọi chức năng đều dùng được, không cần đăng nhập
- Quảng cáo: Không có quảng cáo
- Xếp hạng nội dung: danh mục "Tiện ích, năng suất, giao tiếp hoặc khác"; mọi câu hỏi về bạo lực, tình dục, ngôn ngữ, chất kích thích, cờ bạc, tương tác người dùng, chia sẻ vị trí, mua hàng số: Không
- Đối tượng mục tiêu: 18 tuổi trở lên; ứng dụng không thu hút trẻ em
- Ứng dụng tin tức / chính phủ / tính năng tài chính / sức khỏe: Không
- An toàn dữ liệu (Data safety):
  - Thu thập hoặc chia sẻ dữ liệu người dùng bắt buộc khai báo: Không. Nhà phát triển không có máy chủ; bản đồng bộ chỉ đi tới Google Drive của chính người dùng và đã được mã hóa đầu cuối bằng mật khẩu đồng bộ.
  - Nếu Play Console vẫn yêu cầu khai báo: chọn "Tệp và tài liệu khác", mục đích "Chức năng ứng dụng", không chia sẻ, mã hóa khi truyền, người dùng có thể xóa.
- Quyền camera không cần khai báo riêng (chỉ để quét mã QR).

## 4. Trang cửa hàng
- Danh mục: Công cụ · Email liên hệ: email nhà phát triển
- Dán tên, mô tả ngắn, mô tả đầy đủ từ `store/listing-vi.md`, tải hình ở mục 1

## 5. Thử nghiệm kín (bắt buộc với tài khoản cá nhân tạo sau 11/2023)
1. Kiểm thử → Thử nghiệm kín → tạo kênh, tải `app-release.aab`, ghi chú phát hành "Phiên bản đầu tiên"
2. Thêm danh sách người thử (email hoặc Google Group), ít nhất 12 người
3. Gửi duyệt. Khi được duyệt, gửi liên kết tham gia cho người thử; họ phải tham gia và giữ ứng dụng liên tục 14 ngày
4. Sau 14 ngày: Bảng điều khiển → Xin quyền truy cập bản phát hành chính thức (trả lời vài câu hỏi về đợt thử)
5. Được cấp quyền thì tạo bản phát hành chính thức với cùng tệp .aab (hoặc bản mới, tăng `version` trong pubspec.yaml: `1.0.1+2`)

## 6. Upload key (giữ cẩn thận)
- Kho khóa: tệp `neoauth-upload.jks` (bí danh `upload`), để ngoài thư mục dự án
- `android/key.properties` (không đưa lên git) ghi đường dẫn tệp đó (`storeFile`), bí danh và mật khẩu:

  ```properties
  storeFile=/đường/dẫn/tới/neoauth-upload.jks
  storePassword=…
  keyAlias=upload
  keyPassword=…
  ```
- SHA-256: `93:B5:DA:F3:B5:A3:30:39:D9:2F:AB:37:91:25:FD:9C:B8:8F:A6:0B:78:6D:82:5D:AB:EF:95:89:8E:5D:9A:9F`
- Sao lưu cả hai tệp ra nơi an toàn. Mất upload key thì vẫn xin Google đặt lại được (nhờ Play App Signing), nhưng mất vài ngày.

## 7. Google Drive trên bản Play
Màn hình đồng ý OAuth của Google Cloud đang ở chế độ thử nghiệm thì chỉ tài khoản có trong danh sách "Test users" đăng nhập được, và phiên đăng nhập hết hạn sau 7 ngày. Trước khi phát hành rộng, chuyển màn hình đồng ý sang "In production" (scope `drive.file` không cần Google thẩm định bảo mật, nhưng tên/logo ứng dụng có thể cần xác minh thương hiệu với tên miền bạn sở hữu).
