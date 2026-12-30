import 'package:logixa_router/src/matching/route_match.dart';
import 'package:logixa_router/src/model/route.dart';
import 'package:logixa_router/src/model/route_location.dart';

enum _SegmentKind {
  literal(50),
  constrainedParam(40),
  requiredParam(30),
  constrainedOptionalParam(20),
  optionalParam(10),
  wildcard(5);

  const _SegmentKind(this.weight);

  final int weight;
}

class _CompiledSegment {
  const _CompiledSegment({
    required this.kind,
    required this.raw,
    this.paramName,
    this.optional = false,
    this.isWildcard = false,
    this.constraint,
  });

  final _SegmentKind kind;
  final String raw;
  final String? paramName;
  final bool optional;
  final bool isWildcard;
  final RegExp? constraint;
}

class _CompiledRoute {
  factory _CompiledRoute({
    required LxRoute route,
    required List<_CompiledSegment> segments,
  }) {
    var minSeg = 0;
    var hasOpt = false;
    var hasWild = false;
    final ranks = List<int>.generate(
      segments.length,
      (i) => segments[i].kind.weight,
      growable: false,
    );
    for (final s in segments) {
      if (s.isWildcard) {
        hasWild = true;
        if (!s.optional) minSeg++;
      } else if (s.optional) {
        hasOpt = true;
      } else {
        minSeg++;
      }
    }
    return _CompiledRoute._(
      route: route,
      segments: segments,
      minSegments: minSeg,
      hasOptional: hasOpt,
      hasWildcard: hasWild,
      patternRanks: ranks,
      staticSpecificity: (!hasOpt && !hasWild)
          ? _RouteSpecificity(
              matchedRanks: ranks,
              patternRanks: ranks,
              skippedOptionalCount: 0,
            )
          : null,
    );
  }

  const _CompiledRoute._({
    required this.route,
    required this.segments,
    required this.minSegments,
    required this.hasOptional,
    required this.hasWildcard,
    required this.patternRanks,
    required this.staticSpecificity,
  });

  final LxRoute route;
  final List<_CompiledSegment> segments;
  final int minSegments;
  final bool hasOptional;
  final bool hasWildcard;
  final List<int> patternRanks;
  final _RouteSpecificity? staticSpecificity;
}

class _MatchAttempt {
  const _MatchAttempt({
    required this.parameters,
    required this.matchedRanks,
    required this.patternRanks,
    required this.skippedOptionalCount,
  });

  final Map<String, String> parameters;
  final List<int> matchedRanks;
  final List<int> patternRanks;
  final int skippedOptionalCount;
}

class _RouteSpecificity implements Comparable<_RouteSpecificity> {
  const _RouteSpecificity({
    required this.matchedRanks,
    required this.patternRanks,
    required this.skippedOptionalCount,
  });

  final List<int> matchedRanks;
  final List<int> patternRanks;
  final int skippedOptionalCount;

  @override
  int compareTo(_RouteSpecificity other) {
    // Compare matched segment weights left-to-right first so earlier static
    // segments always beat later ones regardless of pattern length.
    final minMatched = matchedRanks.length < other.matchedRanks.length
        ? matchedRanks.length
        : other.matchedRanks.length;
    for (var i = 0; i < minMatched; i++) {
      final cmp = matchedRanks[i].compareTo(other.matchedRanks[i]);
      if (cmp != 0) return cmp;
    }

    // Prefer routes that matched all supplied segments via explicit non-wildcard
    // segments over routes relying on skipped optional placeholders.
    final matchedLenCmp = matchedRanks.length.compareTo(
      other.matchedRanks.length,
    );
    if (matchedLenCmp != 0) return matchedLenCmp;

    // Exact routes without skipped optional parameters beat routes that only
    // matched by skipping trailing optional slots (e.g. `/users` vs `/users/:id?`).
    final skippedCmp = other.skippedOptionalCount.compareTo(
      skippedOptionalCount,
    );
    if (skippedCmp != 0) return skippedCmp;

    final minPattern = patternRanks.length < other.patternRanks.length
        ? patternRanks.length
        : other.patternRanks.length;
    for (var i = 0; i < minPattern; i++) {
      final cmp = patternRanks[i].compareTo(other.patternRanks[i]);
      if (cmp != 0) return cmp;
    }

    return patternRanks.length.compareTo(other.patternRanks.length);
  }
}

