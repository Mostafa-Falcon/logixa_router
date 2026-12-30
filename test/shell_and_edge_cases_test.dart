import 'dart:async';

import 'package:logixa_router/logixa_router.dart';
import 'package:test/test.dart';

enum _ReportTab { summary, ledger, audit }

void main() {
  group('LxRouteParam typed codecs', () {
    test('decodes, validates constraints, and encodes without codegen', () {
      const idParam = LxIntParam('id', nonNegativeOnly: true);
      const tabParam = LxEnumParam<_ReportTab>('tab', _ReportTab.values);
      const exactParam = LxBoolParam('exact');
      const rateParam = LxDoubleParam('rate');

      final matcher = LxRouteMatcher(
        routes: [
          LxRoute(
            name: 'report',
            path: '/reports/:id/:tab',
            constraints: {idParam.name: idParam.constraintPattern},
          ),
        ],
      );

      final path = matcher.buildPath(
        'report',
        pathParameters: {
          idParam.name: idParam.encode(42),
          tabParam.name: tabParam.encode(_ReportTab.ledger),
        },
        queryParameters: {
          exactParam.name: exactParam.encode(true),
          rateParam.name: rateParam.encode(0.15),
        },
      );

      final match = matcher.match(path)!;
      expect(idParam.requireFromMatch(match), 42);
      expect(tabParam.requireFromMatch(match), _ReportTab.ledger);
      expect(exactParam.fromMatch(match), isTrue);
      expect(rateParam.fromMatch(match), closeTo(0.15, 1e-12));

      expect(idParam.decode('-5'), isNull);
      expect(rateParam.decode('NaN'), isNull);
      expect(
        () => tabParam.requireFromMatch(matcher.match('/reports/42/unknown')!),
        throwsFormatException,
      );
    });
  });

  group('LxShellRouter & Stateful Branch Stacks', () {
    test('preserves independent branch stacks, supports root overlays, and '
        'restores state', () async {
      final shell = LxShellRouter(
        branches: [
          const LxNavigationBranch(
            name: 'orders',
            initialLocation: '/orders',
            routes: [
              LxRoute(name: 'orders', path: '/orders'),
              LxRoute(name: 'order-detail', path: '/orders/:id'),
            ],
          ),
          const LxNavigationBranch(
            name: 'settings',
            initialLocation: '/settings',
            routes: [
              LxRoute(name: 'settings', path: '/settings'),
              LxRoute(name: 'billing', path: '/settings/billing'),
            ],
          ),
        ],
        rootRoutes: const [LxRoute(name: 'auth-modal', path: '/auth-modal')],
      );

      expect(shell.currentIndex, 0);
      expect(shell.currentLocation, '/orders');

      // Push inside branch 0
      unawaited(shell.push<void>('/orders/77'));
      await Future<void>.delayed(Duration.zero);
      expect(shell.currentLocation, '/orders/77');

      // Switch to branch 1 -> pushes /settings/billing
      await shell.selectBranch(1);
      expect(shell.currentLocation, '/settings');
      unawaited(shell.push<void>('/settings/billing'));
      await Future<void>.delayed(Duration.zero);
      expect(shell.currentLocation, '/settings/billing');

      // Switching back to branch 0 restores /orders/77 stack intact!
      await shell.selectBranch(0);
      expect(shell.currentLocation, '/orders/77');
      expect(shell.currentBranchRouter.stack, hasLength(2));

      // Root modal sits over the active branch and pops returning a typed value
      final modalFuture = shell.push<bool>(
        '/auth-modal',
        useRootNavigator: true,
      );
      await Future<void>.delayed(Duration.zero);
      expect(shell.hasRootOverlay, isTrue);
      expect(shell.currentLocation, '/auth-modal');

      expect(shell.pop<bool>(true), isTrue);
      expect(await modalFuture, isTrue);
      expect(shell.hasRootOverlay, isFalse);
      expect(shell.currentLocation, '/orders/77');

      // Double-tap reset on branch 0 collapses back to initialLocation
      await shell.selectBranch(0, resetToInitial: true);
      expect(shell.currentLocation, '/orders');
      expect(shell.currentBranchRouter.stack, hasLength(1));

      // Save & restore full state into a fresh shell
      await shell.selectBranch(1);
      final saved = shell.saveState();

      final restoredShell = LxShellRouter(
        branches: shell.branches,
        rootRoutes: const [LxRoute(name: 'auth-modal', path: '/auth-modal')],
      )..restoreState(saved);

      expect(restoredShell.currentIndex, 1);
      expect(restoredShell.currentLocation, '/settings/billing');
      expect(restoredShell.branchAt(1).stack, hasLength(2));

      shell.dispose();
      restoredShell.dispose();
    });

    test(
      'shell listeners observe one consistent state on cross-branch go',
      () async {
        final shell = LxShellRouter(
          branches: const [
            LxNavigationBranch(
              name: 'orders',
              initialLocation: '/orders',
              routes: [
                LxRoute(name: 'orders', path: '/orders'),
                LxRoute(name: 'order-detail', path: '/orders/:id'),
              ],
            ),
            LxNavigationBranch(
              name: 'settings',
              initialLocation: '/settings',
              routes: [
                LxRoute(name: 'settings', path: '/settings'),
                LxRoute(name: 'billing', path: '/settings/billing'),
              ],
            ),
          ],
        );
        addTearDown(shell.dispose);

        final observed = <(int index, String? location)>[];
        shell.addListener(() {
          observed.add((shell.currentIndex, shell.currentLocation));
        });

        final result = await shell.go('/settings/billing');
        expect(result.isCommitted, isTrue);
        expect(shell.currentIndex, 1);
        expect(shell.currentLocation, '/settings/billing');
        expect(observed, [(1, '/settings/billing')]);
      },
    );

    test('restoreState ignores malformed shapes and non-string locations', () {
      final shell = LxShellRouter(
        branches: const [
          LxNavigationBranch(
            name: 'orders',
            initialLocation: '/orders',
            routes: [
              LxRoute(name: 'orders', path: '/orders'),
              LxRoute(name: 'order-detail', path: '/orders/:id'),
            ],
          ),
          LxNavigationBranch(
            name: 'settings',
            initialLocation: '/settings',
            routes: [
              LxRoute(name: 'settings', path: '/settings'),
              LxRoute(name: 'billing', path: '/settings/billing'),
            ],
          ),
        ],
        rootRoutes: const [LxRoute(name: 'auth-modal', path: '/auth-modal')],
      );
      addTearDown(shell.dispose);

      expect(
        () => shell.restoreState({
          'currentIndex': 99,
          'branches': [
            [123, '/orders/77'],
            'not-a-list',
          ],
          'root': [null, '/auth-modal', 42],
        }),
        returnsNormally,
      );
      expect(shell.currentIndex, 0);
      expect(shell.currentLocation, '/auth-modal');
      expect(shell.hasRootOverlay, isTrue);
      expect(shell.branchAt(0).current?.location, '/orders/77');

      expect(
        () => shell.restoreState({'branches': 'not-a-list', 'root': 123}),
        returnsNormally,
      );
    });
  });

  group('LxDeepLinkHandler & Concurrency Edge Matrix', () {
    test(
      'validates scheme/host/prefix and applies deep links over active stack',
      () async {
        final deepLinks = LxDeepLinkHandler(
          allowedSchemes: {'https', 'logixa'},
          allowedHosts: {'app.logixa.dev', 'open'},
          stripPrefix: '/v1',
        );

        final router = LxRouter(
          initialLocation: '/',
          notFoundLocation: '/404',
          routes: const [
            LxRoute(name: 'home', path: '/'),
            LxRoute(name: 'orders', path: '/orders/:id'),
            LxRoute(name: 'not-found', path: '/404'),
          ],
        );

        // Untrusted host is rejected cleanly
        final badHost = await deepLinks.dispatch(
          router,
          'https://evil.example.com/orders/1',
        );
        expect(badHost.status, LxNavigationStatus.rejected);
        expect(router.current?.match.route.name, 'home');

        // Valid App Link strips /v1 prefix and preserves query
        final okLink = await deepLinks.dispatch(
          router,
          'https://app.logixa.dev/v1/orders/505?mode=edit',
          pushOnStack: true,
        );
        expect(okLink.isCommitted, isTrue);
        expect(router.stack, hasLength(2));
        expect(router.current?.match.pathParameters['id'], '505');
        expect(router.current?.match.queryParameters['mode'], 'edit');

        // Unknown path automatically routes to fallback /404
        final missing = await router.go('/nonexistent/route');
        expect(missing.isCommitted, isTrue);
        expect(router.current?.match.route.name, 'not-found');
        expect(missing.redirectHistory, contains('/404'));

        router.dispose();
      },
    );

    test('push() completes null cleanly on dispose(), popUntil(), and Back '
        'during async guard cancels transition', () async {
      final gate = Completer<LxGuardResult>();

      final router = LxRouter(
        initialLocation: '/',
        routes: [
          const LxRoute(name: 'home', path: '/'),
          const LxRoute(name: 'a', path: '/a'),
          const LxRoute(name: 'b', path: '/b'),
          LxRoute(
            name: 'slow',
            path: '/slow',
            guards: [LxGuardCallback((_) => gate.future)],
          ),
        ],
      );

      final pushA = router.push<String>('/a');
      await Future<void>.delayed(Duration.zero);
      final pushB = router.push<String>('/b');
      await Future<void>.delayed(Duration.zero);

      // Trigger async slow push while on /b, then press Back (pop) mid-flight.
      final slowResultFuture = router.pushAndAwaitCommit('/slow');
      await Future<void>.delayed(Duration.zero);
      expect(router.pop<String>('from-b'), isTrue);
      expect(await pushB, 'from-b');

      // Completing slow guard afterwards must report cancelled, leaving /a top.
      gate.complete(const LxGuardResult.allow());
      final slowOutcome = await slowResultFuture;
      expect(slowOutcome.status, LxNavigationStatus.cancelled);
      expect(router.current?.match.route.name, 'a');

      // Dispose completes still-pending pushA cleanly with null.
      router.dispose();
      expect(await pushA, isNull);
    });

    test(
      'popUntil() resolves all popped pending push futures safely',
      () async {
        final router = LxRouter(
          initialLocation: '/',
          routes: const [
            LxRoute(name: 'home', path: '/'),
            LxRoute(name: 'step1', path: '/s1'),
            LxRoute(name: 'step2', path: '/s2'),
          ],
        );

        final f1 = router.push<int>('/s1');
        await Future<void>.delayed(Duration.zero);
        final f2 = router.push<int>('/s2');
        await Future<void>.delayed(Duration.zero);

        router.popUntil((e) => e.match.route.name == 'home');
        expect(await f1, isNull);
        expect(await f2, isNull);
        expect(router.stack, hasLength(1));

        router.dispose();
      },
    );

    test('shell.push routes across sibling branches and leaves branch index '
        'unchanged when guards block navigation', () async {
      var allowSettings = false;
      final shell = LxShellRouter(
        branches: [
          const LxNavigationBranch(
            name: 'orders',
            initialLocation: '/orders',
            routes: [
              LxRoute(name: 'orders', path: '/orders'),
              LxRoute(name: 'order-detail', path: '/orders/:id'),
            ],
          ),
          LxNavigationBranch(
            name: 'settings',
            initialLocation: '/settings',
            routes: [
              const LxRoute(name: 'settings', path: '/settings'),
              LxRoute(
                name: 'billing',
                path: '/settings/billing',
                guards: [
                  LxGuardCallback(
                    (_) async => allowSettings
                        ? const LxGuardResult.allow()
                        : const LxGuardResult.reject(reason: 'denied'),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(shell.dispose);

      expect(shell.currentIndex, 0);

      // Guard rejection on cross-branch push keeps user on Orders branch.
      final blockedPush = await shell.push<String>('/settings/billing');
      expect(blockedPush, isNull);
      expect(shell.currentIndex, 0);
      expect(shell.currentBranchRouter.current?.match.route.name, 'orders');

      // Guard rejection on cross-branch go() also keeps currentIndex atomic.
      final blockedGo = await shell.go('/settings/billing');
      expect(blockedGo.isCommitted, isFalse);
      expect(shell.currentIndex, 0);

      // Once allowed, cross-branch push activates Settings and awaits result.
      allowSettings = true;
      final resultFuture = shell.push<String>('/settings/billing');
      await Future<void>.delayed(Duration.zero);
      expect(shell.currentIndex, 1);
      expect(shell.currentBranchRouter.current?.match.route.name, 'billing');
      expect(shell.pop<String>('saved'), isTrue);
      expect(await resultFuture, 'saved');
    });

    test('LxRouter.restoreState ignores malformed URIs and restores notFound '
        'when empty', () {
      final router = LxRouter(
        initialLocation: '/',
        notFoundLocation: '/404',
        routes: const [
          LxRoute(name: 'home', path: '/'),
          LxRoute(name: 'orders', path: '/orders'),
          LxRoute(name: 'not-found', path: '/404'),
        ],
      );
      addTearDown(router.dispose);

      router.restoreState(const ['::invalid::uri%%', '/does-not-exist']);
      expect(router.current?.match.route.name, 'not-found');
    });
  });
}
