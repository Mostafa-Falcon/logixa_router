import 'package:logixa_router/src/navigation/navigation_entry.dart';

/// Outcome status of a programmatic navigation request.
enum LxNavigationStatus {
  /// Navigation committed to the stack.
  committed,

  /// Navigation was blocked by a route guard.
  rejected,

  /// Navigation could not find any matching route.
  notFound,

  /// Navigation was superseded by a newer concurrent navigation call.
  cancelled,

  /// Redirect chain exceeded the configured cycle/depth limit.
  redirectLoop,
}

/// Structured outcome returned by `LxRouter` navigation operations.
class LxNavigationResult {
  /// Creates a navigation outcome record.
  const LxNavigationResult({
    required this.status,
    required this.requestedLocation,
    this.resolvedEntry,
    this.redirectHistory = const <String>[],
    this.reason,
  });

  /// Outcome status.
  final LxNavigationStatus status;

  /// Original target location passed to the router.
  final String requestedLocation;

  /// Committed stack entry when [status] is [LxNavigationStatus.committed].
  final LxNavigationEntry? resolvedEntry;

  /// Ordered canonical locations visited through redirects, if any.
  final List<String> redirectHistory;

  /// Optional diagnostic reason (for example guard rejection reason or loop
  /// description).
  final String? reason;

  /// Whether navigation successfully committed to the stack.
  bool get isCommitted => status == LxNavigationStatus.committed;
}

/// Lifecycle observer receiving events emitted by `LxRouter`.
abstract class LxNavigationObserver {
  /// Creates an observer instance.
  const LxNavigationObserver();

  /// Called when an entry is pushed onto the stack.
  void onPush(LxNavigationEntry entry, LxNavigationEntry? previous) {}

  /// Called when the top entry is popped from the stack.
  void onPop(
    LxNavigationEntry entry,
    LxNavigationEntry? current,
    Object? result,
  ) {}

  /// Called when `go` or `replace`/`pushReplacement` alters the stack.
  void onReplace(
    LxNavigationEntry nextEntry,
    List<LxNavigationEntry> previousStack,
  ) {}

  /// Called whenever a guard redirects navigation from [from] to [to].
  void onRedirect(String from, String to) {}

  /// Called when a navigation request is blocked or encounters a route failure.
  void onRejected(String location, LxNavigationStatus status, String? reason) {}
}
