import 'dart:async';

import 'package:logixa_router/logixa_router.dart';
import 'package:test/test.dart';

class _RecordingObserver extends LxNavigationObserver {
  final List<String> events = <String>[];

  @override
  void onPush(LxNavigationEntry entry, LxNavigationEntry? previous) {
    events.add('push:${entry.match.route.name}');
  }

  @override
  void onPop(
    LxNavigationEntry entry,
    LxNavigationEntry? current,
    Object? result,
  ) {
    events.add('pop:${entry.match.route.name}:$result');
  }

  @override
  void onReplace(
    LxNavigationEntry nextEntry,
    List<LxNavigationEntry> previousStack,
  ) {
    events.add('replace:${nextEntry.match.route.name}');
  }

  @override
  void onRedirect(String from, String to) {
    events.add('redirect:$from->$to');
  }

  @override
  void onRejected(String location, LxNavigationStatus status, String? reason) {
    events.add('rejected:${status.name}:$location');
  }
}

void main() {
  group('LxRouter Navigation Engine & Guards', () {
    test(
      'supports push, pop with typed result, popUntil, replace, and go',
      () async {
        final observer = _RecordingObserver();
        var notifications = 0;

        final router = LxRouter(
          initialLocation: '/',
          observers: [observer],
          routes: [
            const LxRoute(name: 'home', path: '/'),
            const LxRoute(name: 'orders', path: '/orders'),
            const LxRoute(name: 'order-edit', path: '/orders/:id/edit'),
            const LxRoute(name: 'login', path: '/login'),
          ],
        )..addListener(() => notifications++);

        expect(router.current?.match.route.name, 'home');
        expect(router.canPop, isFalse);

        // Push orders
        unawaited(router.pushNamed<void>('orders'));
        await Future<void>.delayed(Duration.zero);
        expect(router.stack.length, 2);
        expect(router.canPop, isTrue);

        // Push order-edit and await typed boolean result
        final editResultFuture = router.pushNamed<bool>(
          'order-edit',
          pathParameters: {'id': '91'},
        );
        await Future<void>.delayed(Duration.zero);
        expect(router.current?.match.route.name, 'order-edit');
        expect(router.stack.length, 3);

        expect(router.pop<bool>(true), isTrue);
        expect(await editResultFuture, isTrue);
        expect(router.current?.match.route.name, 'orders');

        // Replace top with login
        final rep = await router.replace('/login');
        expect(rep.isCommitted, isTrue);
        expect(router.stack.map((e) => e.match.route.name), ['home', 'login']);

        // Pop back to home via popUntil
        router.popUntil((e) => e.match.route.name == 'home');
        expect(router.stack.length, 1);
        expect(router.canPop, isFalse);

        expect(notifications, greaterThanOrEqualTo(4));
        expect(observer.events, contains('push:orders'));
        expect(observer.events, contains('push:order-edit'));
        expect(observer.events, contains('pop:order-edit:true'));

        router.dispose();
      },
    );

    test(
      'executes async guards, redirects, and detects redirect loops',
      () async {
        var authenticated = false;
        final observer = _RecordingObserver();

        final authGuard = LxGuardCallback((context) async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          if (!authenticated && context.routeName != 'login') {
            return LxGuardResult.redirect(
              '/login?next=${context.location.path}',
            );
          }
          return const LxGuardResult.allow();
        });

        final router = LxRouter(
          initialLocation: '/',
          globalGuards: [authGuard],
          observers: [observer],
          routes: [
            const LxRoute(name: 'home', path: '/'),
            const LxRoute(name: 'login', path: '/login'),
            const LxRoute(name: 'admin', path: '/admin'),
          ],
        );

        final redirected = await router.go('/admin');
        expect(redirected.isCommitted, isTrue);
        expect(router.current?.match.route.name, 'login');
        expect(router.current?.match.queryParameters['next'], '/admin');
        expect(redirected.redirectHistory, ['/admin', '/login?next=%2Fadmin']);

        authenticated = true;
        final allowed = await router.go('/admin');
        expect(allowed.isCommitted, isTrue);
        expect(router.current?.match.route.name, 'admin');

        // Loop guard test
        final loopRouter = LxRouter(
          routes: [
            LxRoute(
              name: 'a',
              path: '/a',
              guards: [
                LxGuardCallback((_) => const LxGuardResult.redirect('/b')),
              ],
            ),
            LxRoute(
              name: 'b',
              path: '/b',
              guards: [
                LxGuardCallback((_) => const LxGuardResult.redirect('/a')),
              ],
            ),
          ],
        );

        final loopResult = await loopRouter.go('/a');
        expect(loopResult.status, LxNavigationStatus.redirectLoop);
        expect(loopRouter.stack, isEmpty);

        router.dispose();
        loopRouter.dispose();
      },
    );

    test(
      'supersedes stale async navigation safely without corrupting stack',
      () async {
        final slowCompleter = Completer<LxGuardResult>();

        final router = LxRouter(
          initialLocation: '/',
          routes: [
            const LxRoute(name: 'home', path: '/'),
            LxRoute(
              name: 'slow',
              path: '/slow',
              guards: [LxGuardCallback((_) => slowCompleter.future)],
            ),
            const LxRoute(name: 'fast', path: '/fast'),
          ],
        );

        // Start slow navigation, then immediately call go('/fast')
        final slowFuture = router.go('/slow');
        final fastResult = await router.go('/fast');
        expect(fastResult.isCommitted, isTrue);
        expect(router.current?.match.route.name, 'fast');

        // Now slow guard finally completes with allow -> must be cancelled!
        slowCompleter.complete(const LxGuardResult.allow());
        final slowResult = await slowFuture;
        expect(slowResult.status, LxNavigationStatus.cancelled);
        expect(router.current?.match.route.name, 'fast');
        expect(router.stack.length, 1);

        router.dispose();
      },
    );

    test('route guard rejection leaves stack unchanged and notFound handles '
        'unknown paths', () async {
      final router = LxRouter(
        initialLocation: '/',
        routes: [
          const LxRoute(name: 'home', path: '/'),
          LxRoute(
            name: 'locked',
            path: '/locked',
            guards: [
              LxGuardCallback(
                (_) => const LxGuardResult.reject(reason: 'Forbidden'),
              ),
            ],
          ),
        ],
      );

      final rejected = await router.go('/locked');
      expect(rejected.status, LxNavigationStatus.rejected);
      expect(rejected.reason, 'Forbidden');
      expect(router.current?.match.route.name, 'home');

      final missing = await router.go('/does-not-exist');
      expect(missing.status, LxNavigationStatus.notFound);
      expect(router.current?.match.route.name, 'home');

      router.dispose();
    });

    test('a throwing guard rejects navigation instead of escaping', () async {
      final observer = _RecordingObserver();
      final router = LxRouter(
        initialLocation: '/',
        observers: [observer],
        routes: [
          const LxRoute(name: 'home', path: '/'),
          LxRoute(
            name: 'boom',
            path: '/boom',
            guards: [
              LxGuardCallback((_) => throw StateError('guard exploded')),
            ],
          ),
        ],
      );

      // The exception must not bubble out of go(); it becomes a structured
      // rejection with a diagnostic reason and the stack is untouched.
      final result = await router.go('/boom');
      expect(result.status, LxNavigationStatus.rejected);
      expect(result.reason, contains('guard exploded'));
      expect(router.current?.match.route.name, 'home');
      expect(observer.events, contains('rejected:rejected:/boom'));

      // The router is still usable after the failed guard.
      final home = await router.go('/');
      expect(home.isCommitted, isTrue);
      router.dispose();
    });
  });
}
