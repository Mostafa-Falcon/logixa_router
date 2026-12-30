// Examples demonstrate results on stdout, so `avoid_print` does not apply.
// ignore_for_file: avoid_print

/// Runnable example of route declaration and deterministic matching.
///
/// Run from the package root with: `dart run example/main.dart`.
library;

import 'package:logixa_router/logixa_router.dart';

void main() {
  final matcher = LxRouteMatcher(
    routes: [
      const LxRoute(name: 'home', path: '/'),
      const LxRoute(name: 'user-details', path: '/users/:userId'),
      const LxRoute(name: 'user-tab', path: '/users/:userId/:tab?'),
    ],
  );

  // Static segment wins over a parameter, and required over optional.
  final match = matcher.match('/users/42/activity?sort=recent#notes');
  if (match == null) {
    throw StateError('Expected the example location to match a route.');
  }

  print('Route: ${match.route.name}'); // user-tab
  print('Path: ${match.location.path}'); // /users/42/activity
  print('User: ${match.pathParameters['userId']}'); // 42
  print('Tab: ${match.pathParameters['tab']}'); // activity
  print('Sort: ${match.queryParameters['sort']}'); // recent
  print('Fragment: ${match.fragment}'); // notes

  // Named lookup avoids hardcoding path patterns at call sites.
  final details = matcher.byName('user-details');
  print('Details path: ${details?.path}'); // /users/:userId
}
