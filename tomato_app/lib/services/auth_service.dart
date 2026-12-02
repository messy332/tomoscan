import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;

  bool _isAdmin = false;

  User? get currentUser => _auth.currentUser;

  bool get hasActiveSession => _auth.currentUser != null;

  String get currentRole => _isAdmin ? 'admin' : 'user';

  String get currentDisplayName => _auth.currentUser?.displayName ?? 'Farmer';

  String get currentEmail => _auth.currentUser?.email ?? 'local-user';

  Future<void> initialize() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove('tomoscan_session');
    await preferences.remove('tomoscan_users');
    final user = _auth.currentUser;
    if (user != null) await _refreshRole(user);
    _auth.idTokenChanges().listen((user) {
      if (user == null) {
        _isAdmin = false;
      } else {
        _refreshRole(user);
      }
    });
  }

  Future<void> _refreshRole(User user) async {
    try {
      final token = await user.getIdTokenResult();
      _isAdmin = token.claims?['admin'] == true;
    } on FirebaseAuthException catch (error) {
      _isAdmin = false;
      debugPrint('Could not read role claims: ${error.code}');
    }
  }

  Future<void> login(String email, String password) async {
    await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = _auth.currentUser;
    if (user != null) await _refreshRole(user);
  }

  Future<bool> register(String fullName, String email, String password) async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = credential.user;
    if (user == null) return false;
    await user.updateDisplayName(fullName.trim());
    await user.reload();
    _isAdmin = false;
    return true;
  }

  Future<void> logout() async {
    await _auth.signOut();
    _isAdmin = false;
  }
}
