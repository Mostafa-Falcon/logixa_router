import 'package:logixa_router/src/guards/route_guard.dart';
import 'package:logixa_router/src/model/route.dart';
import 'package:logixa_router/src/navigation/navigation_entry.dart';
import 'package:logixa_router/src/navigation/navigation_observer.dart';
import 'package:logixa_router/src/navigation/router.dart';

/// Declarative configuration of one persistent branch (e.g. a bottom-nav or
/// sidebar tab) inside an [LxShellRouter].
class LxNavigationBranch {
  /// Creates a navigation branch starting at [initialLocation].
  const LxNavigationBranch({
    required this.name,
    required this.initialLocation,
    required this.routes,
    this.guards = const <LxRouteGuard>[],
    this.maxRedirects = 8,
  }) : assert(name != '', 'Branch name must not be empty.'),
       assert(
         initialLocation != '',
         'Branch initialLocation must not be empty.',
       );

  /// Stable identifier for this branch (e.g. `'orders'`).
  final String name;

  /// Root location mounted when this branch starts or resets.
  final String initialLocation;

  /// Routes owned exclusively by this branch's isolated navigation stack.
  final List<LxRoute> routes;

  /// Branch-scoped guards applied on every navigation within this branch.
  final List<LxRouteGuard> guards;

  /// Redirect hop ceiling for this branch router.
  final int maxRedirects;
}

/// Pure-Dart stateful shell & multi-branch navigation orchestrator equivalent
/// to GoRouter's `StatefulShellRoute` or nested navigator tabs.
///
/// Each [LxNavigationBranch] owns an independent [LxRouter] preserving its own
/// navigation stack across branch switches, while an optional [rootRouter]
/// handles full-screen/modal routes rendered above the shell.
class LxShellRouter {
  /// Creates a stateful shell coordinator across [branches].
  LxShellRouter({
    required List<LxNavigationBranch> branches,
    int initialBranchIndex = 0,
    List<LxRoute> rootRoutes = const <LxRoute>[],
    List<LxRouteGuard> globalGuards = const <LxRouteGuard>[],
    List<LxNavigationObserver> observers = const <LxNavigationObserver>[],
    int maxRedirects = 8,
  }) : _branches = List<LxNavigationBranch>.unmodifiable(branches),
       _branchRouters = <LxRouter>[],
       _observers = List<LxNavigationObserver>.unmodifiable(observers) {
    if (_branches.isEmpty) {
      throw ArgumentError.value(branches, 'branches', 'Must not be empty.');
    }
    if (initialBranchIndex < 0 || initialBranchIndex >= _branches.length) {
      throw RangeError.range(
        initialBranchIndex,
        0,
        _branches.length - 1,
        'initialBranchIndex',
      );
    }

    _currentIndex = initialBranchIndex;
    _rootRouter = LxRouter(
      routes: rootRoutes,
      globalGuards: globalGuards,
      observers: _observers,
      maxRedirects: maxRedirects,
    );
    _rootRouter.addListener(_onChildChanged);

    for (final branch in _branches) {
      final branchRouter = LxRouter(
        routes: branch.routes,
        initialLocation: branch.initialLocation,
        globalGuards: <LxRouteGuard>[...globalGuards, ...branch.guards],
        observers: _observers,
        maxRedirects: branch.maxRedirects,
      )..addListener(_onChildChanged);
      _branchRouters.add(branchRouter);
    }
  }

  final List<LxNavigationBranch> _branches;
  final List<LxRouter> _branchRouters;
  final List<LxNavigationObserver> _observers;
  late final LxRouter _rootRouter;
  final List<void Function()> _listeners = <void Function()>[];

  late int _currentIndex;
  bool _disposed = false;

  /// Declared branch definitions.
  List<LxNavigationBranch> get branches => _branches;

  /// Active branch index.
  int get currentIndex => _currentIndex;

  /// Active branch definition.
  LxNavigationBranch get currentBranch => _branches[_currentIndex];

