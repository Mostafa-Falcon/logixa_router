import 'package:meta/meta.dart';

/// Immutable parsed URI location used during route matching and navigation.
@immutable
class LxRouteLocation {
  /// Creates an immutable parsed location.
  ///
  /// Defensively copies [pathSegments], [queryParameters], and
  /// [queryParametersAll] as unmodifiable collections to uphold the
  /// immutability contract regardless of how callers construct instances.
  LxRouteLocation({
    required this.path,
    required List<String> pathSegments,
    Map<String, String> queryParameters = const <String, String>{},
    Map<String, List<String>>? queryParametersAll,
    this.fragment,
    this.scheme,
    this.host,
    this.port,
  }) : pathSegments = List<String>.unmodifiable(pathSegments),
       queryParametersAll = _freezeQueryAll(
         queryParameters,
         queryParametersAll,
       ),
       queryParameters = _freezeQuerySingle(
         queryParameters,
         queryParametersAll,
       );

  const LxRouteLocation._prevalidated({
    required this.path,
    required this.pathSegments,
    required this.queryParameters,
    required this.queryParametersAll,
  }) : fragment = null,
       scheme = null,
       host = null,
       port = null;

  /// Parses a relative or absolute URI string into a canonical
  /// [LxRouteLocation].
  ///
  /// Throws [FormatException] when [location] is empty or contains malformed
  /// percent encoding.
  factory LxRouteLocation.parse(String location) {
    if (_isFastPlainPath(location)) {
      if (location.length == 1) {
        return const LxRouteLocation._prevalidated(
          path: '/',
          pathSegments: <String>[],
          queryParameters: <String, String>{},
          queryParametersAll: <String, List<String>>{},
        );
      }
      final canonicalPath = location.endsWith('/')
          ? location.substring(0, location.length - 1)
          : location;
      final segments = List<String>.unmodifiable(
        canonicalPath.substring(1).split('/'),
      );
      return LxRouteLocation._prevalidated(
        path: canonicalPath,
        pathSegments: segments,
        queryParameters: const <String, String>{},
        queryParametersAll: const <String, List<String>>{},
      );
    }

    final trimmed = location.trim();
    if (trimmed.isEmpty) {
      throw FormatException('Route location cannot be empty.', location);
    }

    // Collapse multiple leading slashes on relative paths so RFC 3986
    // `Uri.parse` does not misinterpret `//files/...` as host `files`.
    final normalizedInput = trimmed.startsWith('//')
        ? trimmed.replaceFirst(_leadingSlashes, '/')
        : trimmed;
    if (_invalidPercent.hasMatch(normalizedInput)) {
      throw FormatException(
        'Invalid percent-encoding in route location.',
        location,
      );
    }
    final uri = Uri.parse(normalizedInput);
    // Validate query & fragment percent encoding eagerly as well.
    final decodedQueryAll = uri.queryParametersAll;
    final decodedQuerySingle = uri.queryParameters;

    // `Uri.pathSegments` splits on raw `/` BEFORE percent-decoding each
    // segment, preserving `%2F` as `/` inside an individual segment and
    // throwing `FormatException` on invalid percent-encoding.
    final nonEmptySegments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList(growable: false);

    final canonicalPath = nonEmptySegments.isEmpty
        ? '/'
        : '/${nonEmptySegments.map(Uri.encodeComponent).join('/')}';

    return LxRouteLocation(
      path: canonicalPath,
      pathSegments: nonEmptySegments,
      queryParameters: decodedQuerySingle,
      queryParametersAll: decodedQueryAll,
      fragment: uri.fragment.isEmpty ? null : uri.fragment,
      scheme: uri.hasScheme ? uri.scheme : null,
      host: uri.hasAuthority ? uri.host : null,
      port: uri.hasPort ? uri.port : null,
    );
  }

  // Hoisted so the slow-path parse (percent-encoding / dot-segment input)
  // does not allocate these two patterns on every call. The fast path never
  // reaches them, so this only helps non-trivial locations.
  static final RegExp _leadingSlashes = RegExp('^/+');
  static final RegExp _invalidPercent = RegExp('%(?![0-9A-Fa-f]{2})');

  /// Normalized canonical path, always beginning with `/` and containing no
  /// redundant repeated or trailing slashes (except root `/`).
  final String path;

  /// Decoded, non-empty path segments. Percent-encoded slashes (`%2F`) stay
  /// inside a single decoded segment rather than splitting it.
  final List<String> pathSegments;

  /// Single-value view of query parameters (retaining the last value when a
  /// key is repeated, matching Dart `Uri.queryParameters`).
  final Map<String, String> queryParameters;

  /// Multi-value view of query parameters, preserving all repeated values in
  /// appearance order.
  final Map<String, List<String>> queryParametersAll;

  /// Decoded fragment without the leading `#`, if present.
  final String? fragment;

  /// Optional URI scheme when parsed from an absolute deep-link URL.
  final String? scheme;

  /// Optional URI host when parsed from an absolute deep-link URL.
  final String? host;

  /// Optional URI port when present on an absolute deep-link URL.
  final int? port;