class _Candidate {
  const _Candidate(this.route, this.parameters, this.specificity);

  final LxRoute route;
  final Map<String, String> parameters;
  final _RouteSpecificity specificity;
}

/// Matches URI locations against a deterministic set of route declarations and
/// builds valid URI paths from named routes.
class LxRouteMatcher {
  /// Validates route names, patterns, and constraints up front, then stores
  /// an immutable compiled table indexed by leading literal segments.
  LxRouteMatcher({required List<LxRoute> routes})
    : routes = List<LxRoute>.unmodifiable(routes),
      _byName = <String, _CompiledRoute>{},
      _rootRoutes = <_CompiledRoute>[],
      _byFirstLiteral = <String, List<_CompiledRoute>>{},
      _byFirstTwoLiterals = <String, List<_CompiledRoute>>{},
      _dynamicPrefixRoutes = <_CompiledRoute>[] {
    for (final route in this.routes) {
      if (_byName.containsKey(route.name)) {
        throw ArgumentError.value(
          route.name,
          'routes',
          'Duplicate route name.',
        );
      }
      final compiledRoute = _CompiledRoute(
        route: route,
        segments: _compilePattern(route.path, route.constraints),
      );
      _byName[route.name] = compiledRoute;

      final segs = compiledRoute.segments;
      if (segs.isEmpty) {
        _rootRoutes.add(compiledRoute);
      } else if (segs[0].kind == _SegmentKind.literal) {
        if (segs.length >= 2 && segs[1].kind == _SegmentKind.literal) {
          final key2 = '${segs[0].raw}\u0000${segs[1].raw}';
          (_byFirstTwoLiterals[key2] ??= <_CompiledRoute>[]).add(compiledRoute);
        } else {
          (_byFirstLiteral[segs[0].raw] ??= <_CompiledRoute>[]).add(
            compiledRoute,
          );
        }
      } else {
        _dynamicPrefixRoutes.add(compiledRoute);
      }
    }
  }

  /// Declared routes in registration order, unmodifiable.
  final List<LxRoute> routes;

  final Map<String, _CompiledRoute> _byName;
  final List<_CompiledRoute> _rootRoutes;
  final Map<String, List<_CompiledRoute>> _byFirstLiteral;
  final Map<String, List<_CompiledRoute>> _byFirstTwoLiterals;
  final List<_CompiledRoute> _dynamicPrefixRoutes;

  /// Finds the highest-precedence route matching [location].
  ///
  /// Throws [FormatException] when [location] is invalid or [StateError] when
  /// two matched routes have identical specificity.
  LxRouteMatch? match(String location) {
    final parsed = LxRouteLocation.parse(location);
    return matchLocation(parsed);
  }

