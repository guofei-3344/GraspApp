import 'dart:io';

import 'package:flutter/material.dart';

import '../models/product.dart';
import '../services/product_image_service.dart';
import '../services/product_service.dart';
import '../services/shop_service.dart';
import '../services/archive_service.dart';
import 'scan_page.dart';
import '../widgets/no_share_menu.dart';

class ProductEditPage extends StatefulWidget {
  final Product? product;
  const ProductEditPage({super.key, this.product});

  @override
  State<ProductEditPage> createState() => _ProductEditPageState();
}

class _ProductEditPageState extends State<ProductEditPage> {
  late final TextEditingController _name;
  late final TextEditingController _code;
  late final TextEditingController _barcode;
  late final TextEditingController _spec;
  late final TextEditingController _unit;
  late final TextEditingController _category;
  late final TextEditingController _brand;
  late final TextEditingController _model;
  late final TextEditingController _buy;
  late final TextEditingController _sale;
  late final TextEditingController _whole;
  late final TextEditingController _warn;
  late final TextEditingController _colors;
  late final TextEditingController _buyQty;
  late final TextEditingController _giftQty;
  late final TextEditingController _coreInfo;

  String _productType = '普通商品';
  String? _nature;
  String _auditStatus = '已通过';
  bool _multiSpec = false;

  bool _busy = false;
  bool _picking = false;

  /// 商品图片文件名列表（最多 8 张，第一张为主图）
  List<String> _images = <String>[];

  bool get isEdit => widget.product != null;

  static const _audits = ['已通过', '待审核', '未通过'];

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _images = List<String>.from(p?.images ?? const <String>[]);
    if (_images.isEmpty && (p?.image?.isNotEmpty ?? false)) {
      _images = <String>[p!.image!];
    }
    _name = TextEditingController(text: p?.name ?? '');
    _code = TextEditingController(text: p?.code ?? '');
    _barcode = TextEditingController(text: p?.barcode ?? '');
    _spec = TextEditingController(text: p?.spec ?? '');
    _unit = TextEditingController(text: p?.unit ?? '个');
    _category = TextEditingController(text: p?.category ?? '');
    _brand = TextEditingController(text: p?.brand ?? '');
    _model = TextEditingController(text: p?.model ?? '');
    _buy = TextEditingController(text: p == null ? '' : p.purchasePrice.toString());
    _sale = TextEditingController(text: p == null ? '' : p.salePrice.toString());
    _whole = TextEditingController(text: p == null ? '' : p.wholesalePrice.toString());
    _warn = TextEditingController(text: p == null ? '' : p.stockWarn.toString());
    _colors = TextEditingController(text: p == null ? '' : p.colors.join(','));
    _buyQty = TextEditingController(text: (p == null || p.buyQty == 0) ? '' : p.buyQty.toString());
    _giftQty = TextEditingController(text: (p == null || p.giftQty == 0) ? '' : p.giftQty.toString());
    _coreInfo = TextEditingController(text: p?.coreInfo ?? '');
    if (p != null) {
      _productType = p.productType;
      _nature = p.nature;
      _auditStatus = p.auditStatus;
      _multiSpec = p.multiSpec;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _name, _code, _barcode, _spec, _unit, _category,
      _brand, _model, _buy, _sale, _whole, _warn, _colors, _buyQty, _giftQty,
      _coreInfo,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double _d(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;
  /// 产品核心信息输入区：无边框、高度随字数自适应、上限 500 字
  Widget _coreInfoField() {
    final len = _coreInfo.text.characters.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('产品核心信息',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const Spacer(),
            Text('$len / 500',
                style: TextStyle(
                    fontSize: 11,
                    color: len >= 500
                        ? const Color(0xFFE11D2E)
                        : const Color(0xFF9CA3AF))),
          ],
        ),
        TextField(
          contextMenuBuilder: noShareEditableMenu,
          controller: _coreInfo,
          keyboardType: TextInputType.multiline,
          maxLines: null,
          minLines: 1,
          maxLength: 500,
          style: const TextStyle(fontSize: 14, height: 1.5),
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.zero,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            hintText: '填写产品功效、卖点、适用人群等（最多 500 字）',
            hintStyle: TextStyle(fontSize: 13, color: Color(0xFFB0B5BD)),
            counterText: '',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const Divider(height: 20, thickness: 0.5, color: Color(0xFFE5E7EB)),
      ],
    );
  }


