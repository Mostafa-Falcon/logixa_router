# logixa_router

<!-- LOGIXA:BADGES -->
[![pub.dev](https://img.shields.io/pub/v/logixa_router.svg)](https://pub.dev/packages/logixa_router)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Dart](https://img.shields.io/badge/Dart-%5E3.13.0-0175C2?logo=dart)](https://dart.dev)
[![Logixa Digital Systems](https://img.shields.io/badge/Logixa-Digital%20Systems-111827?logo=github)](https://logixa-ds.vercel.app/)
<!-- /LOGIXA:BADGES -->

<!-- LOGIXA:COMPANY -->
Built and maintained by **Logixa Digital Systems** — Lead Architect: Eng. Mostafa Mousa (أبو رحيم / Abu Raheem).

A typed, predictable routing and pure-Dart navigation engine for Dart and Flutter applications.

> [logixa-ds.vercel.app](https://logixa-ds.vercel.app/)  ·  MIT licensed  ·  Dart ^3.13.0
<!-- /LOGIXA:COMPANY -->

## Installation

```yaml
dependencies:
  logixa_router: ^0.3.1
```

```dart
import 'package:logixa_router/logixa_router.dart';
```

## Design goals

- Pure-Dart route definitions, matching, path generation, stack engine, and async guards.
- Typed path constraints, multi-value query parameters, and percent-encoding safety.
- Predictable stack semantics (`go`, `push`, `pop`, `replace`, `popUntil`) with typed `Future<T?>` results.
- Async guard cancellation and redirect loop detection built into the engine.
- Zero dependency on `logixa_state`, `logixa_design_system`, GetX, or BLoC.

## Current scope (0.3.0)

Implemented and tested:
- Immutable route definitions and defensive immutability across `LxRouteLocation` and `LxRouteMatch`.
- Backtracking optional parameters (`:id?`), regex parameter constraints (`constraints`), and catch-all wildcards (`*path`, `*path?`).
- Lexicographical specificity ranking (static segments before constrained params, required params, optional params, and wildcards).
- Multi-value `queryParametersAll` + typed `LxRouteParam<T>` bidirectional codecs (`LxIntParam`, `LxDoubleParam`, `LxBoolParam`, `LxEnumParam`) without mandatory codegen.
- Named route generation (`buildPath`, `locationOf`) with validation and URI encoding.
- Pure-Dart `LxRouter` navigation engine (`go`, `push`, `pop`, `maybePop`, `replace`, `pushReplacement`, `popUntil`, named helpers) with sync/async `LxRouteGuard`s, redirect loop detection, concurrent & back-press cancellation, `notFoundLocation` fallback, stack `saveState`/`restoreState`, and `LxNavigationObserver`.
- Stateful nested branch stacks (`LxShellRouter`, `LxNavigationBranch`) with root-overlay support and `LxDeepLinkHandler` scheme/host filtering.

Flutter integration:
- Companion Flutter adapter package [`logixa_router_flutter`](https://pub.dev/packages/logixa_router_flutter) (0.1.0): `RouterDelegate`, `RouteInformationParser` and `RouterConfig` bind this engine to Flutter's `Navigator` while `logixa_router` stays 100% pure Dart.

## Quick start

```dart
import 'package:logixa_router/logixa_router.dart';

Future<void> main() async {
  final router = LxRouter(
    initialLocation: '/',
    routes: [
      const LxRoute(name: 'home', path: '/'),
      const LxRoute(
        name: 'user-details',
        path: '/users/:userId',
        constraints: {'userId': r'\d+'},
      ),
    ],
  );

  await router.pushNamed<void>(
    'user-details',
    pathParameters: {'userId': '42'},
    queryParameters: {'tab': 'activity'},
  );

  print(router.current?.match.route.name); // user-details
  print(router.current?.match.pathParameters['userId']); // 42
  print(router.current?.match.queryParameters['tab']); // activity
}
```

## Guards

```dart
final authGuard = LxGuardCallback((context) async {
  if (!session.isAuthenticated && context.routeName != 'login') {
    return LxGuardResult.redirect('/login?next=${Uri.encodeQueryComponent(context.location.toUriString())}');
  }
  return const LxGuardResult.allow();
});

final router = LxRouter(
  initialLocation: '/',
  globalGuards: [authGuard],
  routes: [
    const LxRoute(name: 'login', path: '/login'),
    const LxRoute(name: 'home', path: '/'),
  ],
);
await router.go('/home'); // redirected to /login?next=%2Fhome
```

Semantics:

- Guards run in order (global, then route-level) and may allow, reject, or
  redirect. Each redirect restarts matching/guards for the new target.
- Redirect cycles and chains longer than `maxRedirects` resolve with
  `LxNavigationStatus.redirectLoop`; the stack is left untouched.
- A guard that throws is converted into `LxNavigationStatus.rejected` with the
  error text in `reason` (and `onRejected` fired) — it never escapes `go()` /
  `push()`.
- A newer navigation request supersedes any in-flight async guard resolution;
  the superseded call resolves with `LxNavigationStatus.cancelled`.
- `pop`/`popUntil` complete the future returned by `push<T>()` with the pop
  result; `dispose()` completes any pending `push` result with `null`.

## Example & Benchmark

```bash
dart run example/main.dart
dart run tool/benchmark.dart
```

<!-- LOGIXA:ECOSYSTEM -->
## Part of the Logixa ecosystem

Every Logixa package is **standalone by default** — adopt only what you
need. They are also designed to compose: no package depends on another,
so you can mix and match freely without version lock-in.

| Package | Use it for |
| :--- | :--- |
| [`logixa_design_system`](https://pub.dev/packages/logixa_design_system) | UI kit, theming and ERP widgets |
| [`logixa_state`](https://pub.dev/packages/logixa_state) | Signals, BLoC, commands and Arabic i18n |
| [`logixa_db_sync`](https://pub.dev/packages/logixa_db_sync) | Offline-first SQLite to Supabase sync |
| [`logixa_math`](https://pub.dev/packages/logixa_math) | ERP, payroll, finance and geodesy math |
| [`logixa_logger`](https://pub.dev/packages/logixa_logger) | Structured, privacy-redacting telemetry |
| **`logixa_router`** (this package) | Typed pure-Dart routing and navigation |
| [`logixa_cli`](https://pub.dev/packages/logixa_cli) | Developer CLI: diagnostics, compatibility and codegen |
| [`logixa_ecosystem`](https://pub.dev/packages/logixa_ecosystem) | Integration guide and verification suite |

Integrations are opt-in and live in the host app, not in the libraries:
bridge `logixa_state` to `logixa_logger` through `LxStateEngine.observer`,
and feed `logixa_db_sync` (`SyncTelemetry.onEvent` / `SyncConfig.logger`),
`logixa_math` (`LxMathTelemetry.onEvent`) and `logixa_router`
(route/guard events) into `logixa_logger` with `LxTelemetryBridge`. See the
[ecosystem guide](https://github.com/Mostafa-Falcon/logixa_ecosystem#readme)
for end-to-end wiring, including the `LogPipeline.minLevel` gotcha that
silently drops `debug` records.

<!-- /LOGIXA:ECOSYSTEM -->

<!-- LOGIXA:FOOTER -->
## License & changelog

MIT — see the [LICENSE](LICENSE) file and the [CHANGELOG](CHANGELOG.md) for release history.

## Credits

Developed by **Logixa Digital Systems** — Lead Architect:
Eng. Mostafa Mousa (أبو رحيم / Abu Raheem).

- **Official showcase**: [logixa-ds.vercel.app](https://logixa-ds.vercel.app/)
- **pub.dev**: [pub.dev/packages/logixa_router](https://pub.dev/packages/logixa_router)
- **Source**: [github.com/Mostafa-Falcon/logixa_router](https://github.com/Mostafa-Falcon/logixa_router)

<!-- /LOGIXA:FOOTER -->
