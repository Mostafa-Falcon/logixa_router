import '../model/route.dart';
import '../model/route_location.dart';
import 'route_match.dart';

/// Matches URI locations against a deterministic set of route declarations.
class LxRouteMatcher {
  /// Validates route names and patterns up front, then stores an immutable copy.
  ///
  /// Failing fast at construction avoids discovering duplicate names or
  /// malformed patterns only when a user navigates at runtime.
  LxRouteMatcher({required List<LxRoute> routes})
      : routes = List.unmodifiable(routes) {
    final names = <String>{};
    for (final route in this.routes) {
      if (!names.add(route.name)) {
        throw ArgumentError.value(
            route.name, 'routes', 'Duplicate route name.');
      }
      _validatePattern(route.path);
    }
  }

  /// Declared routes in registration order, unmodifiable.
  final List<LxRoute> routes;

  /// Finds the highest-precedence route matching [location].
  LxRouteMatch? match(String location) {
    final parsed = LxRouteLocation.parse(location);
    final candidates = <_Candidate>[];

    for (final route in routes) {
      final parameters = _matchPattern(route.path, parsed.pathSegments);
      if (parameters != null) {
        candidates.add(_Candidate(route, parameters, _specificity(route.path)));
      }
    }

    if (candidates.isEmpty) return null;
    candidates.sort((a, b) => b.specificity.compareTo(a.specificity));

    if (candidates.length > 1 &&
        candidates[0].specificity == candidates[1].specificity) {
      throw StateError(
        'Ambiguous routes "${candidates[0].route.name}" and '
        '"${candidates[1].route.name}" match "$location".',
      );
    }

    final winner = candidates.first;
    return LxRouteMatch(
      route: winner.route,
      location: parsed,
      pathParameters: winner.parameters,
    );
  }

  /// Looks up a declared route by its stable [name], or returns `null`.
  ///
  /// Named lookup lets callers navigate without hardcoding path patterns.
  LxRoute? byName(String name) {
    for (final route in routes) {
      if (route.name == name) return route;
    }
    return null;
  }

  static void _validatePattern(String pattern) {
    if (!pattern.startsWith('/')) {
      throw ArgumentError.value(
          pattern, 'path', 'Route paths must be absolute.');
    }
    final segments = pattern.split('/').where((s) => s.isNotEmpty);
    final parameterNames = <String>{};
    for (final segment in segments) {
      if (segment.startsWith(':')) {
        final optional = segment.endsWith('?');
        final name = segment.substring(1, optional ? segment.length - 1 : null);
        if (name.isEmpty ||
            !RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(name)) {
          throw ArgumentError.value(
              pattern, 'path', 'Invalid path parameter "$segment".');
        }
        if (!parameterNames.add(name)) {
          throw ArgumentError.value(
              pattern, 'path', 'Duplicate parameter "$name".');
        }
      } else if (segment.contains(':')) {
        throw ArgumentError.value(
            pattern, 'path', 'Parameters must occupy a full segment.');
      }
    }
  }

  static Map<String, String>? _matchPattern(
    String pattern,
    List<String> actual,
  ) {
    final expected = pattern.split('/').where((s) => s.isNotEmpty).toList();
    final params = <String, String>{};
    var index = 0;

    for (final segment in expected) {
      if (segment.startsWith(':')) {
        final optional = segment.endsWith('?');
        final name = segment.substring(1, optional ? segment.length - 1 : null);
        if (index >= actual.length) {
          if (optional) continue;
          return null;
        }
        params[name] = actual[index++];
      } else {
        if (index >= actual.length || actual[index] != segment) return null;
        index++;
      }
    }

    return index == actual.length ? params : null;
  }

  static int _specificity(String pattern) {
    var score = 0;
    for (final segment in pattern.split('/').where((s) => s.isNotEmpty)) {
      score += segment.startsWith(':') ? (segment.endsWith('?') ? 1 : 2) : 10;
    }
    return score * 100 + pattern.length;
  }
}

class _Candidate {
  const _Candidate(this.route, this.parameters, this.specificity);

  final LxRoute route;
  final Map<String, String> parameters;
  final int specificity;
}
