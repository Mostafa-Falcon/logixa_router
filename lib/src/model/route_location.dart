/// Parsed URI location used during route matching.
class LxRouteLocation {
  /// Creates an immutable parsed location.
  ///
  /// Prefer [LxRouteLocation.parse] for raw URI strings so normalization and
  /// unmodifiable collections are applied consistently.
  const LxRouteLocation({
    required this.path,
    required this.pathSegments,
    required this.queryParameters,
    required this.fragment,
  });

  /// Normalized path, always beginning with `/`.
  final String path;

  /// Decoded, non-empty path segments.
  final List<String> pathSegments;

  /// Decoded query parameters.
  final Map<String, String> queryParameters;

  /// Decoded fragment without the leading `#`, if present.
  final String? fragment;

  /// Parses a relative or absolute URI string into a route location.
  factory LxRouteLocation.parse(String location) {
    if (location.trim().isEmpty) {
      throw FormatException('Route location cannot be empty.', location);
    }

    final uri = Uri.parse(location);
    final rawPath = uri.path.isEmpty ? '/' : uri.path;
    final normalized = rawPath.startsWith('/') ? rawPath : '/$rawPath';
    final segments = normalized
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .toList(growable: false);

    return LxRouteLocation(
      path: normalized,
      pathSegments: List.unmodifiable(segments),
      queryParameters: Map.unmodifiable(uri.queryParameters),
      fragment: uri.fragment.isEmpty ? null : uri.fragment,
    );
  }
}
