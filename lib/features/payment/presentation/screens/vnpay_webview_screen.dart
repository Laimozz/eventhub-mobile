import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../events/presentation/controllers/event_detail_controller.dart';
import '../controllers/vnpay_payment_controller.dart';

class PaymentWebViewRequest {
  const PaymentWebViewRequest(
      this.url, this.navigate, this.progress, this.failed);
  final String url;
  final bool Function(String) navigate;
  final void Function(int) progress;
  final VoidCallback failed;
}

typedef PaymentWebViewBuilder = Widget Function(PaymentWebViewRequest request);
final paymentWebViewBuilderProvider = Provider<PaymentWebViewBuilder>(
    (ref) => (request) => _NativePaymentWebView(request: request));
final paymentWebViewSupportedProvider = Provider((ref) =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS));

class VnPayWebViewScreen extends ConsumerStatefulWidget {
  const VnPayWebViewScreen({super.key, required this.bookingId});
  final String bookingId;
  @override
  ConsumerState<VnPayWebViewScreen> createState() => _VnPayWebViewScreenState();
}

class _VnPayWebViewScreenState extends ConsumerState<VnPayWebViewScreen>
    with WidgetsBindingObserver {
  late VnPayPaymentController controller;
  bool closing = false, allowPop = false;
  @override
  void initState() {
    super.initState();
    controller = ref.read(vnpayPaymentControllerProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  void _load() {
    Future.microtask(() {
      if (mounted) {
        unawaited(controller.load(parseEventId(widget.bookingId) ?? 0));
      }
    });
  }

  @override
  void didUpdateWidget(covariant VnPayWebViewScreen old) {
    super.didUpdateWidget(old);
    if (old.bookingId != widget.bookingId) {
      controller.interrupt();
      _load();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState value) {
    if (value == AppLifecycleState.paused ||
        value == AppLifecycleState.detached ||
        value == AppLifecycleState.hidden) {
      controller.interrupt(
          'Thanh toán bị gián đoạn. Không tự mở lại hoặc gửi lại yêu cầu.');
    } else if (value == AppLifecycleState.resumed) {
      unawaited(controller
          .load(ref.read(vnpayPaymentControllerProvider).bookingId ?? 0));
    }
  }

  Future<void> close() async {
    if (closing) return;
    closing = true;
    final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Đóng cửa sổ thanh toán?'),
                content: const Text(
                    'Đóng cửa sổ không hủy giao dịch. Kết quả cần được kiểm tra với máy chủ.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Ở lại')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Đóng cửa sổ')),
                ]));
    closing = false;
    if (!mounted || yes != true) return;
    controller.interrupt();
    setState(() => allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(
            '/customer/checkout/${ref.read(vnpayPaymentControllerProvider).bookingId ?? widget.bookingId}');
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.detach();
    // No POST cancellation claim. The durable attempt marker survives disposal.
    // Avoid provider writes during widget-tree disposal (e.g. auth redirect).
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(vnpayPaymentControllerProvider, (old, next) {
      if (next.handoff != null && old?.handoff != next.handoff) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              ref.read(vnpayPaymentControllerProvider).handoff ==
                  next.handoff) {
            context.goNamed(AppRoute.paymentResult.name,
                queryParameters: {'bookingId': '${next.handoff!.bookingId}'});
          }
        });
      }
    });
    final state = ref.watch(vnpayPaymentControllerProvider);
    final supported = ref.watch(paymentWebViewSupportedProvider);
    return PopScope(
        canPop: allowPop,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(close());
        },
        child: Scaffold(
          appBar: AppBar(
              title: const Text('Thanh toán VNPAY'),
              leading: IconButton(
                  tooltip: 'Đóng cửa sổ',
                  onPressed: close,
                  icon: const Icon(Icons.close))),
          body: SafeArea(
              child: Column(children: [
            Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                    'Đơn hàng #${state.bookingId ?? widget.bookingId} — Chưa xác minh thanh toán.')),
            if (state.busy ||
                (state.phase == PaymentPhase.open && state.progress < 100))
              LinearProgressIndicator(
                  value: state.busy ? null : state.progress / 100),
            if (state.phase == PaymentPhase.open &&
                state.attempt != null &&
                supported)
              Expanded(
                  child: ref
                      .watch(
                          paymentWebViewBuilderProvider)(PaymentWebViewRequest(
                      state.attempt!.url,
                      controller.navigate,
                      controller.progress,
                      () => controller.interrupt(
                          'Không thể tải trang thanh toán. Kiểm tra đơn; không gửi lại yêu cầu.'))))
            else
              Expanded(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(children: [
                        if (state.booking != null)
                          Text(
                              'Tổng từ máy chủ: ${formatVnd(state.booking!.total)}'),
                        if (state.message != null) Text(state.message!),
                        if (!supported)
                          const Text(
                              'WebView thanh toán cần Android hoặc iOS. Chưa gửi yêu cầu thanh toán.'),
                        if (state.phase == PaymentPhase.ready)
                          AppButton(
                              label: 'Mở cổng VNPAY',
                              onPressed: supported ? controller.start : null),
                        if (!state.busy)
                          TextButton(
                              onPressed: () => context.goNamed(
                                      AppRoute.paymentResult.name,
                                      queryParameters: {
                                        'bookingId':
                                            '${state.bookingId ?? widget.bookingId}'
                                      }),
                              child: const Text('Xem kết quả thanh toán')),
                        if (!state.busy)
                          AppButton(
                              label: 'Kiểm tra đơn hiện có',
                              onPressed: () => controller.load(
                                  state.bookingId ??
                                      parseEventId(widget.bookingId) ??
                                      0)),
                      ]))),
          ])),
        ));
  }
}

class _NativePaymentWebView extends StatefulWidget {
  const _NativePaymentWebView({required this.request});
  final PaymentWebViewRequest request;
  @override
  State<_NativePaymentWebView> createState() => _NativePaymentWebViewState();
}

class _NativePaymentWebViewState extends State<_NativePaymentWebView> {
  WebViewController? web;
  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      // Native WebView cookies are separate from Dio's API jar. Start a clean
      // gateway session rather than inheriting another local user's bank page.
      await WebViewCookieManager().clearCookies();
      if (!mounted) return;
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(NavigationDelegate(
          onSslAuthError: (error) {
            unawaited(error.cancel());
            if (mounted) widget.request.failed();
          },
          onProgress: (value) {
            if (mounted) widget.request.progress(value);
          },
          onNavigationRequest: (request) =>
              mounted && widget.request.navigate(request.url)
                  ? NavigationDecision.navigate
                  : NavigationDecision.prevent,
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame != false) {
              widget.request.failed();
            }
          },
          onHttpError: (_) {
            if (mounted) widget.request.failed();
          }));
      if (!mounted) return;
      setState(() => web = controller);
      // Never copy the API cookie jar, auth headers or session tokens here.
      await controller.loadRequest(Uri.parse(widget.request.url));
    } catch (_) {
      if (mounted) widget.request.failed();
    }
  }

  @override
  Widget build(BuildContext context) => web == null
      ? const Center(child: CircularProgressIndicator())
      : WebViewWidget(controller: web!);
}
