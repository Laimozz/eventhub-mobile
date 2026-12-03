import 'dart:convert';
import '../utils/money.dart';

/// Fractional/exponent/oversized JSON numbers retain their original digits.
/// Ordinary integer IDs remain int. DTOs explicitly convert monetary fields.
final class JsonNumber {
  JsonNumber(String value) : lexeme = value {
    if (!RegExp(r'^-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?$')
        .hasMatch(value)) {
      throw const FormatException('Invalid JSON number');
    }
  }
  final String lexeme;
}

Money moneyFromJson(Object? value) {
  if (value is JsonNumber) return Money.parse(value.lexeme);
  if (value is int) return Money.parse(value.toString());
  throw const FormatException('Expected an exact JSON monetary number');
}

Object? decodeLosslessJson(String source) => _Parser(source).decode();

/// Emits Money as a JSON number, never a quoted amount or binary float.
String encodeLosslessJson(Object? value) {
  if (value is Money) return value.toDecimalString();
  if (value is JsonNumber) return value.lexeme;
  if (value is List) return '[${value.map(encodeLosslessJson).join(',')}]';
  if (value is Map) {
    return '{${value.entries.map((entry) {
      if (entry.key is! String) {
        throw const FormatException('JSON keys must be strings');
      }
      return '${jsonEncode(entry.key)}:${encodeLosslessJson(entry.value)}';
    }).join(',')}}';
  }
  return jsonEncode(value);
}

final class _Parser {
  _Parser(this.source);
  final String source;
  int index = 0;
  static final _number = RegExp(r'-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?');

  Never invalid() => throw const FormatException('Invalid JSON response');
  void whitespace() {
    while (index < source.length &&
        const [32, 9, 10, 13].contains(source.codeUnitAt(index))) {
      index++;
    }
  }

  bool take(String character) {
    whitespace();
    if (index < source.length && source[index] == character) {
      index++;
      return true;
    }
    return false;
  }

  Object? decode() {
    final result = value(0);
    whitespace();
    if (index != source.length) invalid();
    return result;
  }

  String string() {
    whitespace();
    final start = index;
    if (!take('"')) invalid();
    while (index < source.length) {
      final character = source[index++];
      if (character == '\\') {
        index++;
      } else if (character == '"') {
        return jsonDecode(source.substring(start, index)) as String;
      }
    }
    return invalid();
  }

  Object? value(int depth) {
    if (depth > 128) invalid();
    whitespace();
    if (index == source.length) invalid();
    if (source[index] == '"') return string();
    if (take('{')) {
      final result = <String, Object?>{};
      if (take('}')) return result;
      do {
        final key = string();
        if (!take(':')) invalid();
        result[key] = value(depth + 1);
      } while (take(','));
      if (!take('}')) invalid();
      return result;
    }
    if (take('[')) {
      final result = <Object?>[];
      if (take(']')) return result;
      do {
        result.add(value(depth + 1));
      } while (take(','));
      if (!take(']')) invalid();
      return result;
    }
    for (final literal in const ['true', 'false', 'null']) {
      if (source.startsWith(literal, index)) {
        index += literal.length;
        return literal == 'null' ? null : literal == 'true';
      }
    }
    final match = _number.matchAsPrefix(source, index);
    if (match == null) invalid();
    index = match.end;
    final token = match[0]!;
    return int.tryParse(token) ?? JsonNumber(token);
  }
}
