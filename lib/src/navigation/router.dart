import 'dart:async';

import 'package:logixa_router/src/guards/route_guard.dart';
import 'package:logixa_router/src/matching/route_match.dart';
import 'package:logixa_router/src/matching/route_matcher.dart';
import 'package:logixa_router/src/model/route.dart';
import 'package:logixa_router/src/navigation/navigation_entry.dart';
import 'package:logixa_router/src/navigation/navigation_observer.dart';

enum _NavMutation { go, push, replace, pushReplacement }

/// Pure-Dart stateful navigation engine built on top of [LxRouteMatcher].
///
/// Manages an explicit [stack] of [LxNavigationEntry] items, executes global
/// and route-level [LxRouteGuard]s with redirect loop detection, resolves
/// `Future<T?> push<T>(...)` results on `pop`, and cancels superseded
/// asynchronous navigations deterministically.
class LxRouter {
  /// Creates a router for [routes] starting at [initialLocation].
  ///
  /// When [initialLocation] is provided and matches a route without needing
  /// async resolution, the initial stack starts with that entry immediately.
  /// Call [initialize] if [globalGuards] or initial route guards may redirect
  /// asynchronously.
  LxRouter({
    required List<LxRoute> routes,
    String? initialLocation,
    this.notFoundLocation,
    List<LxRouteGuard> globalGuards = const <LxRouteGuard>[],
    List<LxNavigationObserver> observers = const <LxNavigationObserver>[],
    this.maxRedirects = 8,
  }) : _matcher = LxRouteMatcher(routes: routes),
       _globalGuards = List<LxRouteGuard>.unmodifiable(globalGuards),
       _observers = List<LxNavigationObserver>.unmodifiable(observers),
       _initialLocation = initialLocation {
    if (maxRedirects < 1) {
      throw ArgumentError.value(maxRedirects, 'maxRedirects', 'Must be >= 1.');
    }
    if (notFoundLocation != null && _matcher.match(notFoundLocation!) == null) {
      throw ArgumentError.value(
        notFoundLocation,
        'notFoundLocation',
        'Fallback notFoundLocation must match a declared route.',
      );
    }
    if (initialLocation != null) {
      final initialMatch = _matcher.match(initialLocation);
      if (initialMatch != null) {
        _stack.add(LxNavigationEntry(id: ++_nextEntryId, match: initialMatch));
      }
    }
  }

  final LxRouteMatcher _matcher;
  final List<LxRouteGuard> _globalGuards;
  final List<LxNavigationObserver> _observers;
  final String? _initialLocation;

  /// Optional fallback route location navigated to when no route matches
  /// (e.g. `'/404'`). Guards still evaluate on the fallback location.
  final String? notFoundLocation;

  /// Maximum redirect hops allowed during a single navigation resolution.
  final int maxRedirects;

  final List<LxNavigationEntry> _stack = <LxNavigationEntry>[];
  final List<void Function()> _listeners = <void Function()>[];

  int _nextEntryId = 0;
  int _activeRequestToken = 0;
  bool _disposed = false;
  int _notificationSuppressionDepth = 0;

  /// Underlying route matcher used for pattern matching and path building.
  LxRouteMatcher get matcher => _matcher;

  /// Unmodifiable snapshot of the current navigation stack (bottom to top).
  List<LxNavigationEntry> get stack =>
      List<LxNavigationEntry>.unmodifiable(_stack);

  /// Active top-most stack entry, or `null` when empty.
  LxNavigationEntry? get current => _stack.isEmpty ? null : _stack.last;

  /// Whether at least two entries exist so [pop] can step back cleanly.
  bool get canPop => _stack.length > 1;

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  /// Evaluates guards against the configured initial location, replacing the
  /// initial entry if a redirect applies.
  Future<LxNavigationResult?> initialize() async {
    final initial = _initialLocation;
    if (initial == null || _disposed) return null;
    return go(initial);
  }

  /// Registers a listener invoked whenever [stack] mutates.
  void addListener(void Function() listener) {
    if (_disposed || _listeners.contains(listener)) return;
    _listeners.add(listener);
  }

  /// Removes a previously registered listener.
  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  /// Generates a URI path using [LxRouteMatcher.buildPath].
  String buildPath(
    String name, {
    Map<String, String> pathParameters = const <String, String>{},
    Map<String, Object?> queryParameters = const <String, Object?>{},
    String? fragment,
  }) => _matcher.buildPath(
    name,
    pathParameters: pathParameters,
    queryParameters: queryParameters,
    fragment: fragment,
  );

  /// Clears the current stack and sets the resolved route as the single root.
  Future<LxNavigationResult> go(String location, {Object? extra}) =>
      _navigate(location, _NavMutation.go, extra: extra);

