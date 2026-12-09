import 'package:flutter/foundation.dart';
import 'package:nocapsender/domain/models/app_route.dart';

/// Manages browser-style back/forward navigation stacks and platform routing.
class NavigationController extends ChangeNotifier {
  NavigationController({this._testPlatform});

  final TargetPlatform? _testPlatform;
  final List<AppPage> _backStack = <AppPage>[];
  final List<AppPage> _forwardStack = <AppPage>[];
  AppPage _currentPage = AppPage.home;

  AppPage get currentPage => _currentPage;
  List<AppPage> get backStack => List<AppPage>.unmodifiable(_backStack);
  List<AppPage> get forwardStack => List<AppPage>.unmodifiable(_forwardStack);

  bool get canGoBack => _backStack.isNotEmpty;
  bool get canGoForward => _forwardStack.isNotEmpty;

  TargetPlatform get effectivePlatform =>
      _testPlatform ?? defaultTargetPlatform;
  bool get isAndroid => effectivePlatform == TargetPlatform.android;
  bool get isWindows => !isAndroid;

  /// Pushes current page to [backStack], clears [forwardStack], and opens [page].
  void navigateTo(AppPage page) {
    if (page == _currentPage) return;
    _backStack.add(_currentPage);
    _forwardStack.clear();
    _currentPage = page;
    notifyListeners();
  }

  /// Pops one step from [backStack] into [forwardStack]. Returns true if moved.
  bool goBack() {
    if (_backStack.isEmpty) return false;
    _forwardStack.add(_currentPage);
    _currentPage = _backStack.removeLast();
    notifyListeners();
    return true;
  }

  /// Pops one step from [forwardStack] into [backStack]. Returns true if moved.
  bool goForward() {
    if (_forwardStack.isEmpty) return false;
    _backStack.add(_currentPage);
    _currentPage = _forwardStack.removeLast();
    notifyListeners();
    return true;
  }

  void goHome() => navigateTo(AppPage.home);
}
