import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

@immutable
class AppUser {
  const AppUser({
    required this.uid,
    required this.email,
    this.displayName,
    this.photoUrl,
  });

  final String uid;
  final String email;
  final String? displayName;
  final String? photoUrl;

  String get greetingName {
    final trimmed = displayName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      final parts = trimmed.split(RegExp(r'\s+'));
      return parts.last;
    }
    final localPart = email.split('@').first.trim();
    return localPart.isNotEmpty ? localPart : 'bạn';
  }
}

class AuthFailure implements Exception {
  const AuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class AuthRepository {
  AppUser? get currentUser;
  Stream<AppUser?> authStateChanges();
  Future<AppUser> signInWithGoogle();
  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  });
  Future<AppUser> registerWithEmail({
    required String email,
    required String password,
    String? displayName,
  });
  Future<String?> getIdToken();
  Future<void> signOut();
}

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({
    FirebaseAuth? firebaseAuth,
    this._googleServerClientId,
  }) : _auth = firebaseAuth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;
  final String? _googleServerClientId;
  bool _googleInitialized = false;

  @override
  AppUser? get currentUser => _mapUser(_auth.currentUser);

  @override
  Stream<AppUser?> authStateChanges() =>
      _auth.authStateChanges().map(_mapUser);

  @override
  Future<String?> getIdToken() async {
    return _auth.currentUser?.getIdToken();
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    try {
      if (!_googleInitialized) {
        final serverId =
            _googleServerClientId ??
            const String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
        await GoogleSignIn.instance.initialize(
          serverClientId: serverId.isEmpty ? null : serverId,
        );
        _googleInitialized = true;
      }

      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthFailure(
          'Không lấy được mã xác thực Google. Hãy kiểm tra lại cấu hình SHA-1 trên Firebase.',
        );
      }

      final credential = GoogleAuthProvider.credential(idToken: idToken);
      final userCred = await _auth.signInWithCredential(credential);
      final mapped = _mapUser(userCred.user);
      if (mapped == null) {
        throw const AuthFailure('Đăng nhập Google không thành công.');
      }
      return mapped;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const AuthFailure('Bạn đã hủy đăng nhập bằng Google.');
      }
      throw const AuthFailure(
        'Không thể đăng nhập bằng Google lúc này. Hãy kiểm tra kết nối và cấu hình Firebase.',
      );
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseError(e.code));
    }
  }

  @override
  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final result = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final mapped = _mapUser(result.user);
      if (mapped == null) {
        throw const AuthFailure('Đăng nhập không thành công.');
      }
      return mapped;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseError(e.code));
    }
  }

  @override
  Future<AppUser> registerWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    try {
      final result = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final name = displayName?.trim();
      if (name != null && name.isNotEmpty) {
        await result.user?.updateDisplayName(name);
        await result.user?.reload();
      }
      final mapped = _mapUser(_auth.currentUser ?? result.user);
      if (mapped == null) {
        throw const AuthFailure('Không thể tạo tài khoản mới.');
      }
      return mapped;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseError(e.code));
    }
  }

  @override
  Future<void> signOut() async {
    if (_googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Continue signing out from Firebase even if Google session is already cleared.
      }
    }
    await _auth.signOut();
  }

  static AppUser? _mapUser(User? user) {
    if (user == null) return null;
    return AppUser(
      uid: user.uid,
      email: user.email ?? '',
      displayName: user.displayName,
      photoUrl: user.photoURL,
    );
  }

  static String _mapFirebaseError(String code) {
    return switch (code) {
      'invalid-email' => 'Địa chỉ email không hợp lệ.',
      'user-not-found' ||
      'wrong-password' ||
      'invalid-credential' => 'Email hoặc mật khẩu chưa chính xác.',
      'email-already-in-use' => 'Email này đã được đăng ký trước đó.',
      'weak-password' => 'Mật khẩu cần tối thiểu 6 ký tự.',
      'network-request-failed' =>
        'Không có kết nối mạng. Vui lòng kiểm tra Wi-Fi/4G và thử lại.',
      'too-many-requests' =>
        'Bạn đã thử đăng nhập quá nhiều lần. Vui lòng đợi ít phút.',
      'user-disabled' => 'Tài khoản này hiện đã bị tạm khóa.',
      _ => 'Không thể xác thực tài khoản lúc này. Vui lòng thử lại.',
    };
  }
}
