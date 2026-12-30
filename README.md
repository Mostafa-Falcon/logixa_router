# Logixa Router

A routing foundation for Dart and Flutter applications.

> Initial development scaffold. This package is not yet a production-ready Flutter router.

## Design goals

- Pure-Dart route definitions and path matching.
- Typed route parameters and query parameters at the boundary.
- Predictable navigation operations and stack semantics.
- Nested routes and shell navigation in later milestones.
- Guards, redirects, deep links, browser history, and restoration as separate capabilities.
- No dependency on `logixa_state` or `logixa_design_system`.

## Current scope (0.1.1)

Implemented in this initial foundation:
- Immutable route definitions.
- Named and path-based route lookup.
- Required and optional path parameters (`:id`, `:tab?`).
- Query string parsing.
- Exact segment matching ( `/users` does not match `/users-old` ).
- Deterministic route precedence: static segments before parameters, then optional parameters.

Not implemented yet:
- Flutter Navigator integration.
- Navigation stack (`push`, `pop`, `go`, `replace`, `popUntil`).
- Nested and shell routes.
- Guards and redirects.
- Deep-link platform integration.
- Browser history and state restoration.
- Page transitions and error-page integration.

## Quick start

```dart
import 'package:logixa_router/logixa_router.dart';

final router = LxRouteMatcher(
  routes: [
    LxRoute(
      name: 'home',
      path: '/',
    ),
    LxRoute(
      name: 'user-details',
      path: '/users/:userId',
    ),
  ],
);

final match = router.match('/users/42?tab=activity');

print(match?.route.name); // user-details
print(match?.pathParameters['userId']); // 42
print(match?.queryParameters['tab']); // activity
```

## Example

A runnable example is available in [`example/main.dart`](example/main.dart):

```bash
dart run example/main.dart
```

## Engineering policy

The public API is intentionally small at this stage. Navigation, platform integration, and lifecycle behavior will be added only with corresponding tests. No compatibility or production-readiness claim is made until the full test matrix and Flutter integration are implemented and executed.