  /// Clears the stack using a named route [name].
  Future<LxNavigationResult> goNamed(
    String name, {
    Map<String, String> pathParameters = const <String, String>{},
    Map<String, Object?> queryParameters = const <String, Object?>{},
    String? fragment,
    Object? extra,
  }) => go(
    buildPath(
      name,
      pathParameters: pathParameters,
      queryParameters: queryParameters,
      fragment: fragment,
    ),
    extra: extra,
  );

  /// Pushes a new entry onto the stack and resolves with the result passed to
  /// [pop] when that entry is removed.
  Future<T?> push<T>(String location, {Object? extra}) async {
    final completer = Completer<Object?>();
    final result = await _navigate(
      location,
      _NavMutation.push,
      extra: extra,
      popCompleter: completer,
    );
    if (!result.isCommitted) {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
      return null;
    }
    final popped = await completer.future;
    return popped as T?;
  }

  /// Pushes [location] and returns both the guard/commit outcome and the
  /// eventual pop result future so callers such as `LxShellRouter` can react
  /// atomically once navigation commits while still awaiting pop results.
  (Future<LxNavigationResult>, Future<T?>) pushTrackable<T>(
    String location, {
    Object? extra,
  }) {
    final completer = Completer<Object?>();
    final navFuture = _navigate(
      location,
      _NavMutation.push,
      extra: extra,
      popCompleter: completer,
    );
    final popFuture = () async {
      final result = await navFuture;
      if (!result.isCommitted) {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
        return null;
      }
      final popped = await completer.future;
      return popped as T?;
    }();
    return (navFuture, popFuture);
  }

  /// Pushes [location] and resolves once guards commit or reject/cancel the
  /// request, without awaiting pop completion.
  Future<LxNavigationResult> pushAndAwaitCommit(
    String location, {
    Object? extra,
  }) => _navigate(location, _NavMutation.push, extra: extra);

  /// Pushes a named route onto the stack and awaits its pop result.
  Future<T?> pushNamed<T>(
    String name, {
    Map<String, String> pathParameters = const <String, String>{},
    Map<String, Object?> queryParameters = const <String, Object?>{},
    String? fragment,
    Object? extra,
  }) => push<T>(
    buildPath(
      name,
      pathParameters: pathParameters,
      queryParameters: queryParameters,
      fragment: fragment,
    ),
    extra: extra,
  );

  /// Replaces the top-most stack entry with [location] without clearing entries
  /// beneath it.
  Future<LxNavigationResult> replace(String location, {Object? extra}) =>
      _navigate(location, _NavMutation.replace, extra: extra);

  /// Replaces the top-most stack entry using a named route.
  Future<LxNavigationResult> replaceNamed(
    String name, {
    Map<String, String> pathParameters = const <String, String>{},
    Map<String, Object?> queryParameters = const <String, Object?>{},
    String? fragment,
    Object? extra,
  }) => replace(
    buildPath(
      name,
      pathParameters: pathParameters,
      queryParameters: queryParameters,
      fragment: fragment,
    ),
    extra: extra,
  );

  /// Replaces the top-most stack entry and returns a future resolving with the
  /// replacement's pop value when popped later.
  Future<T?> pushReplacement<T>(String location, {Object? extra}) async {
    final completer = Completer<Object?>();
    final result = await _navigate(
      location,
      _NavMutation.pushReplacement,
      extra: extra,
      popCompleter: completer,
    );
    if (!result.isCommitted) {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
      return null;
    }
    final popped = await completer.future;
    return popped as T?;
  }

  /// Pops the top entry when [canPop] is `true`, completing its `push` future
  /// with [result] and cancelling any in-flight async guard transition.
  bool pop<T>([T? result]) {
    if (_disposed || !canPop) return false;
    // Back action during an async navigation cancels the in-flight transition.
    _activeRequestToken++;
    final removed = _stack.removeLast();
    removed.completeWith(result);
    final top = current;
    for (final observer in _observers) {
      observer.onPop(removed, top, result);
    }
    _notifyListeners();
    return true;
  }

  /// Pops even the sole remaining overlay entry (intended for root overlays).
  bool popTopOverlay<T>([T? result]) {
    if (_disposed || _stack.isEmpty) return false;
    _activeRequestToken++;
    final removed = _stack.removeLast();
    removed.completeWith(result);
    final top = current;
    for (final observer in _observers) {
      observer.onPop(removed, top, result);
    }
    _notifyListeners();
    return true;
  }

  /// Clears all stack entries cleanly, completing pending `push` futures with
  /// `null` and cancelling any in-flight async navigation.
  void clearStack() {
    if (_disposed) return;
    _activeRequestToken++;
    if (_stack.isEmpty) return;
    for (final old in _stack.reversed) {
      old.completeWith(null);
    }
    _stack.clear();
    _notifyListeners();
  }

