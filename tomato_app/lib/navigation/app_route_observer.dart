import 'package:flutter/widgets.dart';

class AppRouteObserver extends NavigatorObserver {
  Route<dynamic>? _topRoute;

  bool get isCameraRouteOnTop => _topRoute?.settings.name == '/camera';

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _topRoute = route;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (identical(_topRoute, route)) _topRoute = previousRoute;
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    if (identical(_topRoute, route)) _topRoute = previousRoute;
  }

  @override
  void didReplace({
    Route<dynamic>? newRoute,
    Route<dynamic>? oldRoute,
  }) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (identical(_topRoute, oldRoute)) _topRoute = newRoute;
  }
}

final appRouteObserver = AppRouteObserver();
