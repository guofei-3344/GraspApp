import 'dart:io';
import 'package:flutter/material.dart';

import '../services/product_image_service.dart';

/// 商品图片浏览器：全屏黑底，左右滑动切换该商品的所有图片，可逐张下载
class ProductGalleryPage extends StatefulWidget {
  final List<String> images;
  final String productName;
  final int initialIndex;
  const ProductGalleryPage({
    super.key,
    required this.images,
    required this.productName,
    this.initialIndex = 0,
  });

  @override
  State<ProductGalleryPage> createState() => _ProductGalleryPageState();
}

class _ProductGalleryPageState extends State<ProductGalleryPage> {
  late PageController _pc;
  late int _idx;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _idx = widget.initialIndex.clamp(0, widget.images.length - 1);
    _pc = PageController(initialPage: _idx);
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final name = widget.images[_idx];
    final path = await ProductImageService.I.saveToGallery(name);
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(path == null ? '保存失败，请重试' : '已保存到相册'),
      duration: const Duration(seconds: 2),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.images.length;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            PageView.builder(
              controller: _pc,
              itemCount: total,
              onPageChanged: (i) => setState(() => _idx = i),
              itemBuilder: (_, i) {
                return FutureBuilder<File?>(
                  future: ProductImageService.I.fileOf(widget.images[i]),
                  builder: (_, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      );
                    }
                    final f = snap.data;
                    if (f == null) {
                      return const Center(
                        child: Text('图片加载失败',
                            style: TextStyle(color: Colors.white70)),
                      );
                    }
                    return InteractiveViewer(
                      minScale: 0.8,
                      maxScale: 5,
                      child: Center(
                        child: Image.file(
                          f,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Center(
                            child: Text('图片已损坏',
                                style: TextStyle(color: Colors.white70)),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
            // 顶部：关闭 + 标题 + 页码
            Positioned(
              left: 8,
              top: 0,
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Text(
                    total > 1 ? '${_idx + 1} / $total' : widget.productName,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            // 底部：下载当前图片
            Positioned(
              left: 24,
              right: 24,
              bottom: 24,
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.download, size: 20),
                      label: Text(_saving ? '保存中…' : '下载这张图片'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFE11D2E),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (total > 1)
              Positioned(
                left: 0,
                right: 0,
                bottom: 86,
                child: Text(
                  '左右滑动查看全部 $total 张',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