  /// Serializes the current stack to canonical URI strings for restoration.
  List<String> saveState() => <String>[
    for (final entry in _stack) entry.location,
  ];

  /// Restores stack entries synchronously from canonical URI strings produced
  /// by [saveState], safely skipping malformed or obsolete locations and
  /// falling back to [notFoundLocation] when the entire snapshot is stale.
  void restoreState(List<String> locations) {
    if (_disposed) return;
    _activeRequestToken++;
    for (final old in _stack.reversed) {
      old.completeWith(null);
    }
    _stack.clear();
    for (final loc in locations) {
      try {
        final matched = _matcher.match(loc);
        if (matched != null) {
          _stack.add(LxNavigationEntry(id: ++_nextEntryId, match: matched));
        }
      } on FormatException {
        // Ignore stale or malformed URI strings from older persisted state.
      }
    }
    if (_stack.isEmpty && notFoundLocation != null) {
      final fallback = _matcher.match(notFoundLocation!);
      if (fallback != null) {
        _stack.add(LxNavigationEntry(id: ++_nextEntryId, match: fallback));
      }
    }
    _notifyListeners();
  }

  /// Runs [action] while suppressing listener notifications.
  ///
  /// Shell navigation uses this transaction boundary so child branch routers
  /// can mutate their stacks before the shell commits its active index and
  /// observers receive one final, consistent state.
  Future<R> runWithNotificationsSuppressed<R>(
    Future<R> Function() action,
  ) async {
    _notificationSuppressionDepth++;
    try {
      return await action();
    } finally {
      _notificationSuppressionDepth--;
    }
  }

  /// Async-friendly companion to [pop] matching Flutter navigator ergonomics.
  Future<bool> maybePop<T>([T? result]) async => pop<T>(result);

  /// Pops entries until [predicate] returns `true` for the top entry or only
  /// one root entry remains. Cancels any in-flight async navigation.
  void popUntil(bool Function(LxNavigationEntry entry) predicate) {
    if (_disposed || _stack.length <= 1) return;
    _activeRequestToken++;
    var mutated = false;
    while (_stack.length > 1 && !predicate(_stack.last)) {
      final removed = _stack.removeLast();
      removed.completeWith(null);
      mutated = true;
      for (final observer in _observers) {
        observer.onPop(removed, current, null);
      }
    }
    if (mutated) {
      _notifyListeners();
    }
  }