  Future<void> _pickImage() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final choice = await showModalBottomSheet<String>(
        context: context,
        builder: (c) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('从相册选择（可多选）'),
                onTap: () => Navigator.pop(c, 'gallery'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('拍照'),
                onTap: () => Navigator.pop(c, 'camera'),
              ),
            ],
          ),
        ),
      );
      if (choice == null) return;
      if (choice == 'gallery') {
        final names = await ProductImageService.I.pickMultiFromGallery();
        if (names.isEmpty) return;
        if (!mounted) return;
        setState(() {
          for (final n in names) {
            if (!_images.contains(n)) _images.add(n);
          }
        });
        if (names.length > 1) _toast('已添加 ${names.length} 张图片');
      } else if (choice == 'camera') {
        final name = await ProductImageService.I.pickFromCamera();
        if (name == null) return;
        if (!mounted) return;
        setState(() {
          if (!_images.contains(name)) _images.add(name);
        });
      }
    } catch (e) {
      _toast('选择图片失败：$e');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }
  Future<bool?> _confirmDeleteImage() => showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('删除图片'),
          content: const Text('确定要删除这张图片吗？'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('删除')),
          ],
        ),
      );

  Future<void> _scanBarcode() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const ScanPage(title: '扫商品条形码')),
    );
    if (code == null || code.trim().isEmpty) return;
    setState(() => _barcode.text = code.trim());
    _toast('已填入条码：${code.trim()}');
  }

  List<String> _parseColors() {
    return _colors.text
        .split(RegExp(r'[,，/|]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      _toast('请填商品名称');
      return;
    }
    // 编码查重：编码为空不算重复；编辑时排除自己
    final codeTxt = _code.text.trim();
    if (codeTxt.isNotEmpty) {
      setState(() => _busy = true);
      try {
        final shopId0 = await ShopService.requireShopId();
        final dup = await ProductService.findByCode(
          shopId0,
          codeTxt,
          excludeId: isEdit ? widget.product!.id : null,
        );
        if (dup != null) {
          if (mounted) setState(() => _busy = false);
          _toast('编码 ' + codeTxt + ' 已存在（' + dup.name + '），不能保存');
          return;
        }
      } catch (_) {}
      if (mounted) setState(() => _busy = false);
    }
    setState(() => _busy = true);
    try {
      final data = <String, dynamic>{
        'name': _name.text.trim(),
        'code': _code.text.trim().isEmpty ? null : _code.text.trim(),
        'barcode': _barcode.text.trim().isEmpty ? null : _barcode.text.trim(),
        'spec': _spec.text.trim().isEmpty ? null : _spec.text.trim(),
        'unit': _unit.text.trim().isEmpty ? '个' : _unit.text.trim(),
        'category': _category.text.trim().isEmpty ? null : _category.text.trim(),
        'brand': _brand.text.trim().isEmpty ? null : _brand.text.trim(),
        'model': _model.text.trim().isEmpty ? null : _model.text.trim(),
        'product_type': _productType,
        'nature': _nature,
        'audit_status': _auditStatus,
        'multi_spec': _multiSpec,
        'colors': _parseColors(),
        'purchase_price': _d(_buy),
        'sale_price': _d(_sale),
        'wholesale_price': _d(_whole),
        'stock_warn': _d(_warn),
        'buy_qty': int.tryParse(_buyQty.text.trim()) ?? 0,
        'gift_qty': int.tryParse(_giftQty.text.trim()) ?? 0,
        'core_info': _coreInfo.text.trim().isEmpty ? null : _coreInfo.text.trim(),
        'image': _images.isEmpty ? null : _images.first,
        'images': _images,
      };
      if (isEdit) {
        data['updated_at'] = DateTime.now().toIso8601String();
        await ProductService.update(widget.product!.id, data);
      } else {
        final shopId = await ShopService.requireShopId();
        await ProductService.create(shopId, data);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
      // 保存成功后把本次选的图片推上云，不阻塞页面返回
      ProductImageService.unawaited(
        ProductImageService.I.syncLocalToCloud(names: _images),
      );
    } catch (e) {
      _toast('保存失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除商品'),
        content: const Text('确定删除该商品吗？已产生的单据不会受影响。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await ProductService.remove(widget.product!.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      _toast('删除失败：$e');
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Widget _imageBox() {
    final n = _images.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('商品图片',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(width: 6),
            Text(n == 0 ? '点 + 号添加，可一次选多张' : '已添加 $n 张（第一张为主图）',
                style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (_, box) {
          const cross = 4;
          const gap = 8.0;
          final size = (box.maxWidth - gap * (cross - 1)) / cross;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (int i = 0; i < n; i++)
                SizedBox(
                  width: size,
                  height: size,
                  child: _imgTile(i, size),
                ),
              SizedBox(
                width: size,
                height: size,
                child: _addTile(size),
              ),
            ],
          );
        }),
      ],
    );
  }

  Widget _imgTile(int i, double size) {
    final name = _images[i];
    return GestureDetector(
      onTap: _busy ? null : () => _onImageTap(i),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: i == 0 ? const Color(0xFFE11D2E) : const Color(0xFFCBD5E1),
            width: i == 0 ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FutureBuilder<File?>(
              future: ProductImageService.I.fileOf(name),
              builder: (_, snap) {
                final f = snap.data;
                if (f == null) {
                  return const Icon(Icons.broken_image_outlined,
                      color: Color(0xFF94A3B8));
                }
                return Image.file(f, fit: BoxFit.cover);
              },
            ),
            if (i == 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: const Color(0xCCE11D2E),
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: const Text('主图',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 10, color: Colors.white)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _addTile(double size) {
    return GestureDetector(
      onTap: _busy || _picking ? null : () => _pickImage(),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color: const Color(0xFFE11D2E),
              width: 1.2,
              style: BorderStyle.solid),
        ),
        child: _picking
            ? const Center(
                child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2)))
            : const Center(
                child: Icon(Icons.add, size: 34, color: Color(0xFFE11D2E))),
      ),
    );
  }

  /// 全屏预览大图（双指可放大缩小），底部带“保存到相册”按钮
  void _showBigImage(int i) {
    showDialog(
      context: context,
      builder: (c) => Dialog(
        insetPadding: const EdgeInsets.all(8),
        backgroundColor: Colors.black,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                SizedBox(
                  height: 480,
                  width: double.infinity,
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 5,
                    child: FutureBuilder<File?>(
                      future: ProductImageService.I.fileOf(_images[i]),
                      builder: (_, snap) {
                        final f = snap.data;
                        if (f == null) {
                          return const Center(
                              child: Text('图片已丢失',
                                  style: TextStyle(color: Colors.white70)));
                        }
                        return Center(
                            child: Image.file(f, fit: BoxFit.contain));
                      },
                    ),
                  ),
                ),
                Positioned(
                  right: 4,
                  top: 4,
                  child: IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.pop(c),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFE11D2E)),
                  onPressed: () async {
                    final ok = await _downloadImage(_images[i]);
                    if (!mounted) return;
                    Navigator.pop(c);
                    _toast(ok
                        ? '已保存到相册（Pictures/雅邦芭宝丽）'
                        : '保存失败，请检查存储权限');
                  },
                  icon: const Icon(Icons.download, size: 18),
                  label: const Text('保存到相册'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _downloadImage(String name) async {
    final path = await ProductImageService.I.saveToGallery(name);
    return path != null;
  }

  Future<void> _onImageTap(int i) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: const Text('查看大图'),
              onTap: () => Navigator.pop(c, 'view'),
            ),
            if (i > 0)
              ListTile(
                leading: const Icon(Icons.star_outline),
                title: const Text('设为主图'),
                onTap: () => Navigator.pop(c, 'main'),
              ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('拍照替换'),
              onTap: () => Navigator.pop(c, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('从相册替换'),
              onTap: () => Navigator.pop(c, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('删除这张', style: TextStyle(color: Colors.red)),
              onTap: () => Navigator.pop(c, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;

    if (choice == 'view') {
      _showBigImage(i);
      return;
    }
    if (choice == 'download') {
      final ok = await _downloadImage(_images[i]);
      if (mounted) {
        _toast(ok
            ? '已保存到相册（Pictures/雅邦芭宝丽）'
            : '保存失败，请检查存储权限');
      }
      return;
    }

    if (choice == 'main') {
      setState(() {
        final n = _images.removeAt(i);
        _images.insert(0, n);
      });
      return;
    }

    if (choice == 'delete') {
      final ok = await _confirmDeleteImage();
      if (ok == true) {
        final old = _images[i];
        setState(() => _images.removeAt(i));
        await ProductImageService.I.deleteFile(old);
      }
      return;
    }

    if (_picking) return;
    setState(() => _picking = true);
    try {
      final name = choice == 'camera'
          ? await ProductImageService.I.pickFromCamera()
          : await ProductImageService.I.pickFromGallery();
      if (name == null) return;
      if (name == _images[i]) return;
      final old = _images[i];
      if (mounted) setState(() => _images[i] = name);
      await ProductImageService.I.deleteFile(old);
    } catch (e) {
      _toast('选择图片失败：$e');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }


  /// 档案型字段：有档案值就显示下拉，同时允许手输
  Widget _archivePicker(TextEditingController c, String label, String kind) {
    final names = ArchiveService.names(kind);
    return TextField(
          contextMenuBuilder: noShareEditableMenu,
      controller: c,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: names.isEmpty
            ? null
            : PopupMenuButton<String>(
                icon: const Icon(Icons.arrow_drop_down),
                tooltip: '选择$label',
                onSelected: (v) => setState(() => c.text = v),
                itemBuilder: (ctx) => names
                    .map((n) => PopupMenuItem<String>(value: n, child: Text(n)))
                    .toList(),
              ),
      ),
    );
  }

  /// 固定选项下拉
  Widget _selectField({
    required String label,
    required String value,
    required List<String> options,
    required ValueChanged<String> onChanged,
  }) {
    return InputDecorator(
      decoration: InputDecoration(labelText: label, isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: options.contains(value) ? value : options.first,
          isDense: true,
          isExpanded: true,
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
          items: options
              .map((o) => DropdownMenuItem<String>(value: o, child: Text(o, style: const TextStyle(fontSize: 14))))
              .toList(),
        ),
      ),
    );
  }

  Widget _sectionTitle(String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(t,
            style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF64748B))),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? '编辑商品' : '新增商品'),
        actions: [
          if (isEdit)
            IconButton(onPressed: _busy ? null : _delete, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _imageBox(),
          TextField(
          contextMenuBuilder: noShareEditableMenu,controller: _name, decoration: const InputDecoration(labelText: '商品名称 *')),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextField(
          contextMenuBuilder: noShareEditableMenu,controller: _code, decoration: const InputDecoration(labelText: '货号/编号'))),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
          contextMenuBuilder: noShareEditableMenu,
                controller: _barcode,
                decoration: InputDecoration(
                  labelText: '条形码',
                  suffixIcon: IconButton(
                    tooltip: '扫条形码',
                    icon: const Icon(Icons.qr_code_scanner, size: 20),
                    onPressed: _scanBarcode,
                  ),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          _archivePicker(_category, '商品分类', ArchiveService.kindCategory),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _archivePicker(_unit, '商品单位', ArchiveService.kindUnit)),
            const SizedBox(width: 12),
            Expanded(
              child: _selectField(
                label: '商品审核',
                value: _auditStatus,
                options: _audits,
                onChanged: (v) => setState(() => _auditStatus = v),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          TextField(
          contextMenuBuilder: noShareEditableMenu,controller: _brand, decoration: const InputDecoration(labelText: '品牌')),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _archivePicker(_spec, '规格', ArchiveService.kindSpec)),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                height: 56,
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(children: [
                  const Expanded(child: Text('多规格管理', style: TextStyle(fontSize: 13))),
                  Switch(
                    value: _multiSpec,
                    onChanged: (v) => setState(() => _multiSpec = v),
                  ),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          _coreInfoField(),
          if (_multiSpec) ...[
            const SizedBox(height: 12),
            TextField(
          contextMenuBuilder: noShareEditableMenu,
              controller: _colors,
              decoration: const InputDecoration(
                labelText: '颜色 / 规格值',
                hintText: '例如：红色,蓝色,黑色',
                helperText: '多个用逗号隔开，开单时可分别选择销售',
              ),
            ),
            if (_parseColors().isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _parseColors()
                    .map(
                      (c) => Chip(
                        label: Text(c, style: const TextStyle(fontSize: 12)),
                        visualDensity: VisualDensity.compact,
                      ),
                    )
                    .toList(),
              ),
            ],
          ],
          _sectionTitle('价格'),
          Row(children: [
            Expanded(
              child: TextField(
          contextMenuBuilder: noShareEditableMenu,
                controller: _buy,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '进价'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
          contextMenuBuilder: noShareEditableMenu,
                controller: _whole,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '批发价'),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          TextField(
          contextMenuBuilder: noShareEditableMenu,
            controller: _sale,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '售价（零售价）'),
          ),
          const SizedBox(height: 12),
          TextField(
          contextMenuBuilder: noShareEditableMenu,
            controller: _warn,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '库存预警下限（0 表示不预警）'),
          ),
          const SizedBox(height: 16),
          _sectionTitle('几赠几（买N件送M件，送同款）'),
          Row(children: [
            Expanded(
              child: TextField(
          contextMenuBuilder: noShareEditableMenu,
                controller: _buyQty,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '买满几件',
                  hintText: '如 6，留空则不送',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
          contextMenuBuilder: noShareEditableMenu,
                controller: _giftQty,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '送几件',
                  hintText: '如 1',
                ),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Text(
            '设置后开单时按数量自动算出赠送件数，如「满6送1」买12件送2件。赠品按 0 元计入单据，库存照扣。',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: _busy
                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('保存'),
          ),
          if (isEdit) ...[
            const SizedBox(height: 8),
            Text(
              '当前库存：${widget.product!.stock}  ${widget.product!.unit}（由单据自动变动）',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ],
      ),
    );
  }
}
