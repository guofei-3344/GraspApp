import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// 商品图片：拍照/相册选图 -> 压缩 -> 复制到 App 私有目录 -> 记住文件名
/// 数据库里只存文件名（如 p18f3a2b.jpg），不存绝对路径。
///
/// 云端同步（Supabase Storage，桶名 images，Public）：
///  - 选好图后自动后台上传到云端，文件名即对象名；
///  - 另一台手机本地找不到该文件时，fileOf() 自动去云端下载并缓存。
class ProductImageService {
  ProductImageService._();

  static final ProductImageService I = ProductImageService._();

  static const String _subDir = 'product_images';

  // ===== Supabase Storage 配置 =====
  static const String _projectUrl = 'https://pbcmvrziaiiqezxgcttm.supabase.co';
  static const String _storageKey =
      'sb_publishable_uOfqU3upYAAvy_HTu4Q1fw_VfyX4acS';
  static const String _bucket = 'images';

  final ImagePicker _picker = ImagePicker();

  /// 正在下载中的文件名 -> Future，避免同一张图并发重复下载
  final Map<String, Future<File?>> _downloading = <String, Future<File?>>{};

  /// 从相册选择，返回文件名（失败返回 null）
  Future<String?> pickFromGallery() => _pick(ImageSource.gallery);

  /// 拍照，返回文件名（失败返回 null）
  Future<String?> pickFromCamera() => _pick(ImageSource.camera);

  /// 从相册一次选择多张，返回文件名列表（取消返回空列表）
  Future<List<String>> pickMultiFromGallery() async {
    final List<String> out = <String>[];
    try {
      final List<XFile> xs = await _picker.pickMultiImage(
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 80,
      );
      for (final x in xs) {
        final n = await saveFromPath(x.path);
        if (n != null && !out.contains(n)) out.add(n);
      }
    } catch (_) {}
    return out;
  }

  /// 从相册一次选择多张，返回文件名列表（取消返回空列表）

  Future<String?> _pick(ImageSource src) async {
    final XFile? x = await _picker.pickImage(
      source: src,
      maxWidth: 1200,
      maxHeight: 1200,
      imageQuality: 80,
    );
    if (x == null) return null;
    return saveFromPath(x.path);
  }

  /// 把任意路径的图片复制进私有目录，返回新文件名，并在后台上传云端
  Future<String?> saveFromPath(String srcPath) async {
    try {
      final dir = await _dir();
      final ext = _extOf(srcPath);
      final name =
          'p${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}$ext';
      final dest = File('${dir.path}/$name');
      await File(srcPath).copy(dest.path);
      // 后台上传，不阻塞界面；失败也不影响本地使用
      unawaited(_upload(dest, name));
      return name;
    } catch (_) {
      return null;
    }
  }

  /// 根据文件名拿到可显示的 File：本地没有就尝试从云端下载
  Future<File?> fileOf(String? name) async {
    if (name == null || name.trim().isEmpty) return null;
    final clean = name.trim();
    try {
      final dir = await _dir();
      final f = File('${dir.path}/$clean');
      if (await f.exists()) return f;
      // 本地没有：走云端下载（同一张图并发时复用同一个 Future）
      final exist = _downloading[clean];
      if (exist != null) return exist;
      final fut = _download(clean, f);
      _downloading[clean] = fut;
      try {
        return await fut;
      } finally {
        _downloading.remove(clean);
      }
    } catch (_) {}
    return null;
  }

  /// 删除图片文件（同时尽力删除云端对象）
  Future<void> deleteFile(String? name) async {
    if (name == null || name.trim().isEmpty) return;
    final clean = name.trim();
    try {
      final dir = await _dir();
      final f = File('${dir.path}/$clean');
      if (await f.exists()) await f.delete();
    } catch (_) {}
    unawaited(_deleteRemote(clean));
  }

  static const MethodChannel _mch = MethodChannel('com.grasp.lite/share');

  /// 把某张图片另存到手机相册（相册可见：Pictures/雅邦芭宝丽）
  /// 走系统 MediaStore（Android 10+ 免存储权限），返回 uri；失败返回 null
  Future<String?> saveToGallery(String? name) async {
    if (name == null || name.trim().isEmpty) return null;
    final clean = name.trim();
    try {
      final f = await fileOf(clean);
      if (f == null || !await f.exists()) return null;
      final saved = await _mch.invokeMethod<String>(
        'saveImageToGallery',
        <String, dynamic>{'path': f.path, 'name': clean},
      );
      if (saved != null && saved.isNotEmpty) return saved;
      // 兜底：老系统或通道失败，退回直接写公共 Pictures（可见）
      final dir = await _publicPicturesDir();
      final dest = File(dir.path + '/' + clean);
      await f.copy(dest.path);
      return dest.path;
    } catch (_) {
      return null;
    }
  }

