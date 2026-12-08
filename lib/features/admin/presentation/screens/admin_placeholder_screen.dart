import 'package:flutter/material.dart';
import '../../../../app/router/route_names.dart';
import '../../../../core/widgets/empty_state_widget.dart';

/// Route foundation only. No feature repositories, sample records or actions.
class AdminPlaceholderScreen extends StatelessWidget {
  const AdminPlaceholderScreen({super.key, required this.route});
  final AppRoute route;
  @override
  Widget build(BuildContext context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
          child: EmptyStateWidget(
        title: route.label,
        message:
            'Chức năng này chưa được triển khai. Hiện chỉ hỗ trợ điều hướng quản trị.',
      )));
}