  /// Active branch [LxRouter] owning the current tab stack.
  LxRouter get currentBranchRouter => _branchRouters[_currentIndex];

  /// Router owning root/overlay routes above the shell, if any exist on its
  /// stack.
  LxRouter get rootRouter => _rootRouter;

  /// Returns the branch router for [index].
  LxRouter branchAt(int index) => _branchRouters[index];

  /// Whether a root overlay route is currently active above the shell tabs.
  bool get hasRootOverlay => _rootRouter.stack.isNotEmpty;

  /// Effective top entry: root overlay entry if active, otherwise active branch
  /// top entry.
  LxNavigationEntry? get current =>
      hasRootOverlay ? _rootRouter.current : currentBranchRouter.current;

  /// Effective active location string.
  String? get currentLocation => current?.location;

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  /// Registers a listener invoked on branch switches or any child stack change.
  void addListener(void Function() listener) {
    if (_disposed || _listeners.contains(listener)) return;
    _listeners.add(listener);
  }

  /// Removes a previously registered listener.
  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  /// Evaluates guards across all branch initial locations.
  Future<void> initialize() async {
    for (final router in _branchRouters) {
      if (_disposed) return;
      await router.initialize();
    }
  }

  /// Switches the active branch to [index], optionally resetting that branch's
  /// stack to its `initialLocation` when [resetToInitial] is `true`.
  ///
  /// When [resetToInitial] is enabled, guards on [index]'s `initialLocation`
  /// run *before* switching the active branch or dismissing any root overlay.
  Future<void> selectBranch(
    int index, {
    bool resetToInitial = false,
    bool dismissRootOverlay = true,
  }) async {
    if (_disposed) return;
    RangeError.checkValidIndex(index, _branchRouters, 'index');

    await _branchRouters[index].runWithNotificationsSuppressed(() async {
      if (resetToInitial) {
        final resetResult = await _branchRouters[index].go(
          _branches[index].initialLocation,
        );
        if (!resetResult.isCommitted) {
          return;
        }
      }

      var mutated = false;
      if (dismissRootOverlay && _rootRouter.stack.isNotEmpty) {
        _rootRouter.clearStack();
        mutated = true;
      }

      if (_currentIndex != index) {
        _currentIndex = index;
        mutated = true;
      }

      if (mutated) {
        _notifyListeners();
      }
    });
  }

  /// Navigates within a matching branch (switching to it automatically) or
  /// falls back to [rootRouter] when only root routes match [location].
  ///
  /// Branch switching happens atomically **after** guards approve navigation;
  /// if a guard rejects the target, [_currentIndex] stays unchanged.
  Future<LxNavigationResult> go(String location, {Object? extra}) async {
    if (_disposed) {
      return LxNavigationResult(
        status: LxNavigationStatus.cancelled,
        requestedLocation: location,
        reason: 'Shell router has been disposed.',
      );
    }

    // Active branch first.
    if (currentBranchRouter.matcher.match(location) != null) {
      final result = await currentBranchRouter.go(location, extra: extra);
      if (result.isCommitted && _rootRouter.stack.isNotEmpty) {
        _rootRouter.clearStack();
        _notifyListeners();
      }
      return result;
    }

    // Sibling branches next: switch index only if guards commit navigation.
    for (var i = 0; i < _branchRouters.length; i++) {
      if (i == _currentIndex) continue;
      if (_branchRouters[i].matcher.match(location) != null) {
        final result = await _branchRouters[i].runWithNotificationsSuppressed(
          () async {
            final navigation = await _branchRouters[i].go(
              location,
              extra: extra,
            );
            if (navigation.isCommitted) {
              if (_rootRouter.stack.isNotEmpty) {
                _rootRouter.clearStack();
              }
              _currentIndex = i;
              _notifyListeners();
            }
            return navigation;
          },
        );
        return result;
      }
    }

    return _rootRouter.go(location, extra: extra);
  }

