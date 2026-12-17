import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../auth/presentation/screens/session_controls.dart';
import '../../reports/admin_report_export_button.dart';

class AdminMoreScreen extends StatelessWidget {
  const AdminMoreScreen({super.key});
  @override
  Widget build(BuildContext context) => SafeArea(
      top: false,
      child: ListView(padding: const EdgeInsets.all(AppSpacing.md), children: [
        Text('Thêm', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: AppSpacing.md),
        Card(
            child: Column(children: [
          for (final (route, icon, label) in [
            (AppRoute.adminUsers, Icons.people_outline, 'Người dùng'),
            (AppRoute.adminCategories, Icons.category_outlined, 'Danh mục'),
            (AppRoute.profile, Icons.person_outline, 'Tài khoản'),
          ])
            ListTile(
                leading: Icon(icon),
                title: Text(label),
                subtitle: route.isAdmin ? const Text('Chưa triển khai') : null,
                trailing: const Icon(Icons.chevron_right),
                onTap: () => route.isAdmin
                    ? context.goNamed(route.name)
                    : context.pushNamed(route.name)),
        ])),
        const SizedBox(height: AppSpacing.lg),
        const AdminReportExportButton(type: 'refunds'),
        const SizedBox(height: AppSpacing.sm),
        const LogoutButton(),
      ]));
}
