import 'package:flutter/material.dart';
import '../../../../../app/theme/app_spacing.dart';

class AdminMetricCard extends StatelessWidget {
  const AdminMetricCard(
      {super.key, required this.label, required this.value, this.description});
  final String label, value;
  final String? description;
  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: '$label: $value${description == null ? '' : '. $description'}',
        excludeSemantics: true,
        child: Card(
            child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: AppSpacing.sm),
            Text(value, style: Theme.of(context).textTheme.titleLarge),
            if (description != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(description!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ]),
        )),
      );
}
