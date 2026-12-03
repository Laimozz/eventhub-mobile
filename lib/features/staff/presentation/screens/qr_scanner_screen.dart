import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../../app/router/app_route_observer.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../controllers/qr_scan_controller.dart';
import '../controllers/scanner_camera.dart';
import '../controllers/staff_event_detail_controller.dart';
import '../widgets/check_in_result_modal.dart';
import '../widgets/scanner_overlay_widget.dart';

class QrScannerScreen extends ConsumerStatefulWidget {
  const QrScannerScreen({super.key, required this.eventId});
  final int eventId;
  @override
  ConsumerState<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends ConsumerState<QrScannerScreen>
    with WidgetsBindingObserver, RouteAware {
  late final ScannerCamera _camera;
  late final QrScanController _controller;
  late final StreamSubscription<List<String?>> _codes;
  Future<void> _cameraQueue = Future.value();
  bool _disposed = false;
  ModalRoute<void>? _route;
  QrScanController get _scan =>
      ref.read(qrScanControllerProvider(widget.eventId).notifier);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _camera = ref.read(scannerCameraFactoryProvider)();
    _controller = _scan;
    _codes = _camera.codes.listen((codes) {
      if (!_disposed &&
          mounted &&
          _route?.isCurrent == true &&
          codes.isNotEmpty &&
          ref
                  .read(staffEventDetailControllerProvider(widget.eventId))
                  .asData
                  ?.value
                  ?.event
                  .staffStatus ==
              'ACTIVE') {
        unawaited(_scan.detect(codes.first));
      }
    }, onError: (_) {
      if (!_disposed && mounted) _scan.cameraError(false);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = ModalRoute.of(context);
    if (next != _route) {
      appRouteObserver.unsubscribe(this);
      _route = next;
      if (next != null) appRouteObserver.subscribe(this, next);
    }
  }

  void _syncCamera(bool start) {
    _cameraQueue = _cameraQueue.then((_) async {
      if (_disposed) return;
      try {
        if (start &&
            mounted &&
            _route?.isCurrent == true &&
            ref.read(qrScanControllerProvider(widget.eventId)).phase ==
                ScanPhase.scanning) {
          await _camera.start();
          if (_disposed ||
              !mounted ||
              _route?.isCurrent != true ||
              ref.read(qrScanControllerProvider(widget.eventId)).phase !=
                  ScanPhase.scanning) {
            await _camera.stop();
          }
        } else {
          await _camera.stop();
        }
      } catch (e) {
        if (!_disposed && mounted) {
          _scan.cameraError(e is MobileScannerException &&
              e.errorCode == MobileScannerErrorCode.permissionDenied);
        }
      }
    });
  }

  void _pause() {
    if (!_disposed) {
      _scan.pause();
      _syncCamera(false);
    }
  }

  @override
  void didPushNext() {
    // Navigator can notify during its build. Stop transport immediately in the
    // serialized queue, then update Riverpod outside the widget build phase.
    _syncCamera(false);
    unawaited(Future<void>.microtask(() {
      if (!_disposed) _controller.pause();
    }));
  }

  @override
  void didPopNext() {/* Explicit user start only. */}
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _pause();
  }

  @override
  void dispose() {
    unawaited(Future<void>.microtask(_controller.leave));
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    appRouteObserver.unsubscribe(this);
    unawaited(_codes.cancel());
    unawaited(_cameraQueue.then((_) async {
      await _camera.stop();
      await _camera.dispose();
    }).catchError((Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.eventId;
    final state = ref.watch(qrScanControllerProvider(id));
    final detail = ref.watch(staffEventDetailControllerProvider(id));
    ref.listen(staffEventDetailControllerProvider(id), (_, next) {
      if (next.asData?.value?.event.staffStatus != 'ACTIVE') _pause();
    });
    ref.listen(qrScanControllerProvider(id), (previous, next) {
      _syncCamera(next.phase == ScanPhase.scanning);
      if (previous?.phase != next.phase && next.phase == ScanPhase.success) {
        unawaited(HapticFeedback.mediumImpact());
      }
    });
    final ready = detail.asData?.value;
    final result = [ScanPhase.success, ScanPhase.rejected, ScanPhase.unknown]
        .contains(state.phase);
    return Scaffold(
        appBar: AppBar(
            title: Text(ready?.event.eventName ?? 'Quét vé'),
            leading: IconButton(
                tooltip: 'Về chi tiết sự kiện',
                icon: const Icon(Icons.close),
                onPressed: () => context.goNamed(AppRoute.staffEvent.name,
                    pathParameters: {'id': '$id'}))),
        body: SafeArea(
            child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
              Text('Sự kiện #$id'),
              if (detail.isLoading)
                const LoadingIndicator()
              else if (detail.hasError)
                ErrorStateWidget(
                    message: 'Không thể xác minh phân công sự kiện.',
                    onRetry: () {
                      ref.invalidate(staffTicketStatsProvider(id));
                      ref.invalidate(staffEventDetailControllerProvider(id));
                    })
              else if (ready != null) ...[
                const SizedBox(height: AppSpacing.md),
                SizedBox(
                    height: 280,
                    child: Stack(fit: StackFit.expand, children: [
                      ColoredBox(
                          color: AppColors.slateSurface,
                          child: _camera.preview()),
                      const ScannerOverlayWidget()
                    ])),
                const SizedBox(height: AppSpacing.md),
                if (state.phase == ScanPhase.submitting)
                  const LoadingIndicator(label: 'Đang xác thực vé…')
                else if (result)
                  CheckInResultModal(state: state)
                else
                  Text(state.message.isEmpty
                      ? 'Bật camera và căn một mã QR vé trong khung để check-in.'
                      : state.message),
                const SizedBox(height: AppSpacing.md),
                if (ready.event.staffStatus != 'ACTIVE')
                  const Text(
                      'Phân công không ACTIVE. Không bật quét; liên hệ ban tổ chức.'),
                AppButton(
                    label: state.phase == ScanPhase.scanning
                        ? 'Tạm dừng camera'
                        : result
                            ? 'Quét vé khác'
                            : 'Bật / tiếp tục camera',
                    leading: const Icon(Icons.qr_code_scanner),
                    onPressed: state.phase == ScanPhase.submitting ||
                            ready.event.staffStatus != 'ACTIVE'
                        ? null
                        : () {
                            if (state.phase == ScanPhase.scanning) {
                              _pause();
                            } else {
                              _scan.start();
                            }
                          }),
                if (state.phase == ScanPhase.unknown)
                  const Text(
                      'Không gửi lại mã chưa rõ kết quả. Số liệu tổng không đủ xác nhận một vé; cần kiểm tra từng vé với ban tổ chức.'),
              ],
              const SizedBox(height: AppSpacing.sm),
              AppButton(
                  label: 'Tra cứu thủ công',
                  variant: AppButtonVariant.outlined,
                  onPressed: state.phase == ScanPhase.submitting
                      ? null
                      : () {
                          _pause();
                          context.pushNamed(AppRoute.lookup.name,
                              pathParameters: {'id': '$id'});
                        }),
            ])));
  }
}
