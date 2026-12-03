import 'package:flutter/material.dart';
import '../../../../app/theme/app_spacing.dart';

/// Home uses navigation callbacks; Explore can supply filter selection in009.
class CategoryChip extends StatelessWidget {
  const CategoryChip(
      {super.key,
      required this.label,
      required this.onSelected,
      this.selected = false,
      this.icon = Icons.category_outlined});
  final String label;
  final bool selected;
  final IconData icon;
  final VoidCallback onSelected;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
      child: ChoiceChip(
          showCheckmark: false,
          label: Text(label),
          selected: selected,
          avatar: Icon(icon, size: AppSpacing.iconSmall),
          onSelected: (_) => onSelected()));
}
