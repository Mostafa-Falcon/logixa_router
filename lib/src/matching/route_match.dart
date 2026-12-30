import '../model/route.dart';
import '../model/route_location.dart';

/// Successful match between a location and a route declaration.
class LxRouteMatch {
  /// Creates a match result with an immutable snapshot of [pathParameters].
  ///
  /// Constructed by [LxRouteMatcher.match]; callers should not need to
  /// instantiate it directly.
  LxRouteMatch({
    required this.route,
    required this.location,
    required Map<String, String> pathParameters,
  }) : pathParameters = Map.unmodifiable(pathParameters);

  /// The route declaration that won the match.
  final LxRoute route;

  /// Parsed location that produced this match.
  final LxRouteLocation location;

  /// Decoded path parameters extracted from named segments (`:id`).
  ///
  /// Unmodifiable so a consumer cannot mutate state shared with the matcher.
  final Map<String, String> pathParameters;

  /// Decoded query parameters from [location], forwarded for convenience.
  Map<String, String> get queryParameters => location.queryParameters;

  /// Fragment from [location], or `null` when the URI had none.
  String? get fragment => location.fragment;
}
