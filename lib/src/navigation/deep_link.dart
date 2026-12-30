import 'package:logixa_router/src/model/route_location.dart';
import 'package:logixa_router/src/navigation/navigation_observer.dart';
import 'package:logixa_router/src/navigation/router.dart';

/// Result of validating and normalizing an incoming platform deep link.
class LxDeepLinkResolution {
  /// Creates a deep link resolution descriptor.
  const LxDeepLinkResolution({
    required this.accepted,
    required this.rawInput,
    this.normalizedLocation,
    this.rejectionReason,
  });

  /// Whether the incoming URI passed scheme/host validation.
  final bool accepted;

  /// Original URI string received from the platform or browser.
  final String rawInput;

  /// Normalized app-internal location (canonical path + query + fragment).
  final String? normalizedLocation;

  /// Explanation when [accepted] is `false`.
  final String? rejectionReason;
}

/// Validates and maps platform deep links (Android App Links, iOS Universal
/// Links, custom URI schemes, and web URLs) into canonical app locations.
class LxDeepLinkHandler {
  /// Creates a deep link validator/mapper.
  ///
  /// Relative paths (without a scheme) are accepted when [allowRelativePaths]
  /// is `true`. Absolute URIs must satisfy [allowedSchemes] (defaults to
  /// `{'https', 'http'}`) and, when [allowedHosts] is non-empty, [allowedHosts].
  LxDeepLinkHandler({
    Set<String> allowedSchemes = const <String>{'https', 'http'},
    Set<String> allowedHosts = const <String>{},
    this.allowRelativePaths = true,
    this.stripPrefix,
  }) : allowedSchemes = Set<String>.unmodifiable(
         allowedSchemes.map((s) => s.toLowerCase()),
       ),
       allowedHosts = Set<String>.unmodifiable(
         allowedHosts.map((h) => h.toLowerCase()),
       );

  /// Permitted lower-case URI schemes for external deep links.
  final Set<String> allowedSchemes;

  /// Permitted lower-case hosts. When empty, any host on an allowed scheme is
  /// accepted.
  final Set<String> allowedHosts;

  /// Whether scheme-less relative locations (`/orders/42`) are accepted.
  final bool allowRelativePaths;

  /// Optional leading path prefix (e.g. `/app`) stripped from incoming links.
  final String? stripPrefix;

  /// Validates and converts [rawUri] into an app-relative canonical URI string.
  LxDeepLinkResolution resolve(String rawUri) {
    final LxRouteLocation parsed;
    try {
      parsed = LxRouteLocation.parse(rawUri);
    } on FormatException catch (error) {
      return LxDeepLinkResolution(
        accepted: false,
        rawInput: rawUri,
        rejectionReason: error.message,
      );
    }

    if (parsed.scheme != null) {
      final scheme = parsed.scheme!.toLowerCase();
      if (!allowedSchemes.contains(scheme)) {
        return LxDeepLinkResolution(
          accepted: false,
          rawInput: rawUri,
          rejectionReason: 'Disallowed URI scheme "$scheme".',
        );
      }
      if (allowedHosts.isNotEmpty) {
        final host = parsed.host?.toLowerCase() ?? '';
        if (!allowedHosts.contains(host)) {
          return LxDeepLinkResolution(
            accepted: false,
            rawInput: rawUri,
            rejectionReason: 'Disallowed URI host "$host".',
          );
        }
      }
    } else if (!allowRelativePaths) {
      return LxDeepLinkResolution(
        accepted: false,
        rawInput: rawUri,
        rejectionReason: 'Relative paths are disabled for deep links.',
      );
    }

    var canonical = parsed.toUriString();
    final prefix = stripPrefix;
    if (prefix != null && prefix.isNotEmpty) {
      final normalizedPrefix = prefix.startsWith('/') ? prefix : '/$prefix';
      if (parsed.path == normalizedPrefix) {
        canonical = canonical.replaceFirst(normalizedPrefix, '/');
      } else if (parsed.path.startsWith('$normalizedPrefix/')) {
        canonical = canonical.replaceFirst(normalizedPrefix, '');
      }
    }

    return LxDeepLinkResolution(
      accepted: true,
      rawInput: rawUri,
      normalizedLocation: canonical,
    );
  }

  /// Resolves [rawUri] and navigates [router] using `go` (or `push` when
  /// [pushOnStack] is `true`).
  Future<LxNavigationResult> dispatch(
    LxRouter router,
    String rawUri, {
    bool pushOnStack = false,
    Object? extra,
  }) async {
    final resolution = resolve(rawUri);
    if (!resolution.accepted || resolution.normalizedLocation == null) {
      return LxNavigationResult(
        status: LxNavigationStatus.rejected,
        requestedLocation: rawUri,
        reason: resolution.rejectionReason ?? 'Rejected deep link.',
      );
    }
    final target = resolution.normalizedLocation!;
    if (pushOnStack) {
      final committed = await router.pushAndAwaitCommit(target, extra: extra);
      return committed;
    }
    return router.go(target, extra: extra);
  }
}
