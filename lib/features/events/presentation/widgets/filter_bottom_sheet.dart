import 'package:flutter/material.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../domain/models/category.dart';
import '../../domain/models/event_filter.dart';
import 'category_chip.dart';

class FilterBottomSheet extends StatefulWidget {
  const FilterBottomSheet(
      {super.key, required this.filter, required this.categories});
  final EventFilter filter;
  final List<EventCategory> categories;
  @override
  State<FilterBottomSheet> createState() => _FilterBottomSheetState();
}

class _FilterBottomSheetState extends State<FilterBottomSheet> {
  late final TextEditingController _city =
      TextEditingController(text: widget.filter.city);
  late int? _category = widget.filter.categoryId;
  late DateTime? _from = widget.filter.fromDate, _to = widget.filter.toDate;
  @override
  void dispose() {
    _city.dispose();
    super.dispose();
  }

  Future<void> _dates() async {
    DateTime calendar(DateTime utc) {
      final d = utc.add(const Duration(hours: 7));
      return DateTime(d.year, d.month, d.day);
    }

    final result = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
        initialDateRange: _from != null && _to != null
            ? DateTimeRange(start: calendar(_from!), end: calendar(_to!))
            : null);
    if (result != null && mounted) {
      setState(() {
        _from = EventFilter.dayStart(result.start);
        _to = EventFilter.dayEnd(result.end);
      });
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
      child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Expanded(
                          child: Text('Bộ lọc sự kiện',
                              style: AppTextStyles.headlineSm)),
                      IconButton(
                          tooltip: 'Đóng bảng lọc',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close))
                    ]),
                    const SizedBox(height: AppSpacing.md),
                    const Text('Địa điểm & Thành phố',
                        style: AppTextStyles.labelLg),
                    Wrap(spacing: AppSpacing.sm, children: [
                      for (final city in [
                        'TP. Hồ Chí Minh',
                        'Hà Nội',
                        'Đà Nẵng'
                      ])
                        CategoryChip(
                            label: city,
                            selected: _city.text == city,
                            onSelected: () => setState(() => _city.text = city),
                            icon: Icons.location_city)
                    ]),
                    TextField(
                        controller: _city,
                        decoration: const InputDecoration(
                            labelText: 'Thành phố khác (tên đầy đủ)'),
                        onChanged: (_) => setState(() {})),
                    const SizedBox(height: AppSpacing.lg),
                    const Text('Thể loại sự kiện',
                        style: AppTextStyles.labelLg),
                    Wrap(spacing: AppSpacing.sm, children: [
                      CategoryChip(
                          label: 'Tất cả',
                          selected: _category == null,
                          onSelected: () => setState(() => _category = null)),
                      for (final category in widget.categories)
                        CategoryChip(
                            label: category.name,
                            selected: _category == category.id,
                            onSelected: () =>
                                setState(() => _category = category.id)),
                    ]),
                    const SizedBox(height: AppSpacing.lg),
                    const Text('Mốc thời gian diễn ra (GMT+7)',
                        style: AppTextStyles.labelLg),
                    TextButton.icon(
                        onPressed: _dates,
                        icon: const Icon(Icons.date_range),
                        label: Text(_from == null
                            ? 'Chọn khoảng ngày'
                            : '${formatGmt7(_from!, pattern: 'dd/MM/yyyy')} → ${formatGmt7(_to!, pattern: 'dd/MM/yyyy')}')),
                    if (_from != null)
                      TextButton(
                          onPressed: () => setState(() {
                                _from = null;
                                _to = null;
                              }),
                          child: const Text('Xóa khoảng ngày')),
                    const SizedBox(height: AppSpacing.md),
                    const Text('Mức giá tối đa: chưa được API hỗ trợ.',
                        style: AppTextStyles.bodySm),
                    const SizedBox(height: AppSpacing.lg),
                    AppButton(
                        label: 'Áp dụng',
                        onPressed: () => Navigator.pop(
                            context,
                            EventFilter(
                                search: widget.filter.search,
                                categoryId: _category,
                                city: _city.text.trim().isEmpty
                                    ? null
                                    : _city.text.trim(),
                                fromDate: _from,
                                toDate: _to))),
                    TextButton(
                        onPressed: () =>
                            Navigator.pop(context, const EventFilter()),
                        child: const Text('Xóa tất cả bộ lọc')),
                  ]))));
}
