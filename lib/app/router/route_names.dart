/// Central route names, paths and access classes. Names are enum.name.
enum RouteAccess {
  public,
  customer,
  staff,
  organizer,
  admin,
  shared,
  notifications,
  system
}

enum AppRoute {
  splash('/', 'Khởi tạo phiên', RouteAccess.system),
  notFound('/not-found', 'Không tìm thấy trang', RouteAccess.system),
  login('/login', 'Đăng nhập', RouteAccess.public),
  register('/register', 'Đăng ký', RouteAccess.public),
  recovery('/recovery', 'Khôi phục phiên', RouteAccess.system),
  unsupported(
      '/unsupported-role', 'Vai trò chưa được hỗ trợ', RouteAccess.system),
  home('/customer/home', 'Trang chủ', RouteAccess.public),
  explore('/customer/explore', 'Khám phá', RouteAccess.public),
  event('/customer/events/:id', 'Chi tiết sự kiện', RouteAccess.public),
  selectTickets(
      '/customer/events/:id/select-tickets', 'Chọn vé', RouteAccess.customer),
  draftCheckout('/customer/checkout/draft/:eventId', 'Xác nhận lựa chọn',
      RouteAccess.customer),
  checkout('/customer/checkout/:bookingId', 'Thanh toán đơn hàng',
      RouteAccess.customer),
  payment('/customer/payment/vnpay-webview', 'Cổng thanh toán',
      RouteAccess.customer),
  paymentResult(
      '/customer/payment/result', 'Kiểm tra thanh toán', RouteAccess.customer),
  tickets('/customer/my-tickets', 'Vé của tôi', RouteAccess.customer),
  bookings('/customer/bookings', 'Lịch sử đặt vé', RouteAccess.customer),
  booking('/customer/bookings/:id', 'Chi tiết đơn hàng', RouteAccess.customer),
  customerProfile('/customer/profile', 'Tài khoản', RouteAccess.customer),
  staffEvents('/staff/events', 'Sự kiện được phân công', RouteAccess.staff),
  staffEvent(
      '/staff/events/:id', 'Chi tiết sự kiện soát vé', RouteAccess.staff),
  scan('/staff/events/:id/scan', 'Quét vé', RouteAccess.staff),
  lookup('/staff/events/:id/lookup', 'Tra cứu vé', RouteAccess.staff),
  wallet('/organizer/wallet', 'Ví', RouteAccess.organizer),
  withdrawal(
      '/organizer/withdrawals/new', 'Yêu cầu rút tiền', RouteAccess.organizer),
  adminRoot('/admin', 'Quản trị', RouteAccess.admin),
  adminPending('/admin/events/pending', 'Chờ duyệt', RouteAccess.admin),
  adminReview(
      '/admin/events/pending/:eventId', 'Hồ sơ sự kiện', RouteAccess.admin),
  adminStatistics('/admin/statistics', 'Thống kê', RouteAccess.admin),
  adminUsers('/admin/users', 'Người dùng', RouteAccess.admin),
  adminCategories('/admin/categories', 'Danh mục', RouteAccess.admin),
  adminWithdrawals('/admin/withdrawals', 'Rút tiền', RouteAccess.admin),
  adminWithdrawal(
      '/admin/withdrawals/:requestId', 'Chi tiết rút tiền', RouteAccess.admin),
  adminMore('/admin/more', 'Thêm', RouteAccess.admin),
  notifications(
      '/common/notifications', 'Thông báo', RouteAccess.notifications),
  profile('/common/profile', 'Hồ sơ', RouteAccess.shared),
  editProfile('/common/profile/edit', 'Chỉnh sửa hồ sơ', RouteAccess.shared),
  password('/common/profile/password', 'Đổi mật khẩu', RouteAccess.shared);

  const AppRoute(this.path, this.label, this.access);
  final String path;
  final String label;
  final RouteAccess access;
  bool get isAuthPage => this == login || this == register;
  bool get isCustomerTab =>
      const [home, explore, tickets, customerProfile].contains(this);
  bool get isPayment => this == payment || this == paymentResult;
  bool get isAdmin => access == RouteAccess.admin;

  static final _id = RegExp(r'^[a-zA-Z0-9_-]+$');
  static AppRoute? match(String path) {
    for (final route in values) {
      final expected = route.path.split('/'), actual = path.split('/');
      if (expected.length != actual.length) continue;
      var matches = true;
      for (var i = 0; i < expected.length; i++) {
        if (expected[i].startsWith(':')
            ? !(route.isAdmin
                ? validAdminId(actual[i])
                : _id.hasMatch(actual[i]))
            : expected[i] != actual[i]) {
          matches = false;
          break;
        }
      }
      if (matches) return route;
    }
    return null;
  }

  static bool validAdminId(String value) =>
      RegExp(r'^[1-9][0-9]*$').hasMatch(value) &&
      (int.tryParse(value) ?? 2147483648) <= 2147483647;
}
