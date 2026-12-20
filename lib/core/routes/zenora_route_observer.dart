import 'package:flutter/material.dart';

/// Shared observer used by media surfaces that must react when their source
/// route is covered by another in-app page.
final RouteObserver<ModalRoute<dynamic>> zenoraRouteObserver =
    RouteObserver<ModalRoute<dynamic>>();
