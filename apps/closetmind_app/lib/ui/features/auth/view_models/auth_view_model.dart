import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/auth_repository.dart';

class AuthViewModel extends ChangeNotifier {
  AuthViewModel({
    required this._authRepository,
    this.onBeforeSignOut,
    this.onSignOutFailed,
  }) {
    _user = _authRepository.currentUser;
    _subscription = _authRepository.authStateChanges().listen(
      (nextUser) {
        _user = nextUser;
        _isInitializing = false;
        notifyListeners();
      },
      onError: (_) {
        _isInitializing = false;
        notifyListeners();
      },
    );
  }

  final AuthRepository _authRepository;
  final Future<void> Function()? onBeforeSignOut;
  final VoidCallback? onSignOutFailed;
  StreamSubscription<AppUser?>? _subscription;

  AppUser? _user;
  AppUser? get user => _user;

  bool get isAuthenticated => _user != null;

  bool _isInitializing = true;
  bool get isInitializing => _isInitializing;

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  Future<bool> signInWithGoogle() => _runAuth(_authRepository.signInWithGoogle);

  Future<bool> signInWithEmail({
    required String email,
    required String password,
  }) {
    return _runAuth(
      () => _authRepository.signInWithEmail(email: email, password: password),
    );
  }

  Future<bool> registerWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) {
    return _runAuth(
      () => _authRepository.registerWithEmail(
        email: email,
        password: password,
        displayName: displayName,
      ),
    );
  }

  Future<void> signOut() async {
    _errorMessage = null;
    _isBusy = true;
    notifyListeners();
    try {
      await onBeforeSignOut?.call();
      await _authRepository.signOut();
      _user = null;
    } catch (_) {
      _errorMessage = 'Không thể đăng xuất lúc này. Vui lòng thử lại.';
      onSignOutFailed?.call();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  Future<bool> _runAuth(Future<AppUser> Function() action) async {
    _errorMessage = null;
    _isBusy = true;
    notifyListeners();
    try {
      _user = await action();
      _isInitializing = false;
      return true;
    } on AuthFailure catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Đã có lỗi xảy ra khi xác thực. Vui lòng thử lại.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
