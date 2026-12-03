import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../controllers/auth_controller.dart';

class LogoutButton extends ConsumerWidget {
  const LogoutButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => AppButton(
      label: 'Đăng xuất',
      variant: AppButtonVariant.destructive,
      leading: const Icon(Icons.logout),
      isLoading: ref.watch(logoutOutcomeProvider)?.busy ?? false,
      onPressed: () {
        ref.read(authControllerProvider.notifier).logout();
        context.goNamed(AppRoute.home.name);
      });
}

class SessionRecoveryScreen extends ConsumerWidget {
  const SessionRecoveryScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
      body: SafeArea(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(children: [
                EmptyStateWidget(
                    title: 'Chưa thể xác minh phiên',
                    message:
                        'Kiểm tra kết nối và thử lại. Thông tin đăng nhập vẫn được giữ an toàn.',
                    action: AppButton(
                        label: 'Thử lại',
                        onPressed: () {
                          ref
                              .read(authControllerProvider.notifier)
                              .restoreSession(retryStorage: true);
                        })),
                AppButton(
                    label: 'Khám phá sự kiện',
                    variant: AppButtonVariant.text,
                    onPressed: () => context.goNamed(AppRoute.home.name)),
                const LogoutButton(),
              ]))));
}

/// Survives navigation caused by logout, so failure is not lost with its button.
class SessionNotice extends ConsumerWidget {
  const SessionNotice({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outcome = ref.watch(logoutOutcomeProvider);
    final message = outcome?.message;
    if (message == null) return child;
    return Column(children: [
      Material(
          child: SafeArea(
              bottom: false,
              child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(children: [
                    Semantics(liveRegion: true, child: Text(message)),
                    if (!outcome!.busy)
                      AppButton(
                          label: outcome.cookiesCleared
                              ? 'Đã hiểu'
                              : 'Thử xóa phiên lại',
                          variant: AppButtonVariant.text,
                          onPressed: () {
                            if (outcome.cookiesCleared) {
                              ref.read(logoutOutcomeProvider.notifier).state =
                                  null;
                            } else {
                              ref
                                  .read(authControllerProvider.notifier)
                                  .logout();
                            }
                          }),
                  ])))),
      Expanded(child: child),
    ]);
  }
}
