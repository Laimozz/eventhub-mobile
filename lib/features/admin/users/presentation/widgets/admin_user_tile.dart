import 'package:flutter/material.dart';
import '../../../../../app/theme/app_spacing.dart';
import '../../../../../core/widgets/app_button.dart';
import '../../../../../core/widgets/status_badge.dart';
import '../../domain/models/admin_user.dart';

class AdminUserTile extends StatelessWidget {
  const AdminUserTile({super.key, required this.user, required this.onOpen});
  final AdminUser user;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) => Card(
          child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(user.name, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          Text(user.email),
          Text(user.phone?.isNotEmpty == true
              ? user.phone!
              : 'Chưa có số điện thoại'),
          const SizedBox(height: AppSpacing.sm),
          Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
            StatusBadge(label: adminRoleLabel(user.role)),
            StatusBadge(
                label: user.statusLabel,
                tone: user.status == 'ACTIVE'
                    ? StatusTone.success
                    : user.status == 'LOCKED'
                        ? StatusTone.error
                        : StatusTone.neutral),
          ]),
          const SizedBox(height: AppSpacing.sm),
          AppButton(
              label: 'Xem tài khoản',
              onPressed: onOpen,
              variant: AppButtonVariant.outlined),
        ]),
      ));
}
