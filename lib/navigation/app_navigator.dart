import 'package:flutter/material.dart';

/// Shared navigator used by app-level services to navigate without depending
/// on the lifecycle of an individual screen.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();
