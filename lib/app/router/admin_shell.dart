import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../../features/notifications/presentation/widgets/notification_bell.dart';
import 'route_names.dart';

/// A single disposable shell, without retained branches across account changes.
class AdminShell extends StatelessWidget {
  const AdminShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;
  static const tabs = [
    AppRoute.adminPending,
    AppRoute.adminStatistics,
    AppRoute.adminWithdrawals,
    AppRoute.adminMore
  ];
  static const icons = [
    Icons.event_note_outlined,
    Icons.bar_chart_outlined,
    Icons.account_balance_wallet_outlined,
    Icons.more_horiz
  ];

  @override
  Widget build(BuildContext context) {
    final route = AppRoute.match(location);
    final selected = switch (route) {
      AppRoute.adminPending || AppRoute.adminReview => 0,
      AppRoute.adminStatistics => 1,
      AppRoute.adminWithdrawals || AppRoute.adminWithdrawal => 2,
      _ => 3,
    };
    final parent = switch (route) {
      AppRoute.adminReview => AppRoute.adminPending,
      AppRoute.adminWithdrawal => AppRoute.adminWithdrawals,
      AppRoute.adminUsers || AppRoute.adminCategories => AppRoute.adminMore,
      _ => null,
    };
    return NotificationLifecycle(
        child: Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: parent == null
            ? null
            : IconButton(
                tooltip: 'Quay lại',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.goNamed(parent.name)),
        title: const Text('Quản trị',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        foregroundColor: AppColors.primary,
        actions: const [NotificationBell()],
      ),
      body: child,
      bottomNavigationBar: SafeArea(
          top: false,
          child: Material(
              color: AppColors.surface,
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (var i = 0; i < tabs.length; i++)
                  Expanded(
                      child: Semantics(
                          selected: selected == i,
                          button: true,
                          label: tabs[i].label,
                          child: InkWell(
                              onTap: () => context.goNamed(tabs[i].name),
                              child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                      minHeight: AppSpacing.touchTarget),
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: AppSpacing.sm,
                                          horizontal: AppSpacing.xs),
                                      child: ExcludeSemantics(
                                          child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                            Icon(icons[i],
                                                color: selected == i
                                                    ? AppColors.primary
                                                    : AppColors
                                                        .onSurfaceVariant),
                                            const SizedBox(
                                                height: AppSpacing.xs),
                                            Text(tabs[i].label,
                                                textAlign: TextAlign.center,
                                                style: AppTextStyles.labelSm
                                                    .copyWith(
                                                        color: selected == i
                                                            ? AppColors.primary
                                                            : AppColors
                                                                .onSurfaceVariant)),
                                          ])))))))
              ]))),
    ));
  }
}
