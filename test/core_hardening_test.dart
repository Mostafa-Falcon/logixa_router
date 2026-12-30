import 'package:logixa_router/logixa_router.dart';
import 'package:test/test.dart';

void main() {
  group('Stage 1 Core Hardening', () {
    test('optional parameters backtrack cleanly in middle of pattern', () {
      final matcher = LxRouteMatcher(
        routes: [const LxRoute(name: 'user-tab', path: '/users/:id?/:tab')],
      );

      final skipped = matcher.match('/users/activity');
      expect(skipped, isNotNull);
      expect(skipped!.route.name, 'user-tab');
      expect(skipped.pathParameters.containsKey('id'), isFalse);
      expect(skipped.pathParameters['tab'], 'activity');

      final both = matcher.match('/users/42/activity');
      expect(both, isNotNull);
      expect(both!.pathParameters['id'], '42');
      expect(both.pathParameters['tab'], 'activity');
    });

    test('optional parameter skips to match trailing static segment', () {
      final matcher = LxRouteMatcher(
        routes: [
          const LxRoute(name: 'user-settings', path: '/users/:id?/settings'),
        ],
      );

      final selfSettings = matcher.match('/users/settings');
      expect(selfSettings, isNotNull);
      expect(selfSettings!.pathParameters, isEmpty);

      final targetSettings = matcher.match('/users/99/settings');
      expect(targetSettings, isNotNull);
      expect(targetSettings!.pathParameters['id'], '99');
    });

    test('lexicographical specificity prefers earlier static segment over '
        'longer later-static pattern', () {
      final matcher = LxRouteMatcher(
        routes: [
          const LxRoute(
            name: 'dynamic-first',
            path: '/:section/very-long-static-segment',
          ),
          const LxRoute(name: 'static-first', path: '/settings/:id'),
        ],
      );

      final match = matcher.match('/settings/very-long-static-segment');
      expect(match?.route.name, 'static-first');
      expect(match?.pathParameters['id'], 'very-long-static-segment');
    });

    test('exact static route beats route with skipped optional parameter', () {
      final matcher = LxRouteMatcher(
        routes: [
          const LxRoute(name: 'users-optional', path: '/users/:id?'),
          const LxRoute(name: 'users-index', path: '/users'),
        ],
      );

      expect(matcher.match('/users')?.route.name, 'users-index');
      expect(matcher.match('/users/7')?.route.name, 'users-optional');
    });

    test('detects truly ambiguous routes with identical specificity', () {
      final matcher = LxRouteMatcher(
        routes: [
          const LxRoute(name: 'by-id', path: '/users/:id'),
          const LxRoute(name: 'by-handle', path: '/users/:handle'),
        ],
      );

      expect(() => matcher.match('/users/alice'), throwsStateError);
    });

    test('LxRouteLocation generative constructor enforces immutability', () {
      final mutableSegments = <String>['users', '42'];
      final mutableQuery = <String, String>{'tab': 'info'};
      final mutableAll = <String, List<String>>{
        'tag': <String>['dart', 'flutter'],
      };

      final location = LxRouteLocation(
        path: '/users/42',
        pathSegments: mutableSegments,
        queryParameters: mutableQuery,
        queryParametersAll: mutableAll,
        fragment: 'top',
      );

      // Mutating caller collections must not mutate location state.
      mutableSegments.add('hacked');
      mutableQuery['tab'] = 'evil';
      mutableAll['tag']!.add('mutated');

      expect(location.pathSegments, ['users', '42']);
      expect(location.queryParameters['tab'], 'info');
      expect(location.queryList('tag'), ['dart', 'flutter']);

      // Direct mutation on location views must throw UnsupportedError.
      expect(() => location.pathSegments.add('x'), throwsUnsupportedError);
      expect(() => location.queryParameters['x'] = 'y', throwsUnsupportedError);
      expect(
        () => location.queryParametersAll['tag']!.add('z'),
        throwsUnsupportedError,
      );
    });

    test('preserves duplicate query parameters and typed query parsing', () {
      final matcher = LxRouteMatcher(
        routes: [const LxRoute(name: 'search', path: '/search')],
      );

      final match = matcher.match(
        '/search?tag=dart&tag=flutter&page=3&ratio=1.5&exact=true&badInt=abc',
      );

      expect(match, isNotNull);
      expect(match!.queryList('tag'), ['dart', 'flutter']);
      expect(match.queryList('missing'), isEmpty);
      expect(match.queryInt('page'), 3);
      expect(match.queryInt('badInt'), isNull);
      expect(match.queryDouble('ratio'), closeTo(1.5, 1e-9));
      expect(match.queryBool('exact'), isTrue);
    });

    test('handles percent encoding, encoded slashes, unicode, trailing and '
        'repeated slashes, and absolute URLs', () {
      final matcher = LxRouteMatcher(
        routes: [const LxRoute(name: 'file', path: '/files/:name/info')],
      );

      // `%2F` stays within `:name` rather than splitting segments!
      final encodedSlash = matcher.match('/files/2026%2FQ4%20Report/info');
      expect(encodedSlash, isNotNull);
      expect(encodedSlash!.pathParameters['name'], '2026/Q4 Report');

      // Unicode segment
      final arabic = matcher.match('/files/%D9%85%D9%84%D9%81/info');
      expect(arabic?.pathParameters['name'], 'ملف');

      // Trailing and repeated slashes normalize cleanly
      final messy = matcher.match('//files///invoice-1///info/');
      expect(messy, isNotNull);
      expect(messy!.pathParameters['name'], 'invoice-1');
      expect(messy.location.path, '/files/invoice-1/info');

      // Absolute deep link URL
      final deepLink = matcher.match(
        'https://logixa.app:8443/files/spec/info?view=raw#sec2',
      );
      expect(deepLink, isNotNull);
      expect(deepLink!.location.scheme, 'https');
      expect(deepLink.location.host, 'logixa.app');
      expect(deepLink.location.port, 8443);
      expect(deepLink.fragment, 'sec2');

      // Malformed percent-encoding throws FormatException
      expect(() => matcher.match('/files/%ZZ/info'), throwsFormatException);

      // Percent-encoded space inside a literal route pattern matches & rebuilds.
      final spaceMatcher = LxRouteMatcher(
        routes: const [LxRoute(name: 'space', path: '/files/a%20b')],
      );
      expect(spaceMatcher.match('/files/a%20b')?.route.name, 'space');
      final builtSpace = spaceMatcher.buildPath('space');
      expect(builtSpace, '/files/a%20b');
      expect(spaceMatcher.match(builtSpace)?.route.name, 'space');
    });

    test('dot segments are resolved on both fast and slow parse paths while '
        'literal dots stay literal', () {
      // RFC 3986 §5.2.4: `Uri.parse` resolves dot-segments. The fast plain-path
      // shortcut must stay byte-for-byte equivalent instead of passing `.` or
      // `..` through as literal segments.
      final parent = LxRouteLocation.parse('/a/../b');
      expect(parent.path, '/b');
      expect(parent.pathSegments, ['b']);

      final current = LxRouteLocation.parse('/a/./b');
      expect(current.path, '/a/b');
      expect(current.pathSegments, ['a', 'b']);

      final aboveRoot = LxRouteLocation.parse('/..');
      expect(aboveRoot.path, '/');
      expect(aboveRoot.pathSegments, isEmpty);

      // A segment that merely contains a dot (e.g. a filename) is not a
      // dot-segment and must keep its literal value on the fast path.
      final literal = LxRouteLocation.parse('/a.b/c');
      expect(literal.path, '/a.b/c');
      expect(literal.pathSegments, ['a.b', 'c']);

      // Plain paths still take the fast path with identical canonical output.
      final plain = LxRouteLocation.parse('/users/42/');
      expect(plain.path, '/users/42');
      expect(plain.pathSegments, ['users', '42']);
    });

    test('enforces route constraints and ranks constrained over general', () {
      final matcher = LxRouteMatcher(
        routes: [
          const LxRoute(name: 'user-by-slug', path: '/users/:slug'),
          const LxRoute(
            name: 'user-by-id',
            path: '/users/:id',
            constraints: {'id': r'\d+'},
          ),
        ],
      );

      final numeric = matcher.match('/users/42');
      expect(numeric?.route.name, 'user-by-id');
      expect(numeric?.pathParameters['id'], '42');

      final slug = matcher.match('/users/mostafa');
      expect(slug?.route.name, 'user-by-slug');
      expect(slug?.pathParameters['slug'], 'mostafa');
    });

    test('supports required and optional wildcard catch-all segments', () {
      final matcher = LxRouteMatcher(
        routes: [
          const LxRoute(name: 'docs', path: '/docs/*path?'),
          const LxRoute(name: 'docs-api', path: '/docs/api'),
        ],
      );

      final rootDocs = matcher.match('/docs');
      expect(rootDocs?.route.name, 'docs');
      expect(rootDocs?.pathParameters['path'], '');

      final nestedDocs = matcher.match('/docs/guides/getting-started/intro');
      expect(nestedDocs?.route.name, 'docs');
      expect(
        nestedDocs?.pathParameters['path'],
        'guides/getting-started/intro',
      );

      // Static route beats wildcard catch-all
      expect(matcher.match('/docs/api')?.route.name, 'docs-api');

      // Non-last wildcard fails validation at matcher construction
      expect(
        () => LxRouteMatcher(
          routes: [const LxRoute(name: 'bad', path: '/docs/*rest/more')],
        ),
        throwsArgumentError,
      );
    });

    test('builds and encodes URI paths from named routes cleanly', () {
      final matcher = LxRouteMatcher(
        routes: [
          const LxRoute(
            name: 'file-view',
            path: '/files/:folder/doc/:id?',
            constraints: {'folder': '[A-Za-z0-9_/ -]+'},
          ),
          const LxRoute(name: 'assets', path: '/assets/*rest'),
        ],
      );

      final uri = matcher.buildPath(
        'file-view',
        pathParameters: {'folder': '2026/Q4'},
        queryParameters: {
          'tag': ['erp', 'sync'],
          'draft': false,
        },
        fragment: 'summary',
      );
      expect(uri, '/files/2026%2FQ4/doc?tag=erp&tag=sync&draft=false#summary');

      // Round-trip parse and match
      final roundTrip = matcher.match(uri);
      expect(roundTrip?.route.name, 'file-view');
      expect(roundTrip?.pathParameters['folder'], '2026/Q4');
      expect(roundTrip?.queryList('tag'), ['erp', 'sync']);
      expect(roundTrip?.queryBool('draft'), isFalse);

      // Wildcard generation preserves multi-segment slashes
      final assetUri = matcher.buildPath(
        'assets',
        pathParameters: {'rest': 'images/logo.png'},
      );
      expect(assetUri, '/assets/images/logo.png');

      // Missing required param or constraint failure rejects
      expect(() => matcher.buildPath('file-view'), throwsArgumentError);
      expect(
        () => matcher.buildPath(
          'file-view',
          pathParameters: {'folder': r'bad$char!'},
        ),
        throwsArgumentError,
      );
    });
  });
}
