# EventHub Mobile

Ứng dụng Flutter cho nền tảng sự kiện EventHub, sử dụng Riverpod, go_router và Dio. Repo này chứa frontend mobile; cần backend EventHub đang chạy để tải dữ liệu, đăng nhập và sử dụng các nghiệp vụ.

## 1. Chuẩn bị môi trường

- Git và Flutter SDK đã thêm vào `PATH` (Dart đi kèm Flutter).
- Bộ dependency trong `pubspec.lock` hiện yêu cầu **Flutter >= 3.47.0 và Dart >= 3.13.0, < 4.0.0**. Có thể dùng Flutter **3.47.5** theo cấu hình workspace. Không chỉ dựa vào mức tối thiểu thấp hơn trong `pubspec.yaml`.
- Android: Android Studio, Android SDK và Android Emulator hoặc điện thoại bật Developer options/USB debugging. Dùng JDK đi kèm Android Studio và kiểm tra bằng `flutter doctor -v`.
- iOS: cần **macOS + Xcode**, công cụ dependency iOS theo yêu cầu của Flutter doctor và simulator hoặc iPhone. Target iOS trong project hiện là **15.0**. Windows không build/chạy iOS được.

Kiểm tra môi trường:

```sh
flutter --version
flutter doctor -v
flutter doctor --android-licenses
```

Lệnh chấp nhận Android licenses chỉ cần cho môi trường Android. Xử lý các lỗi doctor liên quan đến nền tảng định chạy trước khi tiếp tục.

## 2. Clone và cài dependency

```sh
git clone https://github.com/Laimozz/eventhub-mobile.git
cd eventhub-mobile
flutter pub get
```

Nếu đã clone, mở terminal tại thư mục chứa `pubspec.yaml` rồi chạy `flutter pub get`. Giữ `pubspec.lock` để dùng cùng bộ phiên bản dependency; không cần chạy `flutter pub upgrade` khi mới tải dự án.

Không cần tạo `.env` cho mobile. Địa chỉ backend được truyền lúc chạy/build bằng `--dart-define`. Flutter tự tạo các file cấu hình máy cục bộ khi thiết lập/build; không sao chép đường dẫn SDK của máy người khác.

## 3. Chuẩn bị backend

Chọn một trong hai cách:

- **Backend chung:** lấy URL backend đang hoạt động và tài khoản thử nghiệm từ người quản lý dự án.
- **Backend local:** lấy repo `eventhub-backend` riêng, làm theo README của backend để cấu hình Java, database và biến môi trường, rồi khởi động server. Cổng local mặc định là `8080`.

Mobile không tự khởi động backend hoặc database. Khi dùng backend local, giữ terminal backend chạy song song. Tài khoản và dữ liệu phụ thuộc database của backend được chọn; tài khoản Staff cần được cấp và phân công sự kiện để kiểm tra chức năng soát vé.

### Chọn địa chỉ API đúng thiết bị

| Thiết bị chạy app | `API_BASE_URL` ví dụ | Điều kiện |
| --- | --- | --- |
| Android Emulator của Android Studio | `http://10.0.2.2:8080` | Backend chạy trên máy host của emulator; đây là giá trị mặc định của app |
| iOS Simulator | `http://localhost:8080` | Backend chạy trên cùng máy Mac; xem lưu ý HTTP bên dưới |
| Điện thoại thật | `http://192.168.1.10:8080` | Thay bằng IP LAN của máy chạy backend, cùng mạng Wi-Fi và mở cổng qua firewall |
| Backend triển khai | `https://api.example.com` | Thay bằng URL thật, thiết bị truy cập được và chứng chỉ HTTPS hợp lệ |

**URL chỉ gồm scheme + host + port (nếu có), không thêm `/api`, path, query hoặc thông tin đăng nhập.** Các endpoint trong app đã có tiền tố `/api/`.

Trên điện thoại, `localhost` là chính điện thoại, không phải máy tính. Với backend local qua LAN, server phải lắng nghe trên địa chỉ cho phép thiết bị khác kết nối. Trên Windows có thể dùng `ipconfig` để tìm IPv4 của card Wi-Fi.

**Lưu ý HTTP:** các URL HTTP trên là ví dụ định tuyến local, không bảo đảm mọi nền tảng/plugin đều cho phép truy cập. Repo hiện chưa khai báo ngoại lệ cleartext Android hay ATS iOS. Nếu gặp lỗi chặn HTTP (đặc biệt trong WebView thanh toán), dùng backend HTTPS có chứng chỉ hợp lệ hoặc phối hợp cấu hình ngoại lệ chỉ cho môi trường phát triển. Cookie có cờ `Secure` cũng cần HTTPS; backend local HTTP phải dùng cấu hình cookie local phù hợp theo README backend.

## 4. Chạy ứng dụng

Mở Android Emulator trong Android Studio hoặc kết nối điện thoại và chấp nhận hộp thoại USB debugging. Sau đó:

```sh
flutter devices
```

Thay `DEVICE_ID` bằng ID xuất hiện trong kết quả lệnh trên.

**Android Emulator + backend local trên máy host:**

