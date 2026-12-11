import 'package:flutter/foundation.dart';

import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/reminder_coordinator.dart';

class AuthProvider extends ChangeNotifier {
  final AuthService _service;
  final ReminderCoordinator? _reminderCoordinator;

  AuthProvider({
    AuthService? service,
    ReminderCoordinator? reminderCoordinator,
  })  : _service = service ?? AuthService(),
        // Parameter publik dipetakan ke field privat.
        // ignore: prefer_initializing_formals
        _reminderCoordinator = reminderCoordinator;

  UserModel? _user;
  bool _isLoading = false;
  String? _error;
  bool _initialized = false;

  UserModel? get user => _user;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get isLoggedIn => _user != null;
  bool get isInitialized => _initialized;

  // LOGIN
  Future<bool> login(String username, String password) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      // Jika login dilakukan ketika akun lain masih aktif, batalkan seluruh
      // notifikasi sebelum token akun diganti.
      if (_user != null) {
        await _reminderCoordinator?.cancelAllNotifications();
      }
      _user = await _service.login(username, password);
      return true;
    } on AuthException catch (e) {
      _error = e.message;
      _user = null;
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // REGISTER
  Future<bool> register(String username, String password) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await _service.register(username, password);
      return true;
    } on AuthException catch (e) {
      _error = e.message;
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // MEMULIHKAN SESI LOGIN
  Future<void> checkAuth() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _user = await _service.getCurrentUser();
    } on AuthException catch (error) {
      _user = null;
      if (error.statusCode == 401) {
        // Token baru dihapus setelah notifikasi akun lama dibatalkan.
        await _reminderCoordinator?.cancelAllNotifications();
        await _service.clearLocalToken();
      }
    } finally {
      _initialized = true;
      _isLoading = false;
      notifyListeners();
    }
  }

  // LOGOUT
  Future<void> logout() async {
    _isLoading = true;
    notifyListeners();

    try {
      // Wajib dilakukan sebelum AuthService menghapus token lokal.
      await _reminderCoordinator?.cancelAllNotifications();
      await _service.logout();
    } finally {
      _user = null;
      _isLoading = false;
      notifyListeners();
    }
  }
}