  /// Matches an already-parsed [LxRouteLocation] against declared routes.
  LxRouteMatch? matchLocation(LxRouteLocation location) {
    final segments = location.pathSegments;
    final segCount = segments.length;

    _Candidate? best;
    _Candidate? tiedWithBest;

    void evaluateBucket(List<_CompiledRoute> bucket) {
      for (var i = 0; i < bucket.length; i++) {
        final entry = bucket[i];
        if (segCount < entry.minSegments ||
            (!entry.hasWildcard && segCount > entry.segments.length)) {
          continue;
        }
        final attempt = _matchCompiled(entry, segments);
        if (attempt == null) continue;

        final specificity =
            entry.staticSpecificity ??
            _RouteSpecificity(
              matchedRanks: attempt.matchedRanks,
              patternRanks: entry.patternRanks,
              skippedOptionalCount: attempt.skippedOptionalCount,
            );

        final currentBest = best;
        if (currentBest == null) {
          best = _Candidate(entry.route, attempt.parameters, specificity);
          tiedWithBest = null;
        } else {
          final cmp = specificity.compareTo(currentBest.specificity);
          if (cmp > 0) {
            best = _Candidate(entry.route, attempt.parameters, specificity);
            tiedWithBest = null;
          } else if (cmp == 0) {
            tiedWithBest = _Candidate(
              entry.route,
              attempt.parameters,
              specificity,
            );
          }
        }
      }
    }

    if (segCount == 0) {
      evaluateBucket(_rootRoutes);
    } else {
      if (segCount >= 2) {
        final twoKey = '${segments[0]}\u0000${segments[1]}';
        final twoBucket = _byFirstTwoLiterals[twoKey];
        if (twoBucket != null) {
          evaluateBucket(twoBucket);
        }
      }
      final oneBucket = _byFirstLiteral[segments[0]];
      if (oneBucket != null) {
        evaluateBucket(oneBucket);
      }
    }
    evaluateBucket(_dynamicPrefixRoutes);

    final winner = best;
    if (winner == null) return null;

    final tie = tiedWithBest;
    if (tie != null) {
      throw StateError(
        'Ambiguous routes "${winner.route.name}" and '
        '"${tie.route.name}" match "${location.path}".',
      );
    }

    return LxRouteMatch(
      route: winner.route,
      location: location,
      pathParameters: winner.parameters,
    );
  }

  /// Looks up a declared route by its stable [name], or returns `null`.
  LxRoute? byName(String name) => _byName[name]?.route;

  /// Generates a properly encoded URI string for the route named [name].
  ///
  /// [queryParameters] accepts either `String` or `Iterable<String>` values.
  /// Throws [ArgumentError] if [name] is unknown, a required parameter is
  /// missing, or a supplied parameter violates its route constraint.
  String buildPath(
    String name, {
    Map<String, String> pathParameters = const <String, String>{},
    Map<String, Object?> queryParameters = const <String, Object?>{},
    String? fragment,
  }) {
    final compiled = _compiledByName(name);
    if (compiled == null) {
      throw ArgumentError.value(name, 'name', 'Unknown route name.');
    }

    final encodedSegments = <String>[];
    for (final segment in compiled.segments) {
      if (segment.kind == _SegmentKind.literal) {
        encodedSegments.add(Uri.encodeComponent(segment.raw));
        continue;
      }

      if (segment.isWildcard) {
        final key = segment.paramName;
        final rawValue = key != null ? pathParameters[key] : null;
        if (rawValue == null || rawValue.isEmpty) {
          if (segment.optional) continue;
          throw ArgumentError.value(
            pathParameters,
            'pathParameters',
            'Missing required wildcard parameter "${key ?? '*'}".',
          );
        }
        final parts = rawValue.split('/').where((part) => part.isNotEmpty);
        if (parts.isEmpty && !segment.optional) {
          throw ArgumentError.value(
            rawValue,
            'pathParameters',
            'Wildcard parameter "${key ?? '*'}" cannot be empty.',
          );
        }
        encodedSegments.addAll(parts.map(Uri.encodeComponent));
        continue;
      }

      final paramName = segment.paramName!;
      final value = pathParameters[paramName];
      if (value == null) {
        if (segment.optional) continue;
        throw ArgumentError.value(
          pathParameters,
          'pathParameters',
          'Missing required path parameter "$paramName".',
        );
      }
      if (value.isEmpty) {
        throw ArgumentError.value(
          value,
          'pathParameters',
          'Path parameter "$paramName" cannot be empty.',
        );
      }
      final constraint = segment.constraint;
      if (constraint != null && !constraint.hasMatch(value)) {
        throw ArgumentError.value(
          value,
          'pathParameters',
          'Path parameter "$paramName" does not match constraint '
              '"${compiled.route.constraints[paramName]}".',
        );
      }
      encodedSegments.add(Uri.encodeComponent(value));
    }

    final basePath = encodedSegments.isEmpty
        ? '/'
        : '/${encodedSegments.join('/')}';

    final queryPairs = <String>[];
    for (final entry in queryParameters.entries) {
      final raw = entry.value;
      if (raw == null) continue;
      final encodedKey = Uri.encodeQueryComponent(entry.key);
      if (raw is Iterable) {
        for (final item in raw) {
          if (item != null) {
            queryPairs.add(
              '$encodedKey=${Uri.encodeQueryComponent(item.toString())}',
            );
          }
        }
      } else {
        queryPairs.add(
          '$encodedKey=${Uri.encodeQueryComponent(raw.toString())}',
        );
      }
    }

    final buffer = StringBuffer(basePath);
    if (queryPairs.isNotEmpty) {
      buffer
        ..write('?')
        ..write(queryPairs.join('&'));
    }
    if (fragment != null && fragment.isNotEmpty) {
      buffer
        ..write('#')
        ..write(Uri.encodeComponent(fragment));
    }
    return buffer.toString();
  }