```sh
flutter run -d DEVICE_ID --dart-define=API_BASE_URL=http://10.0.2.2:8080
```

**Điện thoại thật + backend local** (thay IP bằng IP máy chạy backend):

```sh
flutter run -d DEVICE_ID --dart-define=API_BASE_URL=http://192.168.1.10:8080
```

**Backend HTTPS dùng chung** (thay domain ví dụ bằng URL thật):

```sh
flutter run -d DEVICE_ID --dart-define=API_BASE_URL=https://api.example.com
```

**iOS Simulator trên Mac + backend cùng máy** (cần đáp ứng điều kiện HTTP ở trên):

```sh
open -a Simulator
flutter devices
flutter run -d DEVICE_ID --dart-define=API_BASE_URL=http://localhost:8080
```

Chạy iPhone thật cần cấu hình signing/team trong Xcode (`ios/Runner.xcworkspace`). Các lệnh ở đây hướng đến Android/iOS; không chọn Chrome hoặc Windows desktop thay cho thiết bị mobile.

Trong terminal `flutter run`, nhấn `r` để hot reload, `R` để hot restart và `q` để dừng. Khi đổi `API_BASE_URL` hoặc `APP_ENV`, dừng rồi chạy lại lệnh với giá trị mới; hot reload không đổi cấu hình build-time.

### Các biến cấu hình mobile

| Biến | Mặc định | Ý nghĩa |
| --- | --- | --- |
| `API_BASE_URL` | `http://10.0.2.2:8080` | Origin backend, khai báo trong `lib/core/config/env_config.dart` |
| `APP_ENV` | `development` | Phân vùng lưu trữ cookie theo môi trường và origin; không tự đổi URL backend |

Ví dụ thêm `--dart-define=APP_ENV=staging` vào lệnh chạy để tách phiên staging. Cookie đăng nhập và CSRF header được tầng mạng quản lý tự động. Không cần nhập token thủ công hoặc đưa secret backend vào mobile.

## 5. Kiểm tra mã nguồn

Chạy tại thư mục gốc repo mobile:

```sh
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
```

Lệnh format trên chỉ kiểm tra; dùng `dart format lib test integration_test` khi cần định dạng lại. `flutter test` chạy bộ unit/widget test mặc định. Các bài trong `integration_test/` cần thiết bị và điều kiện riêng; đọc phần thiết lập của từng bài trước khi chạy. Unit/widget test thành công không thay thế kiểm tra API, camera và thanh toán trên thiết bị thật.

## 6. Tạo APK để thử trên Android

Tạo **APK debug** để chia sẻ nội bộ, thay URL bằng backend thiết bị nhận APK có thể truy cập:

```sh
flutter build apk --debug --dart-define=API_BASE_URL=https://api.example.com
```

File đầu ra: `build/app/outputs/flutter-apk/app-debug.apk`. URL backend được đóng vào APK; đổi URL cần build lại. Không dùng địa chỉ emulator `10.0.2.2` cho APK gửi đến điện thoại người khác.

Cấu hình hiện tại chưa sẵn sàng để phát hành store: build release còn dùng debug signing, và quyền `INTERNET` chỉ có trong manifest debug/profile. Cần hoàn thiện cấu hình release trước khi phát hành bản production.

## 7. Lỗi thường gặp

| Hiện tượng | Cách kiểm tra |
| --- | --- |
| Không nhận lệnh `flutter` | Thêm thư mục `flutter/bin` vào `PATH`, mở lại terminal |
| `flutter pub get` báo SDK không phù hợp | Kiểm tra `flutter --version` và yêu cầu SDK trong `pubspec.lock` ở mục 1 |
| Không thấy thiết bị | Chạy `flutter devices`, mở emulator hoặc kiểm tra USB debugging/cấp quyền kết nối |
| Timeout / connection refused | Kiểm tra backend đang chạy, đúng port/IP, cùng Wi-Fi, firewall và địa chỉ lắng nghe của backend |
| URL không hợp lệ hoặc API sai đường dẫn | Bỏ `/api` và mọi path khỏi `API_BASE_URL` |
| HTTP/ATS/cleartext bị chặn | Xem mục 3; ưu tiên URL HTTPS hợp lệ, kiểm tra cả URL chuyển hướng thanh toán |
| Đăng nhập không giữ phiên | Kiểm tra cấu hình cookie của backend, HTTP/HTTPS và đúng môi trường/URL; đăng nhập lại sau khi đổi môi trường |
| Camera không quét được | Cấp quyền camera và thử trên thiết bị thật; kiểm tra tài khoản Staff cùng sự kiện được phân công |

## Cấu trúc chính

```text
lib/
  main.dart       # Entry point và khôi phục phiên
  app/            # App và điều hướng
  core/           # Cấu hình, network, storage, theme, tiện ích chung
  features/       # Các tính năng theo domain
assets/           # Font, icon, ảnh
test/             # Unit/widget tests
integration_test/ # Kiểm thử tích hợp trên thiết bị
android/          # Cấu hình Android
ios/              # Cấu hình iOS
```
