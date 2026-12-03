final class EventCategory {
  const EventCategory({required this.id, required this.name, this.description});
  final int id;
  final String name;
  final String? description;
  factory EventCategory.fromJson(Map<String, dynamic> json) {
    if (json['id'] is! int ||
        (json['id'] as int) <= 0 ||
        json['name'] is! String ||
        (json['name'] as String).trim().isEmpty ||
        (json['description'] != null && json['description'] is! String)) {
      throw const FormatException('Invalid category');
    }
    return EventCategory(
        id: json['id'] as int,
        name: json['name'] as String,
        description: json['description'] as String?);
  }
}
