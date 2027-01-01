# Changelog

## 0.3.1

- **Pub.dev pubspec points restored (150 -> 160).** The 0.3.0 archive was cut
  from the pre-shorten `pubspec.yaml`, so its 212-character description lost the
  `pubspec.yaml` section (10 points). The description is now 164 characters
  (within pub.dev's 60-180 range) and the release is re-cut as 0.3.1. No code
  changes.

## 0.3.0

- **Stateful Shell & Nested Branch Stacks:** Added `LxShellRouter` and
  `LxNavigationBranch` for multi-branch/tab navigation with independent history
  stacks, root-level overlay routing (`useRootNavigator`), and branch reset.
- **Deep Link Handler:** Added `LxDeepLinkHandler` with configurable
  `allowedSchemes`, `allowedHosts`, `stripPrefix`, and safe dispatch onto
  `LxRouter`.
- **Typed Parameter Codecs (No Codegen):** Added `LxRouteParam<T>`
  (`LxStringParam`, `LxIntParam`, `LxDoubleParam`, `LxBoolParam`, `LxEnumParam`)
  with automatic constraint suggestions and round-trip encode/decode.
- **State Restoration & 404 Fallback:** Added `saveState()` / `restoreState()`
  to `LxRouter` and `LxShellRouter`, optional `notFoundLocation` fallback
  routing, and cancellation of in-flight async guards when `pop()`/`popUntil()`
  fires mid-transition.
- **Performance Optimization:** Added fast plain-path parsing in
  `LxRouteLocation.parse`, two-literal bucket indexing in `LxRouteMatcher`,
  and zero-closure fast-path matching.

## 0.2.2

- **First published release of the routing package.** `0.2.0` and `0.2.1`
  were source-only releases that were never tagged or uploaded, so this is
  the first version on pub.dev. It packages everything from both:

  - **Core hardening:** backtracking optional parameters (`:id?`), regex
    constraints (`LxRoute.constraints`), catch-all wildcards (`*path`,
    `*path?`), lexicographical specificity ranking, defensive immutability of
    `LxRouteLocation`/`LxRouteMatch`, multi-value query parameters
    (`queryParametersAll`, `queryList`) and typed query accessors
    (`queryInt`, `queryDouble`, `queryBool`).
  - **Navigation engine:** `LxRouter` with `go`/`push`/`pop`/`maybePop`/
    `replace`/`pushReplacement`/`popUntil`, typed `Future<T?>` results,
    global and per-route `LxRouteGuard`s, redirect loop detection, and
    cancellation of superseded async navigations.
  - **Performance:** the slow-path regexes in `LxRouteLocation.parse` are
    hoisted to static fields, and the matcher is closure-free and iterative
    (≈22–27 µs per lookup on the reference machine).
  - **Tooling:** `scripts/check_api_snapshot.py` and a committed
    `public_api.snapshot`, `tool/benchmark.dart`, and CI/publish workflows
    using pub.dev OIDC trusted publishing.
- **Strict analysis parity.** `very_good_analysis` with strict casts,
  raw-types and inference, matching every other Logixa package.

## 0.2.1

- **Slow-path regexes hoisted.** `LxRouteLocation.parse` now reuses two
  `static final` patterns (`_leadingSlashes`, `_invalidPercent`) instead of
  constructing them per call; the fast plain-path shortcut is untouched.
- **Strict analysis parity.** Adopted `very_good_analysis` and the shared
  `always_use_package_imports` / immutability rules used by every other Logixa
  package, converted relative intra-package imports to `package:` URIs,
  annotated `LxRouteMatch`/`LxRouteLocation` as `@immutable`, and added the
  missing `assert` messages in `LxRoute`. No public API change.
- Added `meta` as a direct dependency (previously transitive) so the
  `@immutable` annotations are owned by the package.

All notable changes to `logixa_router` are documented here.

## 0.2.0

- **Phase 1 — Core Hardening:**
  - Added backtracking in `LxRouteMatcher` so middle optional parameters (e.g. `/users/:id?/:tab` matching `/users/activity`) skip cleanly when required downstream segments need the input.
  - Replaced additive integer specificity scoring with lexicographical segment-by-segment ranking (`literal > constrained param > param > constrained optional > optional > wildcard`), prioritizing earlier static segments and exact matches over skipped optional placeholders.
  - Enforced immutability inside `LxRouteLocation`'s public constructor via defensive `List.unmodifiable` and `Map.unmodifiable` copies.
  - Added multi-value query support (`queryParametersAll`, `queryList`) alongside typed query helpers (`queryInt`, `queryDouble`, `queryBool`).
  - Hardened URI parsing using percent-decoding-safe segment handling (`%2F` preserved within segments, normalized repeated/trailing slashes, absolute URL scheme/host/port capture).
  - Added parameter regex constraints (`LxRoute.constraints`), catch-all wildcards (`*rest`, `*rest?`), and validated URI generation (`buildPath`, `locationOf`).
- **Phase 2 & 4 (Pure-Dart Core) — Navigation Engine & Guards:**
  - Added `LxRouter` managing an immutable `stack` (`go`, `push`, `pop`, `maybePop`, `replace`, `pushReplacement`, `popUntil`, plus named variants) with typed `Future<T?> push<T>(...)` results.
  - Added global and route-level `LxRouteGuard`s (`LxGuardAllow`, `LxGuardReject`, `LxGuardRedirect`) with redirect loop detection and automatic cancellation of superseded concurrent async navigations.
  - A guard that throws is converted into a structured `rejected` outcome (with the error in `reason` and an `onRejected` observer callback) instead of escaping `go()`/`push()` as an unhandled exception; the navigation stack is left untouched and the router stays usable.
  - Added `LxNavigationObserver` lifecycle hooks and `tool/benchmark.dart`.
- **Parsing performance:**
  - Added a fast plain-path shortcut in `LxRouteLocation.parse` (no `Regexp`/`Uri.parse` allocation for regular paths) and indexed lookups by first literal (and first two literals) in `LxRouteMatcher`, an O(1) `minSegments` bounds prune, a closure-free iterative matcher, precomputed `_RouteSpecificity` and a `_byName` map for `buildPath`/route lookup. Lookup throughput improved roughly 4x (benchmark: ~50 us -> ~12 us per lookup).
  - Dot-segments (`/a/../b`, `/a/./b`) are detected and routed through the RFC 3986 resolver so the fast path returns the same canonical path and segments as the slow path; segments that merely contain a dot (e.g. `/a.b/c`) still take the fast path as literal segments. Covered by a dedicated regression test.
- Maintained full API compatibility with `0.1.0`/`0.1.1` `LxRoute`, `LxRouteMatcher`, `LxRouteMatch`, and `LxRouteLocation.parse`.

## 0.1.1

- Completed dartdoc coverage for the entire public API (100%).
- Added a runnable example in `example/main.dart`.
- Enabled `public_member_api_docs` in static analysis to prevent regressions.
- No breaking API changes from 0.1.0.

## 0.1.0

- Initial pure-Dart route declaration and matching foundation.
- Added path and query parameter extraction.
- Added deterministic route precedence and ambiguity detection.
- Added initial unit tests.
