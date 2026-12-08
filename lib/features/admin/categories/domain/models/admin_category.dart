import '../../../../../core/network/lossless_money_json.dart';

Map<String, dynamic> categoryObject(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Invalid category object');
  }
  return value;
}

int _int(Object? value, {int min = 0}) {
  if (value is! int || value < min || value > 2147483647) {
    throw const FormatException('Invalid category integer');
  }
  return value;
}

class AdminCategory {
  AdminCategory.fromJson(Map<String, dynamic> json)
      : id = _int(json['id'], min: 1),
        name = _name(json['name']),
        description = _description(json['description']);
  final int id;
  final String name;
  final String? description;
  static String _name(Object? value) {
    if (value is! String || value.trim().isEmpty) {
      throw const FormatException('Invalid category name');
    }
    return value;
  }

  static String? _description(Object? value) {
    if (value != null && value is! String) {
      throw const FormatException('Invalid category description');
    }
    return value as String?;
  }
}

class AdminCategoryPage {
  AdminCategoryPage.fromJson(Map<String, dynamic> json)
      : page = _int(json['page']),
        pageSize = _int(json['pageSize'], min: 1),
        totalPages = _int(json['totalPages']),
        totalElements = _total(json['totalElements']),
        items = _items(json['items']) {
    if (pageSize > 100 || items.length > pageSize) {
      throw const FormatException('Invalid category page');
    }
  }
  final int page, pageSize, totalPages;
  final BigInt totalElements;
  final List<AdminCategory> items;
  static BigInt _total(Object? value) {
    final text = value is int
        ? '$value'
        : value is JsonNumber
            ? value.lexeme
            : '';
    if (!RegExp(r'^\d+$').hasMatch(text)) {
      throw const FormatException('Invalid category total');
    }
    return BigInt.parse(text);
  }

  static List<AdminCategory> _items(Object? value) {
    if (value is! List) throw const FormatException('Invalid category items');
    return List.unmodifiable(
        value.map((v) => AdminCategory.fromJson(categoryObject(v))));
  }
}

String? categoryFieldError(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return 'Vui lòng nhập trường này.';
  if (text.length > 255) return 'Tối đa 255 ký tự.';
  return null;
}

class SaveAdminCategory {
  SaveAdminCategory(String name, String description)
      : name = name.trim(),
        description = description.trim();
  final String name, description;
  Map<String, String> get body => {'name': name, 'description': description};
  Map<String, String> get errors => {
        for (final entry in body.entries)
          if (categoryFieldError(entry.value) case final String error)
            entry.key: error
      };
}