  Future<LxNavigationResult> _navigate(
    String rawLocation,
    _NavMutation mutation, {
    Object? extra,
    Completer<Object?>? popCompleter,
  }) async {
    if (_disposed) {
      return LxNavigationResult(
        status: LxNavigationStatus.cancelled,
        requestedLocation: rawLocation,
        reason: 'Router has been disposed.',
      );
    }

    final token = ++_activeRequestToken;
    var currentLocation = rawLocation;
    final visited = <String>{};
    final history = <String>[];

    LxRouteMatch? match;
    while (true) {
      if (_disposed || token != _activeRequestToken) {
        return LxNavigationResult(
          status: LxNavigationStatus.cancelled,
          requestedLocation: rawLocation,
          redirectHistory: List<String>.unmodifiable(history),
          reason: 'Superseded by a newer navigation request.',
        );
      }

      try {
        match = _matcher.match(currentLocation);
      } on Object catch (error) {
        for (final observer in _observers) {
          observer.onRejected(
            currentLocation,
            LxNavigationStatus.notFound,
            error.toString(),
          );
        }
        return LxNavigationResult(
          status: LxNavigationStatus.notFound,
          requestedLocation: rawLocation,
          redirectHistory: List<String>.unmodifiable(history),
          reason: error.toString(),
        );
      }

      if (match == null) {
        final fallback = notFoundLocation;
        if (fallback != null && currentLocation != fallback) {
          for (final observer in _observers) {
            observer.onRedirect(currentLocation, fallback);
          }
          currentLocation = fallback;
          continue;
        }
        for (final observer in _observers) {
          observer.onRejected(
            currentLocation,
            LxNavigationStatus.notFound,
            'No route matches "$currentLocation".',
          );
        }
        return LxNavigationResult(
          status: LxNavigationStatus.notFound,
          requestedLocation: rawLocation,
          redirectHistory: List<String>.unmodifiable(history),
          reason: 'No route matches "$currentLocation".',
        );
      }

      final canonical = match.location.toUriString();
      if (!visited.add(canonical)) {
        for (final observer in _observers) {
          observer.onRejected(
            canonical,
            LxNavigationStatus.redirectLoop,
            'Redirect loop detected at "$canonical".',
          );
        }
        return LxNavigationResult(
          status: LxNavigationStatus.redirectLoop,
          requestedLocation: rawLocation,
          redirectHistory: List<String>.unmodifiable(history),
          reason: 'Redirect loop detected at "$canonical".',
        );
      }
      history.add(canonical);

      if (history.length - 1 > maxRedirects) {
        for (final observer in _observers) {
          observer.onRejected(
            canonical,
            LxNavigationStatus.redirectLoop,
            'Exceeded maxRedirects ($maxRedirects).',
          );
        }
        return LxNavigationResult(
          status: LxNavigationStatus.redirectLoop,
          requestedLocation: rawLocation,
          redirectHistory: List<String>.unmodifiable(history),
          reason: 'Exceeded maxRedirects ($maxRedirects).',
        );
      }

      final guardContext = LxNavigationContext(
        routeName: match.route.name,
        routePath: match.route.path,
        location: match.location,
        pathParameters: match.pathParameters,
        extra: extra,
        redirectHistory: history,
      );

      final guards = <LxRouteGuard>[..._globalGuards, ...match.route.guards];

      String? redirectedTo;
      LxGuardReject? rejected;
      for (final guard in guards) {
        final LxGuardResult decision;
        try {
          decision = await guard.evaluate(guardContext);
        } on Object catch (error) {
          // A throwing guard must never escape as an unhandled exception: the
          // navigation is rejected with a diagnostic reason and observers are
          // notified, exactly like an explicit rejection. The stack is left
          // untouched so the app stays on its current screen.
          final reason = 'Guard threw: $error';
          for (final observer in _observers) {
            observer.onRejected(canonical, LxNavigationStatus.rejected, reason);
          }
          return LxNavigationResult(
            status: LxNavigationStatus.rejected,
            requestedLocation: rawLocation,
            redirectHistory: List<String>.unmodifiable(history),
            reason: reason,
          );
        }
        if (_disposed || token != _activeRequestToken) {
          return LxNavigationResult(
            status: LxNavigationStatus.cancelled,
            requestedLocation: rawLocation,
            redirectHistory: List<String>.unmodifiable(history),
            reason: 'Superseded by a newer navigation request.',
          );
        }
        switch (decision) {
          case LxGuardAllow():
            break;
          case LxGuardReject():
            rejected = decision;
          case LxGuardRedirect(:final location):
            redirectedTo = location;
        }
        if (rejected != null || redirectedTo != null) {
          break;
        }
      }

      if (rejected != null) {
        for (final observer in _observers) {
          observer.onRejected(
            canonical,
            LxNavigationStatus.rejected,
            rejected.reason,
          );
        }
        return LxNavigationResult(
          status: LxNavigationStatus.rejected,
          requestedLocation: rawLocation,
          redirectHistory: List<String>.unmodifiable(history),
          reason: rejected.reason,
        );
      }

      if (redirectedTo != null) {
        for (final observer in _observers) {
          observer.onRedirect(canonical, redirectedTo);
        }
        currentLocation = redirectedTo;
        continue;
      }

      break;
    }

    final previousSnapshot = List<LxNavigationEntry>.unmodifiable(_stack);
    final entry = LxNavigationEntry(
      id: ++_nextEntryId,
      match: match,
      extra: extra,
      completer: popCompleter,
    );

    switch (mutation) {
      case _NavMutation.go:
        for (final old in _stack.reversed) {
          old.completeWith(null);
        }
        _stack
          ..clear()
          ..add(entry);
        for (final observer in _observers) {
          observer.onReplace(entry, previousSnapshot);
        }
      case _NavMutation.push:
        final prev = current;
        _stack.add(entry);
        for (final observer in _observers) {
          observer.onPush(entry, prev);
        }
      case _NavMutation.replace:
      case _NavMutation.pushReplacement:
        if (_stack.isNotEmpty) {
          _stack.removeLast().completeWith(null);
        }
        _stack.add(entry);
        for (final observer in _observers) {
          observer.onReplace(entry, previousSnapshot);
        }
    }

    _notifyListeners();
    return LxNavigationResult(
      status: LxNavigationStatus.committed,
      requestedLocation: rawLocation,
      resolvedEntry: entry,
      redirectHistory: List<String>.unmodifiable(history),
    );
  }

  void _notifyListeners() {
    if (_notificationSuppressionDepth > 0 || _listeners.isEmpty) return;
    final snapshot = List<void Function()>.of(_listeners);
    for (final listener in snapshot) {
      if (!_disposed && _listeners.contains(listener)) {
        listener();
      }
    }
  }

  /// Disposes this router, completes any pending pop futures with `null`, and
  /// prevents further mutations.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _activeRequestToken++;
    for (final entry in _stack.reversed) {
      entry.completeWith(null);
    }
    _stack.clear();
    _listeners.clear();
  }
}
