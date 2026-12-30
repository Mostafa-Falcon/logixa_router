import 'dart:async';

import 'package:logixa_router/src/model/route_location.dart';

/// Result returned by an [LxRouteGuard] evaluation.
sealed class LxGuardResult {
  const LxGuardResult();

  /// Permits navigation to continue to the matched destination.
  const factory LxGuardResult.allow() = LxGuardAllow;

  /// Cancels navigation and leaves the current navigation stack untouched.
  const factory LxGuardResult.reject({String? reason}) = LxGuardReject;

  /// Redirects navigation to [location].
  const factory LxGuardResult.redirect(String location) = LxGuardRedirect;
}

/// Guard decision permitting navigation to proceed.
final class LxGuardAllow extends LxGuardResult {
  /// Creates an allow guard decision.
  const LxGuardAllow();
}

/// Guard decision rejecting navigation with an optional diagnostic [reason].
final class LxGuardReject extends LxGuardResult {
  /// Creates a rejection guard decision.
  const LxGuardReject({this.reason});

  /// Optional human-readable reason for rejection.
  final String? reason;
}

/// Guard decision redirecting navigation to [location].
final class LxGuardRedirect extends LxGuardResult {
  /// Creates a redirect guard decision targeting [location].
  const LxGuardRedirect(this.location);

  /// Target URI location to redirect to.
  final String location;
}

/// Snapshot of the pending navigation request passed to an [LxRouteGuard].
class LxNavigationContext {
  /// Creates an immutable navigation guard context.
  LxNavigationContext({
    required this.routeName,
    required this.routePath,
    required this.location,
    required Map<String, String> pathParameters,
    required List<String> redirectHistory,
    this.extra,
  }) : pathParameters = Map<String, String>.unmodifiable(pathParameters),
       redirectHistory = List<String>.unmodifiable(redirectHistory);

  /// Name of the matched route.
  final String routeName;

  /// Pattern of the matched route.
  final String routePath;

  /// Parsed destination location.
  final LxRouteLocation location;

  /// Extracted path parameters for the destination route.
  final Map<String, String> pathParameters;

  /// Optional opaque payload passed with the navigation call.
  final Object? extra;

  /// Canonical locations already visited during redirect resolution.
  final List<String> redirectHistory;
}

/// Intercepts navigation before a route commits to the stack.
// ignore: one_member_abstracts
abstract interface class LxRouteGuard {
  /// Evaluates whether navigation described by [context] should be allowed,
  /// redirected, or rejected.
  FutureOr<LxGuardResult> evaluate(LxNavigationContext context);
}

/// Convenience [LxRouteGuard] backed by a synchronous or asynchronous callback.
class LxGuardCallback implements LxRouteGuard {
  /// Creates a guard delegating evaluation to [handler].
  const LxGuardCallback(this.handler);

  /// Guard evaluation callback.
  final FutureOr<LxGuardResult> Function(LxNavigationContext context) handler;

  @override
  FutureOr<LxGuardResult> evaluate(LxNavigationContext context) =>
      handler(context);
}
