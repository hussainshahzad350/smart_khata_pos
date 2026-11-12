import 'package:flutter/material.dart';

/// Save feedback belongs to the screen on which it was shown.
class FeedbackNavigationObserver extends NavigatorObserver {
  void _dismiss() {
    final current = navigator;
    if (current != null) {
      ScaffoldMessenger.maybeOf(current.context)?.clearSnackBars();
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _dismiss();
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _dismiss();
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _dismiss();
}