  static bool _isFastPlainPath(String input) {
    final len = input.length;
    if (len == 0 || input.codeUnitAt(0) != 0x2F) return false;
    var prevSlash = true;
    // Dot-segments (`.` / `..`) are resolved by RFC 3986 when the slow path
    // runs through `Uri.parse` (`/a/../b` -> `/b`). Detecting them here and
    // falling back keeps the fast path byte-for-byte equivalent to the slow
    // one instead of quietly treating `.` / `..` as literal segments. Only a
    // whole segment made of one or two dots is a dot-segment; `a.b` is not.
    var segmentStart = 1;
    for (var i = 1; i < len; i++) {
      final code = input.codeUnitAt(i);
      if (code == 0x2F) {
        if (prevSlash) return false;
        final segLen = i - segmentStart;
        if (segLen <= 2 && _allDots(input, segmentStart, i)) return false;
        prevSlash = true;
        segmentStart = i + 1;
        continue;
      }
      prevSlash = false;
      final isUpper = code >= 0x41 && code <= 0x5A;
      final isLower = code >= 0x61 && code <= 0x7A;
      final isDigit = code >= 0x30 && code <= 0x39;
      final isSafePunct =
          code == 0x2D || code == 0x2E || code == 0x5F || code == 0x7E;
      if (!isUpper && !isLower && !isDigit && !isSafePunct) {
        return false;
      }
    }
    // Trailing segment that is only dots (e.g. `/a/.` or `/a/..`).
    final tailLen = len - segmentStart;
    if (tailLen <= 2 && _allDots(input, segmentStart, len)) return false;
    return true;
  }

  static bool _allDots(String s, int start, int end) {
    for (var i = start; i < end; i++) {
      if (s.codeUnitAt(i) != 0x2E) return false;
    }
    return true;
  }

  /// Returns all query values associated with [key], or an empty list.
  List<String> queryList(String key) =>
      queryParametersAll[key] ?? const <String>[];

  /// Parses the query parameter [key] as an `int`, returning `null` if absent
  /// or invalid.
  int? queryInt(String key) {
    final raw = queryParameters[key];
    return raw == null ? null : int.tryParse(raw);
  }

  /// Parses the query parameter [key] as a `double`, returning `null` if absent
  /// or non-numeric.
  double? queryDouble(String key) {
    final raw = queryParameters[key];
    return raw == null ? null : double.tryParse(raw);
  }

  /// Parses the query parameter [key] as a `bool` (`true`/`1`/`yes` vs
  /// `false`/`0`/`no`, case-insensitive), returning `null` if absent or
  /// unrecognized.
  bool? queryBool(String key) {
    final raw = queryParameters[key]?.trim().toLowerCase();
    if (raw == null) return null;
    if (raw == 'true' || raw == '1' || raw == 'yes') return true;
    if (raw == 'false' || raw == '0' || raw == 'no') return false;
    return null;
  }

  /// Returns the normalized relative URI string (canonical path, query, and
  /// fragment).
  String toUriString() {
    final queryPairs = <String>[];
    for (final entry in queryParametersAll.entries) {
      final encodedKey = Uri.encodeQueryComponent(entry.key);
      for (final value in entry.value) {
        queryPairs.add('$encodedKey=${Uri.encodeQueryComponent(value)}');
      }
    }
    final buffer = StringBuffer(path);
    if (queryPairs.isNotEmpty) {
      buffer
        ..write('?')
        ..write(queryPairs.join('&'));
    }
    if (fragment != null && fragment!.isNotEmpty) {
      buffer
        ..write('#')
        ..write(Uri.encodeComponent(fragment!));
    }
    return buffer.toString();
  }

  static Map<String, List<String>> _freezeQueryAll(
    Map<String, String> single,
    Map<String, List<String>>? all,
  ) {
    if (all != null) {
      return Map<String, List<String>>.unmodifiable(<String, List<String>>{
        for (final entry in all.entries)
          entry.key: List<String>.unmodifiable(entry.value),
      });
    }
    return Map<String, List<String>>.unmodifiable(<String, List<String>>{
      for (final entry in single.entries)
        entry.key: List<String>.unmodifiable(<String>[entry.value]),
    });
  }

  static Map<String, String> _freezeQuerySingle(
    Map<String, String> single,
    Map<String, List<String>>? all,
  ) {
    if (single.isNotEmpty || all == null) {
      return Map<String, String>.unmodifiable(single);
    }
    return Map<String, String>.unmodifiable(<String, String>{
      for (final entry in all.entries)
        if (entry.value.isNotEmpty) entry.key: entry.value.last,
    });
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LxRouteLocation) return false;
    if (path != other.path ||
        fragment != other.fragment ||
        scheme != other.scheme ||
        host != other.host ||
        port != other.port) {
      return false;
    }
    if (pathSegments.length != other.pathSegments.length) return false;
    for (var i = 0; i < pathSegments.length; i++) {
      if (pathSegments[i] != other.pathSegments[i]) return false;
    }
    if (queryParametersAll.length != other.queryParametersAll.length) {
      return false;
    }
    for (final entry in queryParametersAll.entries) {
      final otherList = other.queryParametersAll[entry.key];
      if (otherList == null || otherList.length != entry.value.length) {
        return false;
      }
      for (var i = 0; i < entry.value.length; i++) {
        if (entry.value[i] != otherList[i]) return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    path,
    Object.hashAll(pathSegments),
    Object.hashAll(
      queryParametersAll.entries.map(
        (e) => Object.hash(e.key, Object.hashAll(e.value)),
      ),
    ),
    fragment,
    scheme,
    host,
    port,
  );

  @override
  String toString() => 'LxRouteLocation(${toUriString()})';
}
