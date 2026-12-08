import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/screens/session_controls.dart';
import '../../../events/presentation/widgets/event_image.dart';
import 'profile_scaffold.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  Widget build(BuildContext context) => ProfileScaffold(
      embedded: embedded,
      title: 'Tài khoản',
      builder: (s) {
        final p = s.profile!;
        Widget link(String label, IconData icon, AppRoute route) => ListTile(
            leading: Icon(icon),
            title: Text(label),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.pushNamed(route.name));
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (p.user.avatarUrl != null &&
                                p.user.avatarUrl!.isNotEmpty)
                              ClipOval(
                                  child: SizedBox(
                                      width: AppSpacing.xl * 2,
                                      height: AppSpacing.xl * 2,
                                      child: EventImage(url: p.user.avatarUrl)))
                            else
                              const CircleAvatar(
                                  radius: AppSpacing.xl,
                                  child: Icon(Icons.person_outline,
                                      size: AppSpacing.heroIcon)),
                            const SizedBox(height: AppSpacing.md),
                            Text(p.user.fullName,
                                style:
                                    Theme.of(context).textTheme.headlineMedium),
                            Text(p.user.email),
                            Text(p.user.phone ?? 'Chưa có số điện thoại'),
                            const SizedBox(height: AppSpacing.sm),
                            StatusBadge(
                                label: switch (p.user.role) {
                                  UserRole.customer => 'Khách hàng',
                                  UserRole.staff => 'Nhân viên',
                                  UserRole.organizer => 'Nhà tổ chức',
                                  UserRole.admin => 'Quản trị viên',
                                  _ => 'Tài khoản'
                                },
                                tone: StatusTone.neutral),
                            if (p.status != null)
                              Text('Trạng thái: ${p.status}'),
                          ]))),
              const SizedBox(height: AppSpacing.md),
              Text('Hồ sơ cá nhân',
                  style: Theme.of(context).textTheme.titleMedium),
              Card(
                  child: Column(children: [
                link('Chỉnh sửa thông tin cá nhân', Icons.badge_outlined,
                    AppRoute.editProfile),
                const Divider(),
                link('Đổi mật khẩu', Icons.lock_outline, AppRoute.password),
                if (p.user.role != UserRole.staff)
                  link('Trung tâm thông báo', Icons.notifications_outlined,
                      AppRoute.notifications)
              ])),
              const SizedBox(height: AppSpacing.md),
              Card(
                  child: Column(children: [
                if (p.user.role == UserRole.customer) ...[
                  link('Vé của tôi', Icons.confirmation_number_outlined,
                      AppRoute.tickets),
                  link('Lịch sử đặt vé', Icons.history, AppRoute.bookings)
                ],
                if (p.user.role == UserRole.staff)
                  link('Sự kiện phân công', Icons.event_outlined,
                      AppRoute.staffEvents),
                if (p.user.role == UserRole.organizer)
                  link('Ví nhà tổ chức', Icons.account_balance_wallet_outlined,
                      AppRoute.wallet),
                if (p.user.role == UserRole.admin)
                  link('Quản trị sự kiện', Icons.event_note_outlined,
                      AppRoute.adminPending),
              ])),
              const SizedBox(height: AppSpacing.lg),
              const LogoutButton(),
            ]);
      });
}
