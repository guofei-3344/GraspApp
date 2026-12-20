import 'package:supabase_flutter/supabase_flutter.dart';

class AuthService {
  static SupabaseClient get db => Supabase.instance.client;

  static User? get currentUser => db.auth.currentUser;
  static bool get isLoggedIn => currentUser != null;

  static Future<AuthResponse> signIn(String email, String password) =>
      db.auth.signInWithPassword(email: email, password: password);

  static Future<AuthResponse> signUp(String email, String password) =>
      db.auth.signUp(email: email, password: password);

  static Future<void> signOut() => db.auth.signOut();

  static Stream<AuthState> get onAuthChange => db.auth.onAuthStateChange;
}
