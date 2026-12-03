import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'features/auth/presentation/controllers/auth_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const EventHubBootstrap());
}

/// Owns the provider lifetime and starts restoration before the router mounts.
class EventHubBootstrap extends StatefulWidget {
  const EventHubBootstrap({super.key});
  @override
  State<EventHubBootstrap> createState() => _EventHubBootstrapState();
}

class _EventHubBootstrapState extends State<EventHubBootstrap> {
  late final ProviderContainer container;
  @override
  void initState() {
    super.initState();
    container = ProviderContainer();
    unawaited(container.read(authControllerProvider.notifier).restoreSession());
  }

  @override
  void dispose() {
    container.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UncontrolledProviderScope(
      container: container, child: const EventHubApp());
}
