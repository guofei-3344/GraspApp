/// ============================================
/// 把你的 Supabase 项目地址和 anon key 填这里
/// 位置：Supabase Dashboard -> Project Settings -> API
/// ============================================
class AppConfig {
  static const String supabaseUrl = 'https://YOUR-PROJECT.supabase.co';
  static const String supabaseAnonKey = 'YOUR-ANON-KEY';

  /// 分享小票底部可选的二维码内容，比如店铺微信/网页
  static const String defaultQrContent = '';

  /// 配置是否已填写。没填时 App 会显示引导页而不是白屏。
  static bool get isConfigured {
    return supabaseUrl.startsWith('https://') &&
        !supabaseUrl.contains('YOUR-PROJECT') &&
        supabaseAnonKey.isNotEmpty &&
        !supabaseAnonKey.contains('YOUR-ANON-KEY');
  }
}
