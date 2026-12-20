/// 本地单机版登录服务：不需要账号，永远视为已登录。
/// 页面里原本调用 signOut / currentUser.email 的地方仍可正常工作。
class AuthService {
  static const String localEmail = '本地账套';

  static bool get isLoggedIn => true;

  /// 本地版没有真实用户对象，返回 null 由页面兜底显示。
  static dynamic get currentUser => null;

  static Future<void> signOut() async {}

  /// 本地版无需注册/登录，直接成功
  static Future<dynamic> signIn(String email, String password) async => null;

  static Future<dynamic> signUp(String email, String password) async => null;
}