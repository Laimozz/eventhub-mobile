import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import 'route_names.dart';

/// One shell for the four Customer tabs. Detail/payment routes use the root
/// navigator; no retained private branch stacks across account transitions.
class ScaffoldWithBottomNav extends StatelessWidget {
  const ScaffoldWithBottomNav(
      {super.key, required this.child, required this.location});
  final Widget child;
  final String location;
  static const tabs = [
    AppRoute.home,
    AppRoute.explore,
    AppRoute.tickets,
    AppRoute.customerProfile
  ];
  static const icons = [
    Icons.home_outlined,
    Icons.explore_outlined,
    Icons.confirmation_number_outlined,
    Icons.person_outline
  ];
  @override
  Widget build(BuildContext context) {
    final selected = tabs.indexWhere((r) => r.path == location);
    return Scaffold(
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
                          selected: i == selected,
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
                                                size: AppSpacing.icon,
                                                color: i == selected
                                                    ? AppColors.primary
                                                    : AppColors
                                                        .onSurfaceVariant),
                                            const SizedBox(
                                                height: AppSpacing.xs),
                                            Text(tabs[i].label,
                                                textAlign: TextAlign.center,
                                                style: AppTextStyles.labelSm
                                                    .copyWith(
                                                        color: i == selected
                                                            ? AppColors.primary
                                                            : AppColors
                                                                .onSurfaceVariant)),
                                          ])))))))
              ]))),
    );
  }
}
