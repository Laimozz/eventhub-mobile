/// Local invalidation is immediate; durable erasure and server acknowledgement
/// are separate facts, especially when the network or secure storage fails.
class LogoutOutcome {
  const LogoutOutcome(
      {this.busy = false,
      this.cookiesCleared = false,
      this.serverAcknowledged = false});
  final bool busy;
  final bool cookiesCleared;
  final bool serverAcknowledged;
  String? get message => busy
      ? 'Đang đăng xuất…'
      : !cookiesCleared
          ? 'Phiên đã bị chặn, nhưng chưa xóa được dữ liệu đăng nhập an toàn. Vui lòng thử lại trước khi đóng ứng dụng.'
          : !serverAcknowledged
              ? 'Đã đăng xuất trên thiết bị. Chưa xác nhận được việc thu hồi phiên trên máy chủ.'
              : null;
}
