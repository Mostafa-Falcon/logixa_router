/// Immutable route declaration used by [LxRouteMatcher].
class LxRoute {
  /// Creates a route declaration.
  ///
  /// [name] must be unique within a matcher. [path] must be absolute.
  const LxRoute({
    required this.name,
    required this.path,
  })  : assert(name != ''),
        assert(path != '');

  /// Stable, unique route name.
  final String name;

  /// Absolute route pattern, e.g. `/users/:userId`.
  final String path;
}
