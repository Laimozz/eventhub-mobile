import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';

/// Shared public image behavior for cards, detail hero and seating image.
class EventImage extends StatelessWidget {
  const EventImage({super.key, this.url, this.fit = BoxFit.cover});
  final String? url;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url ?? '');
    final fallback = const ColoredBox(
        color: AppColors.surfaceContainer,
        child: Center(
            child: Icon(Icons.image_outlined,
                size: AppSpacing.heroIcon, color: AppColors.onSurfaceVariant)));
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return fallback;
    }
    // Business images only. No authentication headers or demo images.
    return Image.network(uri.toString(),
        fit: fit,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => fallback,
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : fallback);
  }
}
