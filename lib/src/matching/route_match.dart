import '../model/route.dart';
import '../model/route_location.dart';

/// Successful match between a location and a route declaration.
class LxRouteMatch {
  LxRouteMatch({
    required this.route,
    required this.location,
    required Map<String, String> pathParameters,
  }) : pathParameters = Map.unmodifiable(pathParameters);

  final LxRoute route;
  final LxRouteLocation location;
  final Map<String, String> pathParameters;

  Map<String, String> get queryParameters => location.queryParameters;
  String? get fragment => location.fragment;
}