  /// 公共相册目录：优先 /storage/emulated/0/Pictures/雅邦芭宝丽
  Future<Directory> _publicPicturesDir() async {
    const candidates = <String>[
      '/storage/emulated/0/Pictures/雅邦芭宝丽',
      '/sdcard/Pictures/雅邦芭宝丽',
    ];
    for (final c in candidates) {
      try {
        final d = Directory(c);
        if (!await d.exists()) await d.create(recursive: true);
        final probe = File(d.path + '/.w');
        await probe.writeAsString('1');
        await probe.delete();
        return d;
      } catch (_) {}
    }
    final base = await getExternalStorageDirectory();
    final d = Directory((base?.path ?? '/data/local/tmp') + '/Pictures');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/$_subDir');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  // ================= 云端读写 =================

  Uri get _objectUri => Uri.parse('$_projectUrl/storage/v1/object/$_bucket');

  Map<String, String> get _headers => <String, String>{
        'apikey': _storageKey,
        'Authorization': 'Bearer $_storageKey',
      };

  /// 上传单张图片到云端。同名覆盖。
  Future<void> _upload(File file, String name) async {
    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        final bytes = await file.readAsBytes();
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 15);
        final req = await client.postUrl(Uri.parse('$_objectUri/$name'));
        _headers.forEach(req.headers.set);
        req.headers.set('Content-Type', _mimeOf(name));
        req.headers.set('x-upsert', 'true');
        req.contentLength = bytes.length;
        req.add(bytes);
        final resp = await req.close().timeout(const Duration(seconds: 40));
        final code = resp.statusCode;
        final text = await resp.transform(utf8.decoder).join();
        client.close();
        if (code >= 200 && code < 300) {
          debugPrint('[ImgCloud] upload OK $name');
          return;
        }
        debugPrint('[ImgCloud] upload fail code=$code body=$text');
        if (code == 401 || code == 403) return; // 权限问题，重试无意义
      } catch (e) {
        debugPrint('[ImgCloud] upload attempt $attempt error: $e');
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    debugPrint('[ImgCloud] upload gave up $name');
  }

  /// 从云端下载单张图片到本地缓存，返回本地文件；失败返回 null
  Future<File?> _download(String name, File dest) async {
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15);
      final req = await client.getUrl(Uri.parse('$_objectUri/$name'));
      _headers.forEach(req.headers.set);
      final resp = await req.close().timeout(const Duration(seconds: 40));
      final code = resp.statusCode;
      if (code < 200 || code >= 300) {
        await resp.drain<void>();
        client.close();
        debugPrint('[ImgCloud] download fail code=$code name=$name');
        return null;
      }
      final bytes = await resp.fold<List<int>>(
        <int>[],
        (prev, chunk) => prev..addAll(chunk),
      );
      client.close();
      if (bytes.isEmpty) return null;
      await dest.writeAsBytes(bytes, flush: true);
      debugPrint('[ImgCloud] download OK $name (${bytes.length} bytes)');
      return dest;
    } catch (e) {
      debugPrint('[ImgCloud] download error: $e');
      return null;
    }
  }

  /// 删除云端对象（失败忽略，仅做清理）
  Future<void> _deleteRemote(String name) async {
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      final req =
          await client.deleteUrl(Uri.parse('$_objectUri/$name'));
      _headers.forEach(req.headers.set);
      final resp = await req.close().timeout(const Duration(seconds: 20));
      await resp.drain<void>();
      client.close();
    } catch (_) {}
  }

  /// 启动时预热：把常用图片在后台拉下来（可选，暂不启用）
  Future<void> syncLocalToCloud({Iterable<String>? names}) async {
    try {
      final dir = await _dir();
      final List<String> targets = <String>[];
      if (names != null) {
        for (final n in names) {
          final c = n.trim();
          if (c.isNotEmpty) targets.add(c);
        }
      } else {
        await for (final e in dir.list()) {
          if (e is File) {
            final n = e.path.split('/').last;
            if (!n.startsWith('.')) targets.add(n);
          }
        }
      }
      for (final n in targets) {
        final f = File(dir.path + '/' + n);
        if (!await f.exists()) continue;
        await _upload(f, n);
      }
      debugPrint('[ImgCloud] syncLocalToCloud done ' + targets.length.toString());
    } catch (e) {
      debugPrint('[ImgCloud] syncLocalToCloud error: ' + e.toString());
    }
  }

  static void unawaited(Future<void> f) {
    f.catchError((Object _) {});
  }

  String _mimeOf(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (n.endsWith('.gif')) return 'image/gif';
    if (n.endsWith('.heic')) return 'image/heic';
    return 'image/jpeg';
  }

  String _extOf(String path) {
    final i = path.lastIndexOf('.');
    if (i < 0 || i == path.length - 1) return '.jpg';
    final e = path.substring(i).toLowerCase();
    if (e.length > 6) return '.jpg';
    return e;
  }
}