  /// Generates and parses an [LxRouteLocation] for route [name].
  LxRouteLocation locationOf(
    String name, {
    Map<String, String> pathParameters = const <String, String>{},
    Map<String, Object?> queryParameters = const <String, Object?>{},
    String? fragment,
  }) => LxRouteLocation.parse(
    buildPath(
      name,
      pathParameters: pathParameters,
      queryParameters: queryParameters,
      fragment: fragment,
    ),
  );

  _CompiledRoute? _compiledByName(String name) => _byName[name];

  static final RegExp _paramNamePattern = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

  static List<_CompiledSegment> _compilePattern(
    String pattern,
    Map<String, String> constraints,
  ) {
    if (!pattern.startsWith('/')) {
      throw ArgumentError.value(
        pattern,
        'path',
        'Route paths must be absolute.',
      );
    }

    final rawSegments = pattern
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    final parameterNames = <String>{};
    final compiled = <_CompiledSegment>[];

    for (var i = 0; i < rawSegments.length; i++) {
      final segment = rawSegments[i];
      if (segment.startsWith('*')) {
        if (i != rawSegments.length - 1) {
          throw ArgumentError.value(
            pattern,
            'path',
            'Wildcard segment "$segment" must be the last segment.',
          );
        }
        final optional = segment.endsWith('?');
        final nameBody = segment.substring(
          1,
          optional ? segment.length - 1 : null,
        );
        if (nameBody.isNotEmpty && !_paramNamePattern.hasMatch(nameBody)) {
          throw ArgumentError.value(
            pattern,
            'path',
            'Invalid wildcard parameter "$segment".',
          );
        }
        if (nameBody.isNotEmpty && !parameterNames.add(nameBody)) {
          throw ArgumentError.value(
            pattern,
            'path',
            'Duplicate parameter "$nameBody".',
          );
        }
        compiled.add(
          _CompiledSegment(
            kind: _SegmentKind.wildcard,
            raw: segment,
            paramName: nameBody.isEmpty ? null : nameBody,
            optional: optional,
            isWildcard: true,
          ),
        );
        continue;
      }

      if (segment.startsWith(':')) {
        final optional = segment.endsWith('?');
        final name = segment.substring(1, optional ? segment.length - 1 : null);
        if (name.isEmpty || !_paramNamePattern.hasMatch(name)) {
          throw ArgumentError.value(
            pattern,
            'path',
            'Invalid path parameter "$segment".',
          );
        }
        if (!parameterNames.add(name)) {
          throw ArgumentError.value(
            pattern,
            'path',
            'Duplicate parameter "$name".',
          );
        }
        final constraintSource = constraints[name];
        RegExp? compiledConstraint;
        if (constraintSource != null) {
          compiledConstraint = RegExp('^(?:$constraintSource)\$');
        }
        final kind = switch ((optional, compiledConstraint != null)) {
          (false, true) => _SegmentKind.constrainedParam,
          (false, false) => _SegmentKind.requiredParam,
          (true, true) => _SegmentKind.constrainedOptionalParam,
          (true, false) => _SegmentKind.optionalParam,
        };
        compiled.add(
          _CompiledSegment(
            kind: kind,
            raw: segment,
            paramName: name,
            optional: optional,
            constraint: compiledConstraint,
          ),
        );
      } else if (segment.contains(':') || segment.contains('*')) {
        throw ArgumentError.value(
          pattern,
          'path',
          'Parameters and wildcards must occupy a full segment.',
        );
      } else {
        compiled.add(
          _CompiledSegment(
            kind: _SegmentKind.literal,
            raw: Uri.decodeComponent(segment),
          ),
        );
      }
    }

    for (final constraintKey in constraints.keys) {
      if (!parameterNames.contains(constraintKey)) {
        throw ArgumentError.value(
          constraintKey,
          'constraints',
          'Constraint references unknown parameter "$constraintKey" in "$pattern".',
        );
      }
    }

    return compiled;
  }

