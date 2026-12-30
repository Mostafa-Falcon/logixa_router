import 'package:logixa_router/src/matching/route_match.dart';

/// Bidirectional typed codec for path or query parameters without mandatory
/// code generation.
abstract class LxRouteParam<T> {
  /// Creates a typed parameter codec bound to parameter [name].
  const LxRouteParam(this.name);

  /// Parameter key in path patterns (`:id`) or query strings (`?page=2`).
  final String name;

  /// Optional regex constraint suggested when declaring `LxRoute.constraints`.
  String? get constraintPattern => null;

  /// Decodes a raw string [raw] into [T], or returns `null` when invalid.
  T? decode(String? raw);

  /// Encodes a typed [value] into its unencoded wire string representation.
  String encode(T value);

  /// Reads and decodes this parameter from [match] (checking path parameters
  /// first, then query parameters).
  T? fromMatch(LxRouteMatch match) =>
      decode(match.pathParameters[name] ?? match.queryParameters[name]);

  /// Reads this parameter from [match], throwing [FormatException] if missing
  /// or invalid.
  T requireFromMatch(LxRouteMatch match) {
    final raw = match.pathParameters[name] ?? match.queryParameters[name];
    final decoded = decode(raw);
    if (decoded == null) {
      throw FormatException(
        'Missing or invalid parameter "$name" (got ${raw ?? 'null'}).',
        raw ?? '',
      );
    }
    return decoded;
  }
}

/// Typed `String` route parameter codec.
class LxStringParam extends LxRouteParam<String> {
  /// Creates a string parameter codec for [name].
  const LxStringParam(super.name, {this.allowEmpty = false});

  /// Whether an empty string is accepted as valid.
  final bool allowEmpty;

  @override
  String? decode(String? raw) {
    if (raw == null) return null;
    if (!allowEmpty && raw.isEmpty) return null;
    return raw;
  }

  @override
  String encode(String value) => value;
}

/// Typed integer route parameter codec with optional signed/positive pattern.
class LxIntParam extends LxRouteParam<int> {
  /// Creates an integer parameter codec for [name].
  const LxIntParam(super.name, {this.nonNegativeOnly = false});

  /// Whether only non-negative integers (`0`, `1`, ...) are valid.
  final bool nonNegativeOnly;

  @override
  String get constraintPattern => nonNegativeOnly ? r'\d+' : r'-?\d+';

  @override
  int? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parsed = int.tryParse(raw);
    if (parsed == null) return null;
    if (nonNegativeOnly && parsed < 0) return null;
    return parsed;
  }

  @override
  String encode(int value) => value.toString();
}

/// Typed floating-point route parameter codec rejecting `NaN` and infinities.
class LxDoubleParam extends LxRouteParam<double> {
  /// Creates a finite double parameter codec for [name].
  const LxDoubleParam(super.name);

  @override
  String get constraintPattern => r'-?\d+(?:\.\d+)?';

  @override
  double? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parsed = double.tryParse(raw);
    if (parsed == null || !parsed.isFinite) return null;
    return parsed;
  }

  @override
  String encode(double value) => value.toString();
}

/// Typed boolean route parameter codec (`true`/`1`/`yes` vs `false`/`0`/`no`).
class LxBoolParam extends LxRouteParam<bool> {
  /// Creates a boolean parameter codec for [name].
  const LxBoolParam(super.name);

  @override
  bool? decode(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null) return null;
    if (normalized == 'true' || normalized == '1' || normalized == 'yes') {
      return true;
    }
    if (normalized == 'false' || normalized == '0' || normalized == 'no') {
      return false;
    }
    return null;
  }

  @override
  String encode(bool value) => value ? 'true' : 'false';
}

/// Typed [Enum] route parameter codec mapped by `Enum.name`.
class LxEnumParam<E extends Enum> extends LxRouteParam<E> {
  /// Creates an enum parameter codec for [name] across [values].
  const LxEnumParam(super.name, this.values);

  /// Permitted enum values.
  final List<E> values;

  @override
  E? decode(String? raw) {
    if (raw == null) return null;
    for (final item in values) {
      if (item.name == raw) return item;
    }
    return null;
  }

  @override
  String encode(E value) => value.name;
}