  /// Pushes onto [rootRouter] when [useRootNavigator] is `true`, otherwise
  /// searches the active branch, sibling branches (switching branch atomically
  /// if committed), and finally [rootRouter].
  Future<T?> push<T>(
    String location, {
    bool useRootNavigator = false,
    Object? extra,
  }) async {
    if (_disposed) return null;

    if (useRootNavigator) {
      return _rootRouter.push<T>(location, extra: extra);
    }

    if (currentBranchRouter.matcher.match(location) != null) {
      return currentBranchRouter.push<T>(location, extra: extra);
    }

    for (var i = 0; i < _branchRouters.length; i++) {
      if (i == _currentIndex) continue;
      if (_branchRouters[i].matcher.match(location) != null) {
        late final Future<T?> popFuture;
        final commitResult = await _branchRouters[i]
            .runWithNotificationsSuppressed(() async {
              final (navigation, result) = _branchRouters[i].pushTrackable<T>(
                location,
                extra: extra,
              );
              final committed = await navigation;
              if (!committed.isCommitted) {
                return committed;
              }
              if (_rootRouter.stack.isNotEmpty) {
                _rootRouter.clearStack();
              }
              _currentIndex = i;
              _notifyListeners();
              popFuture = result;
              return committed;
            });
        if (!commitResult.isCommitted) {
          return null;
        }
        return popFuture;
      }
    }

    if (_rootRouter.matcher.match(location) != null) {
      return _rootRouter.push<T>(location, extra: extra);
    }

    return currentBranchRouter.push<T>(location, extra: extra);
  }

  /// Pops the root overlay first if present, otherwise pops inside the active
  /// branch router.
  bool pop<T>([T? result]) {
    if (_disposed) return false;
    if (_rootRouter.stack.isNotEmpty) {
      final removed = _rootRouter.popTopOverlay<T>(result);
      return removed;
    }
    return currentBranchRouter.pop<T>(result);
  }

  /// Serializes active branch index, all branch stacks, and root stack for
  /// state restoration across app restarts.
  Map<String, Object?> saveState() => <String, Object?>{
    'currentIndex': _currentIndex,
    'branches': <List<String>>[
      for (final router in _branchRouters) router.saveState(),
    ],
    'root': _rootRouter.saveState(),
  };

  /// Restores active branch and preserved stacks from a previous [saveState]
  /// snapshot.
  ///
  /// The snapshot is treated as untrusted persisted data: malformed shapes
  /// (for example numbers in a stack or a non-list branches field) are ignored
  /// instead of throwing a cast error.
  void restoreState(Map<String, Object?> snapshot) {
    if (_disposed) return;
    final rawIndex = snapshot['currentIndex'];
    if (rawIndex is int && rawIndex >= 0 && rawIndex < _branchRouters.length) {
      _currentIndex = rawIndex;
    }
    final rawBranches = snapshot['branches'];
    if (rawBranches is List) {
      final count = rawBranches.length < _branchRouters.length
          ? rawBranches.length
          : _branchRouters.length;
      for (var i = 0; i < count; i++) {
        final rawStack = rawBranches[i];
        if (rawStack is List) {
          _branchRouters[i].restoreState(_stringLocations(rawStack));
        }
      }
    }
    final rawRoot = snapshot['root'];
    if (rawRoot is List) {
      _rootRouter.restoreState(_stringLocations(rawRoot));
    }
    _notifyListeners();
  }

  static List<String> _stringLocations(List<Object?> raw) => <String>[
    for (final item in raw)
      if (item is String) item,
  ];

  void _onChildChanged() {
    _notifyListeners();
  }

  void _notifyListeners() {
    if (_disposed || _listeners.isEmpty) return;
    final snapshot = List<void Function()>.of(_listeners);
    for (final listener in snapshot) {
      if (!_disposed && _listeners.contains(listener)) {
        listener();
      }
    }
  }

  /// Disposes the root router and every branch router cleanly.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _rootRouter.removeListener(_onChildChanged);
    _rootRouter.dispose();
    for (final router in _branchRouters) {
      router.removeListener(_onChildChanged);
      router.dispose();
    }
    _listeners.clear();
  }
}