  static _MatchAttempt? _matchCompiled(
    _CompiledRoute entry,
    List<String> actual,
  ) {
    final expected = entry.segments;

    // Fast iterative zero-closure path when route has only literals and
    // required parameters.
    if (!entry.hasOptional && !entry.hasWildcard) {
      if (expected.length != actual.length) return null;
      Map<String, String>? params;
      for (var i = 0; i < expected.length; i++) {
        final segment = expected[i];
        final candidate = actual[i];
        if (segment.kind == _SegmentKind.literal) {
          if (candidate != segment.raw) return null;
        } else {
          final constraint = segment.constraint;
          if (constraint != null && !constraint.hasMatch(candidate)) {
            return null;
          }
          (params ??= <String, String>{})[segment.paramName!] = candidate;
        }
      }
      return _MatchAttempt(
        parameters: params ?? const <String, String>{},
        matchedRanks: entry.patternRanks,
        patternRanks: entry.patternRanks,
        skippedOptionalCount: 0,
      );
    }

    final params = <String, String>{};
    final matchedRanks = <int>[];
    final patternRanks = entry.patternRanks;

    // Track skipped optional count during backtrack accurately via a mutable holder.
    var finalSkipped = 0;
    bool search(int patIdx, int actIdx, int skippedCount) {
      if (patIdx == expected.length) {
        if (actIdx == actual.length) {
          finalSkipped = skippedCount;
          return true;
        }
        return false;
      }

      final segment = expected[patIdx];
      if (segment.isWildcard) {
        final remaining = actual.length - actIdx;
        if (remaining == 0 && !segment.optional) {
          return false;
        }
        if (segment.paramName != null) {
          params[segment.paramName!] = remaining == 0
              ? ''
              : actual.sublist(actIdx).join('/');
        }
        for (var i = 0; i < remaining; i++) {
          matchedRanks.add(segment.kind.weight);
        }
        finalSkipped =
            skippedCount + (remaining == 0 && segment.optional ? 1 : 0);
        return true;
      }

      if (segment.kind == _SegmentKind.literal) {
        if (actIdx >= actual.length || actual[actIdx] != segment.raw) {
          return false;
        }
        matchedRanks.add(segment.kind.weight);
        if (search(patIdx + 1, actIdx + 1, skippedCount)) {
          return true;
        }
        matchedRanks.removeLast();
        return false;
      }

      final name = segment.paramName!;
      if (actIdx < actual.length) {
        final candidate = actual[actIdx];
        final constraint = segment.constraint;
        if (constraint == null || constraint.hasMatch(candidate)) {
          params[name] = candidate;
          matchedRanks.add(segment.kind.weight);
          if (search(patIdx + 1, actIdx + 1, skippedCount)) {
            return true;
          }
          matchedRanks.removeLast();
          params.remove(name);
        }
      }

      if (segment.optional) {
        if (search(patIdx + 1, actIdx, skippedCount + 1)) {
          return true;
        }
      }
      return false;
    }

    if (!search(0, 0, 0)) {
      return null;
    }

    return _MatchAttempt(
      parameters: params,
      matchedRanks: matchedRanks,
      patternRanks: patternRanks,
      skippedOptionalCount: finalSkipped,
    );
  }
}
