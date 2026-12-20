import 'dart:io';

import 'package:flutter/material.dart';

import '../services/product_image_service.dart';

/// 商品缩略图：有图显示图片，没图显示首字占位
class ProductThumb extends StatelessWidget {
  final String? imageName;
  final String name;
  final double size;
  final double? height;
  final double radius;

  const ProductThumb({
    super.key,
    required this.imageName,
    required this.name,
    this.size = 44,
    this.height,
    this.radius = 8,
  });

  @override
  Widget build(BuildContext context) {
    final placeholder = _placeholder();
    final h = height ?? size;
    if (imageName == null || imageName!.isEmpty) return placeholder;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: h,
        child: FutureBuilder<File?>(
          future: ProductImageService.I.fileOf(imageName),
          builder: (_, snap) {
            if (snap.connectionState != ConnectionState.done) return placeholder;
            final f = snap.data;
            if (f == null) return placeholder;
            return Image.file(
              f,
              width: size,
              height: h,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => placeholder,
            );
          },
        ),
      ),
    );
  }

  Widget _placeholder() {
    final ch = name.trim().isEmpty ? '?' : name.trim().characters.first;
    return Container(
      width: size,
      height: height ?? size,
      decoration: BoxDecoration(
        color: const Color(0xFFE8EEF9),
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: Text(
        ch.toUpperCase(),
        style: TextStyle(
          fontSize: size * 0.42,
          fontWeight: FontWeight.w700,
          color: const Color(0xFFE11D2E),
        ),
      ),
    );
  }
}