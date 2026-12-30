import 'package:logixa_router/logixa_router.dart';
import 'package:test/test.dart';

void main() {
  group('LxRouteMatcher', () {
    late LxRouteMatcher matcher;

    setUp(() {
      matcher = LxRouteMatcher(
        routes: [
          const LxRoute(name: 'home', path: '/'),
          const LxRoute(name: 'users', path: '/users'),
          const LxRoute(name: 'user', path: '/users/:id'),
          const LxRoute(name: 'user-settings', path: '/users/:id/settings'),
        ],
      );
    });

    test('matches root route', () {
      expect(matcher.match('/')?.route.name, 'home');
    });

    test('extracts path and query parameters', () {
      final result = matcher.match('/users/42?tab=activity');
      expect(result?.route.name, 'user');
      expect(result?.pathParameters['id'], '42');
      expect(result?.queryParameters['tab'], 'activity');
    });

    test('prefers more specific static route', () {
      final result = LxRouteMatcher(
        routes: [
          const LxRoute(name: 'dynamic', path: '/users/:id'),
          const LxRoute(name: 'settings', path: '/users/settings'),
        ],
      ).match('/users/settings');

      expect(result?.route.name, 'settings');
    });

    test('does not prefix-match unrelated segments', () {
      expect(matcher.match('/users-old'), isNull);
    });

    test('does not match when extra segments remain', () {
      expect(matcher.match('/users/42/extra'), isNull);
    });

    test('returns null for unknown route', () {
      expect(matcher.match('/missing'), isNull);
    });

    test('rejects duplicate route names', () {
      expect(
        () => LxRouteMatcher(
          routes: [
            const LxRoute(name: 'same', path: '/a'),
            const LxRoute(name: 'same', path: '/b'),
          ],
        ),
        throwsArgumentError,
      );
    });

    test('rejects non-absolute paths', () {
      expect(
        () => LxRouteMatcher(
          routes: [const LxRoute(name: 'invalid', path: 'users')],
        ),
        throwsArgumentError,
      );
    });
  });
}
