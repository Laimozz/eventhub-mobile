import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../controllers/notifications_controller.dart';

class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final count = notificationsAllowed(auth)
        ? ref.watch(unreadCountProvider).asData?.value
        : null;
    return IconButton(
        tooltip: count == null ? 'Thông báo' : 'Thông báo: $count chưa đọc',
        onPressed: () => context.pushNamed(AppRoute.notifications.name),
        icon: Badge(
            isLabelVisible: count != null && count > 0,
            label: Text(count != null && count > 99 ? '99+' : '${count ?? 0}'),
            child: const Icon(Icons.notifications_outlined)));
  }
}

/// Lifecycle only; polling belongs to the auto-disposed count provider and runs
/// only while a supported role has a mounted count consumer.
class NotificationLifecycle extends ConsumerStatefulWidget {
  const NotificationLifecycle({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<NotificationLifecycle> createState() =>
      _NotificationLifecycleState();
}

class _NotificationLifecycleState extends ConsumerState<NotificationLifecycle>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final state = WidgetsBinding.instance.lifecycleState;
        ref.read(notificationForegroundProvider.notifier).state =
            state == null || state == AppLifecycleState.resumed;
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref.read(notificationForegroundProvider.notifier).state =
        state == AppLifecycleState.resumed;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
