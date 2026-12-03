import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/qr_payload_parser.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/staff_repository_impl.dart';
import '../../domain/models/staff_check_in_result.dart';
import '../../domain/models/staff_event_detail.dart';
import 'staff_event_detail_controller.dart';
import 'staff_events_controller.dart';

enum ScanPhase {
  idle,
  scanning,
  paused,
  submitting,
  success,
  rejected,
  unknown,
  cameraError
}

class QrScanState {
  const QrScanState(this.phase, {this.code, this.message = '', this.result});
  final ScanPhase phase;
  final String? code;
  final String message;
  final StaffCheckInResult? result;
}

// Retain in-memory operation outcome across route pop/re-entry; clear on session
// change. A camera frame must never turn an UNKNOWN mutation into a retry.
final qrScanControllerProvider =
    NotifierProvider.family<QrScanController, QrScanState, int>(
        QrScanController.new);

class QrScanController extends FamilyNotifier<QrScanState, int> {
  int _generation = 0;
  bool _alive = false;
  CancelToken? _token;
  final _submitted = <String>{};
  final _uncertain = <String>{};
  @override
  QrScanState build(int arg) {
    _alive = true;
    ref.watch(authControllerProvider);
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    _generation++;
    _token?.cancel();
    _submitted.clear();
    _uncertain.clear();
    ref.onDispose(() {
      _alive = false;
      _generation++;
      _token?.cancel();
    });
    return const QrScanState(ScanPhase.idle);
  }

  bool get _authorized {
    final a = ref.read(authControllerProvider);
    return a.isAuthenticated && a.user?.role == UserRole.staff;
  }

  void start() {
    if (!_authorized || state.phase == ScanPhase.submitting) return;
    validateStaffEventId(arg);
    state = const QrScanState(ScanPhase.scanning,
        message:
            'Đưa một mã QR vé vào khung. Mã đã gửi trong phiên này sẽ không được gửi lại.');
  }

  void pause() {
    if (state.phase == ScanPhase.scanning) {
      state = const QrScanState(ScanPhase.paused,
          message: 'Camera đã tạm dừng. Bấm tiếp tục để quét.');
    }
  }

  void leave() {
    if (!_alive) return;
    if (state.phase == ScanPhase.submitting) {
      if (state.code != null) _uncertain.add(state.code!);
      _generation++;
      _token?.cancel();
      state = QrScanState(ScanPhase.unknown,
          code: state.code,
          message:
              'Đã rời màn hình khi yêu cầu đang gửi. Kết quả chưa rõ; không gửi lại mã này.');
    } else {
      pause();
    }
  }

  void cameraError(bool denied) {
    if (!_authorized ||
        ![ScanPhase.scanning, ScanPhase.paused].contains(state.phase)) {
      return;
    }
    state = QrScanState(ScanPhase.cameraError,
        message: denied
            ? 'Chưa có quyền camera. Nếu đã từ chối hoặc không còn hộp cấp quyền, mở Settings của thiết bị và cho phép Camera; sau đó quay lại và thử lại.'
            : 'Camera không khả dụng. Hãy kiểm tra thiết bị hoặc dùng tra cứu thủ công.');
  }

  Future<void> detect(String? raw) async {
    if (!_authorized || state.phase != ScanPhase.scanning) return;
    final kind = QrPayloadParser.classify(raw);
    if (kind != QrPayloadKind.ticketCode) {
      state = QrScanState(ScanPhase.rejected,
          message: kind == QrPayloadKind.legacyWebToken
              ? 'QR Web dạng UUID chưa được hỗ trợ. Dùng mã EH đầy đủ in trên vé; tra cứu thủ công sẽ có ở TASK-020.'
              : 'Mã QR không hợp lệ. Chỉ hỗ trợ mã vé EH và 32 ký tự hex.');
      return;
    }
    final code = raw!;
    if (_submitted.contains(code)) {
      state = QrScanState(
          _uncertain.contains(code) ? ScanPhase.unknown : ScanPhase.rejected,
          code: code,
          message:
              'Mã này đã được gửi trong phiên. Không gửi lại; kiểm tra trạng thái vé với ban tổ chức.');
      return;
    }
    _submitted.add(code);
    final generation = _generation;
    final auth = ref.read(authControllerProvider);
    final token = _token = CancelToken();
    state = QrScanState(ScanPhase.submitting,
        code: code, message: 'Đang xác thực với máy chủ…');
    try {
      final result = await ref
          .read(staffRepositoryProvider)
          .checkIn(arg, code, cancelToken: token);
      if (generation != _generation ||
          token.isCancelled ||
          !identical(auth, ref.read(authControllerProvider))) {
        return;
      }
      if (result.ticketCode != code) {
        throw const FormatException('Mismatched ticket');
      }
      state = QrScanState(
          result.success ? ScanPhase.success : ScanPhase.rejected,
          code: code,
          message: result.message,
          result: result);
      ref.invalidate(staffTicketStatsProvider(arg));
      ref.invalidate(staffEventDetailControllerProvider(arg));
      ref.invalidate(staffEventsControllerProvider);
    } catch (error) {
      if (generation != _generation ||
          token.isCancelled ||
          !identical(auth, ref.read(authControllerProvider))) {
        return;
      }
      final rejected = error is ServerException &&
          [400, 401, 403, 404, 409].contains(error.status);
      if (!rejected) _uncertain.add(code);
      state = QrScanState(rejected ? ScanPhase.rejected : ScanPhase.unknown,
          code: code,
          message: rejected
              ? 'HTTP ${error.status}: ${error.message}'
              : 'Chưa rõ kết quả: yêu cầu có thể đã được xử lý. Không quét lại mã này. API hiện không tra cứu trực tiếp theo mã; liên hệ ban tổ chức để kiểm tra vé.');
    }
  }
}
