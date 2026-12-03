import '../features/notifications/presentation/widgets/notification_bell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'router/app_router.dart';
import 'theme/app_theme.dart';
import '../features/auth/presentation/screens/session_controls.dart';

class EventHubApp extends ConsumerWidget {
  const EventHubApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      routerConfig: ref.watch(appRouterProvider),
      theme: AppTheme.lightTheme,
      builder: (_, child) =>
          NotificationLifecycle(child: SessionNotice(child: child!)),
      title: 'EventHub Mobile',
      debugShowCheckedModeBanner: false,
    );
  }
}
