import 'dart:async';

import 'package:logixa_router/src/matching/route_match.dart';

/// A single active entry on `LxRouter`'s navigation stack.
class LxNavigationEntry {
  /// Creates a navigation stack entry for [match].
  LxNavigationEntry({
    required this.id,
    required this.match,
    this.extra,
    this._completer,
  });

  /// Monotonic identifier unique within the router instance.
  final int id;

  /// Matched route and parsed location for this entry.
  final LxRouteMatch match;

  /// Optional opaque argument attached to this navigation entry.
  final Object? extra;

  final Completer<Object?>? _completer;

  /// Canonical URI string representing this entry.
  String get location => match.location.toUriString();

  /// Resolves the future returned by `LxRouter.push` when this entry pops.
  void completeWith(Object? result) {
    final c = _completer;
    if (c != null && !c.isCompleted) {
      c.complete(result);
    }
  }
}
