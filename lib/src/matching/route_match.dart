import 'package:logixa_router/src/model/route.dart';
import 'package:logixa_router/src/model/route_location.dart';
import 'package:meta/meta.dart';

/// Successful match between a location and a route declaration.
@immutable
class LxRouteMatch {
  /// Creates a match result with an immutable snapshot of [pathParameters].
  ///
  /// Constructed by `LxRouteMatcher.match`; callers should not need to
  /// instantiate it directly.
  LxRouteMatch({
    required this.route,
    required this.location,
    required Map<String, String> pathParameters,
  }) : pathParameters = Map<String, String>.unmodifiable(pathParameters);

  /// The route declaration that won the match.
  final LxRoute route;

  /// Parsed location that produced this match.
  final LxRouteLocation location;

  /// Decoded path parameters extracted from named segments (`:id` or `*path`).
  ///
  /// Unmodifiable so a consumer cannot mutate state shared with the matcher.
  final Map<String, String> pathParameters;

  /// Single-value query parameters from [location], forwarded for convenience.
  Map<String, String> get queryParameters => location.queryParameters;

  /// Multi-value query parameters from [location], preserving repeated keys.
  Map<String, List<String>> get queryParametersAll =>
      location.queryParametersAll;

  /// Fragment from [location], or `null` when the URI had none.
  String? get fragment => location.fragment;

  /// Returns all query values associated with [key].
  List<String> queryList(String key) => location.queryList(key);

  /// Parses the query parameter [key] as an `int`, if valid.
  int? queryInt(String key) => location.queryInt(key);

  /// Parses the query parameter [key] as a `double`, if valid.
  double? queryDouble(String key) => location.queryDouble(key);

  /// Parses the query parameter [key] as a `bool`, if valid.
  bool? queryBool(String key) => location.queryBool(key);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LxRouteMatch) return false;
    if (route.name != other.route.name ||
        route.path != other.route.path ||
        location != other.location) {
      return false;
    }
    if (pathParameters.length != other.pathParameters.length) return false;
    for (final entry in pathParameters.entries) {
      if (other.pathParameters[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    route.name,
    route.path,
    location,
    Object.hashAll(
      pathParameters.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}
