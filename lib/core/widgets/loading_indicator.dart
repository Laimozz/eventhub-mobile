import 'package:flutter/material.dart';
import '../../app/theme/app_spacing.dart';

class LoadingIndicator extends StatelessWidget {
  const LoadingIndicator(
      {super.key, this.label = 'Đang tải', this.fillRegion = false});
  final String label;

  /// Use in a bounded region; false is suitable for inline/list content.
  final bool fillRegion;
  @override
  Widget build(BuildContext context) {
    final indicator = Semantics(
        liveRegion: true,
        child: SizedBox.square(
            dimension: AppSpacing.lg,
            child: CircularProgressIndicator(semanticsLabel: label)));
    return fillRegion ? Center(child: indicator) : indicator;
  }
}
