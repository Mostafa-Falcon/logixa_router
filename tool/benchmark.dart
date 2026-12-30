// Benchmark utility outputs timings to stdout.
// ignore_for_file: avoid_print

import 'package:logixa_router/logixa_router.dart';

void main() {
  final routes = <LxRoute>[
    const LxRoute(name: 'root', path: '/'),
    for (var i = 0; i < 200; i++)
      LxRoute(name: 'static_$i', path: '/module$i/dashboard'),
    for (var i = 0; i < 200; i++)
      LxRoute(
        name: 'detail_$i',
        path: '/module$i/items/:id/:tab?',
        constraints: const {'id': r'\d+'},
      ),
  ];

  final matcher = LxRouteMatcher(routes: routes);
  const sampleTargets = <String>[
    '/',
    '/module150/dashboard',
    '/module199/items/42/history?filter=active',
    '/module10/items/88',
  ];

  // Warmup
  for (var i = 0; i < 500; i++) {
    matcher.match(sampleTargets[i % sampleTargets.length]);
  }

  const iterations = 10000;
  final sw = Stopwatch()..start();
  for (var i = 0; i < iterations; i++) {
    matcher.match(sampleTargets[i % sampleTargets.length]);
  }
  sw.stop();

  final perOpMicros = sw.elapsedMicroseconds / iterations;
  print(
    'Matched $iterations lookups across ${routes.length} routes in '
    '${sw.elapsedMilliseconds} ms '
    '(${perOpMicros.toStringAsFixed(2)} us/lookup).',
  );
}
