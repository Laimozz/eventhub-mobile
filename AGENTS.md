# AGENTS.md — Mobile Specific Instructions for Codex

> Hướng dẫn riêng cho các phiên làm việc bên trong dự án `eventhub-mobile/`.

---

## 1. Mục tiêu
Phát triển ứng dụng Flutter Native kết nối với EventHub Backend, tái hiện thiết kế Google Stitch.

## 2. Quy tắc Thực thi của Codex
1. **Luôn đọc `PLANS.md` trước** khi bắt đầu phiên làm việc.
2. **Chọn task kế tiếp** từ `docs/mobile/progress/implementation-status.md` có trạng thái `TODO`.
3. **Đọc kỹ file task tương ứng** tại `docs/mobile/tasks/TASK-XXX-*.md`.
4. **Tuân thủ kiến trúc Feature-First** đã được duyệt tại `docs/mobile/06-mobile-architecture.md`:
   - `core/`: Chứa network, cookie jar, storage, errors, formatters, common widgets.
   - `features/<feature_name>/`: Chứa presentation (screens, controllers), domain (models, repository interfaces), data (repository implementations, API services, DTOs).
5. **Chỉ dùng các thư viện đã được phê duyệt**:
   - `flutter_riverpod`
   - `go_router`
   - `dio` + `dio_cookie_manager` + `cookie_jar`
   - `flutter_secure_storage`
   - `qr_flutter`
   - `mobile_scanner`
   - `webview_flutter`
   - `intl`
6. **Xác thực Cookie & CSRF**:
   - Mọi request mutating (`POST`, `PUT`, `PATCH`, `DELETE`) phải gửi header `X-CSRF-Protection: 1`.
   - Cookie `access_token` và `refresh_token` được quản lý tự động bởi `CookieJar`. Không tự ý chuyển sang Bearer token.
7. **Kiểm tra chất lượng**:
   - Chạy `dart format --set-exit-if-changed lib test integration_test`
   - Chạy `flutter analyze`
   - Chạy `flutter test`
8. **Ghi nhận tiến độ**:
   - Cập nhật file `docs/mobile/progress/implementation-status.md` sang `DONE`.
   - Thêm dòng ghi nhận vào `docs/mobile/progress/verification-log.md`.
9. **Dừng lại sau khi hoàn thành task**:
   - Báo cáo kết quả và bằng chứng thực thi. Không tự ý thực hiện task tiếp theo trong cùng một phiên.

## 3. Phase 3A.6 exception and implementation safety

Phase 3A.6 explicitly authorizes documentation corrections in PLANS.md, docs/mobile/*.md, tasks/*.md, progress/*.md and necessary AGENTS.md conflict fixes. Application source remains read-only; do not start TASK-001 in this phase. Future implementation sessions still execute exactly one task. Read document17 before UI work. Preserve .git, README.md, AGENTS.md and uncommitted user changes; inspect status/diff first. No destructive Git operations, automatic commits or pushes. Dependency baseline is document06 section2 and TASK-001, including path_provider, url_launcher, mocktail and SDK integration_test.
