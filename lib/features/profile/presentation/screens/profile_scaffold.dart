import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/router/redirect_policy.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../auth/presentation/screens/session_controls.dart';
import '../controllers/profile_controller.dart';

/// Shared profile loading/session boundary; form state is disposed on account change.
class ProfileScaffold extends ConsumerWidget {
  const ProfileScaffold(
      {super.key,
      required this.title,
      required this.builder,
      this.embedded = false});
  final bool embedded;
  final String title;
  final Widget Function(ProfileState) builder;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(profileControllerProvider);
    final appBar = AppBar(
        title: Text(title),
        leading: IconButton(
            tooltip: 'Quay lại',
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(landingFor(ref.read(authControllerProvider)));
              }
            }),
        actions: [
          IconButton(
              tooltip: 'Làm mới hồ sơ',
              onPressed: value.isLoading || value.valueOrNull?.busy == true
                  ? null
                  : () =>
                      ref.read(profileControllerProvider.notifier).refresh(),
              icon: const Icon(Icons.refresh))
        ]);
    final body = SafeArea(
        child: value.when(
      loading: () => const LoadingIndicator(),
      error: (e, _) => SingleChildScrollView(
          child: Column(children: [
        e is ServerException && e.status == 404
            ? const EmptyStateWidget(
                title: 'Không tìm thấy hồ sơ',
                message: 'Hồ sơ tài khoản hiện không có sẵn.')
            : ErrorStateWidget(
                message: 'Không tải được hồ sơ.',
                onRetry: () =>
                    ref.read(profileControllerProvider.notifier).refresh()),
        const LogoutButton()
      ])),
      data: (s) => s?.profile == null
          ? const EmptyStateWidget(
              title: 'Chưa có hồ sơ',
              message: 'Vui lòng đăng nhập để xem tài khoản.')
          : SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: KeyedSubtree(
                  key: ValueKey(s!.profile!.user.id), child: builder(s))),
    ));
    return embedded
        ? Column(children: [appBar, Expanded(child: body)])
        : Scaffold(appBar: appBar, body: body);
  }
}

void openProfile(BuildContext context) =>
    context.pushNamed(AppRoute.profile.name);
