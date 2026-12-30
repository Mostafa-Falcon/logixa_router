import 'package:logixa_router/src/guards/route_guard.dart';

/// Immutable route declaration used by `LxRouteMatcher` and `LxRouter`.
class LxRoute {
  /// Creates a route declaration.
  ///
  /// [name] must be unique within a matcher. [path] must be absolute.
  /// Optional [constraints] map parameter names to regular-expression pattern
  /// strings (anchored automatically to match the entire parameter value).
  /// Optional [guards] evaluate before navigating to this route.
  const LxRoute({
    required this.name,
    required this.path,
    this.constraints = const <String, String>{},
    this.guards = const <LxRouteGuard>[],
  }) : assert(name != '', 'Route name must not be empty.'),
       assert(path != '', 'Route path must not be empty.');

  /// Stable, unique route name.
  final String name;

  /// Absolute route pattern, e.g. `/users/:userId` or `/files/*path`.
  final String path;

  /// Regular-expression patterns keyed by parameter name.
  final Map<String, String> constraints;

  /// Route-level guards evaluated after global guards during navigation.
  final List<LxRouteGuard> guards;
}
