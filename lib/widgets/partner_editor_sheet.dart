// 客户/供应商 编辑弹层（从 partner_list_page.dart 抽出，供多页复用）
import 'package:flutter/material.dart';
import '../models/partner.dart';
import '../services/partner_service.dart';
import '../services/ocr_service.dart';
import '../pages/text_scan_page.dart';
import 'no_share_menu.dart';

// ---------------- 编辑弹层 ----------------

class PartnerEditorSheet extends StatefulWidget {
  const PartnerEditorSheet({
    required this.shopId,
    required this.type,
    this.partner,
  });

  final String shopId;
  final String type;
  final Partner? partner;

  @override
  State<PartnerEditorSheet> createState() => PartnerEditorSheetState();
}

class PartnerEditorSheetState extends State<PartnerEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _contact;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  bool _saving = false;
  bool _scanning = false;

  bool get _isEdit => widget.partner != null;
  bool get _isCust => widget.type == 'customer';

  @override
  void initState() {
    super.initState();
    final p = widget.partner;
    _name = TextEditingController(text: p?.name ?? '');
    _contact = TextEditingController(text: p?.contact ?? '');
    _phone = TextEditingController(text: p?.phone ?? '');
    _address = TextEditingController(text: p?.address ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  String _ocrErrorMsg() {
    final e = OcrService.lastError ?? '';
    if (e == 'CAMERA_UNAVAILABLE') return '相机不可用，请改用「相册识别」';
    if (e.startsWith('GALLERY_FAIL')) return '相册打开失败，请重试';
    if (e == 'NO_TEXT') return '图片里没找到文字，请换一张更清晰的图';
    if (e.startsWith('OCR_FAIL')) return '识别失败，请重试或换图';
    return '未识别到文字，请换一张更清晰的图片';
  }

  /// 小相机：弹出「相册识别 / 扫描识别」两个选项，识别后回填电话、地址
  Future<void> _ocrForPartner() async {
    if (_scanning) return;
    final src = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('相册识别'),
              subtitle: const Text('从相册选一张图，自动识别电话和地址'),
              onTap: () => Navigator.of(sheetCtx).pop('gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.document_scanner_outlined),
              title: const Text('扫描识别'),
              subtitle: const Text('摄像头对准文字，自动识别电话和地址'),
              onTap: () => Navigator.of(sheetCtx).pop('textscan'),
            ),
          ],
        ),
      ),
    );
    if (src == null) return;
    if (src == 'textscan') {
      final text = await Navigator.of(context).push<String>(
        MaterialPageRoute(
            builder: (_) => const TextScanPage(title: '扫描识别客户信息')),
      );
      if (text == null || text.trim().isEmpty) return;
      await _applyPartnerOcr(text);
      return;
    }
    setState(() => _scanning = true);
    _toast('正在识别中…');
    try {
      final text = await OcrService.pickAndRecognize();
      if (text == null || text.trim().isEmpty) {
        _toast(_ocrErrorMsg());
        return;
      }
      await _applyPartnerOcr(text);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  /// 把识别出的文字解析并回填到表单（已有内容不覆盖）
  Future<void> _applyPartnerOcr(String text) async {
    final r = OcrService.parsePartner(text);
    // 小相机只识别「客户名称」和「电话」，地址/联系人不再回填
    final phone = (r['phone'] ?? '').trim();
    final String contact = '';
    final String addr = '';
    // 名称只取「客户名称」后面紧跟的那一段文字；找不到「客户名称」就留空
    String name = '';
    final mName = RegExp(r'客户名称[\s:：]*([^\s\n:：]+)').firstMatch(text);
    if (mName != null) {
      var v = mName.group(1) ?? '';
      v = v.replaceAll(RegExp(r'[\s:：,，。;；]+$'), '');
      if (!RegExp(r'^[0-9]+$').hasMatch(v)) name = v;
    }
    final bool nameUsable = name.isNotEmpty;
    var filled = <String>[];
    // 号码重复时先询问是否继续填入
    if (phone.isNotEmpty) {
      final dup = await _findPhoneDup(phone);
      if (dup != null) {
        final go = await _askPhoneDup(dup);
        if (!go) {
          setState(() {
            if (addr.isNotEmpty) {
              _address.text = addr;
              filled.add('地址');
            }
            if (nameUsable && _name.text.trim().isEmpty) {
              _name.text = name;
              filled.add('名称');
            }
            if (contact.isNotEmpty && _contact.text.trim().isEmpty) {
              _contact.text = contact;
              filled.add('联系人');
            }
          });
          _toast(filled.isEmpty ? '已取消填入电话' : '已取消填入电话，已填入：' + filled.join('、'));
          return;
        }
      }
    }
    setState(() {
      if (phone.isNotEmpty) {
        _phone.text = phone;
        filled.add('电话');
      }
      if (addr.isNotEmpty) {
        _address.text = addr;
        filled.add('地址');
      }
      if (nameUsable && _name.text.trim().isEmpty) {
        _name.text = name;
        filled.add('名称');
      }
      if (contact.isNotEmpty && _contact.text.trim().isEmpty) {
        _contact.text = contact;
        filled.add('联系人');
      }
    });
    if (filled.isEmpty) {
      _toast('没识别到电话，请换一张更清晰的图片');
    } else {
      _toast('已填入：' + filled.join('、'));
    }
  }

  /// 查找是否已有同一个手机号的客户/供应商（编辑时排除自己）
  Future<Partner?> _findPhoneDup(String phone) async {
    final target = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (target.isEmpty) return null;
    try {
      final list = await PartnerService.list(widget.shopId, type: widget.type);
      for (final o in list) {
        if (_isEdit && o.id == widget.partner!.id) continue;
        final p = (o.phone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
        if (p.isNotEmpty && p == target) return o;
      }
    } catch (_) {}
    return null;
  }

  /// 发现重复手机号时弹窗询问，返回 true 表示继续
  Future<bool> _askPhoneDup(Partner dup) async {
    if (!mounted) return false;
    final r = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('手机号重复'),
        content: Text('电话号码已被客户『${dup.name}』使用，是否继续？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: const Text('继续'),
          ),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      _toast('请填写名称');
      return;
    }
    final phoneTxt = _phone.text.trim();
    if (phoneTxt.isNotEmpty) {
      final dup = await _findPhoneDup(phoneTxt);
      if (dup != null) {
        final go = await _askPhoneDup(dup);
        if (!go) return;
      }
    }
    setState(() => _saving = true);
    try {
      final data = <String, dynamic>{
        'type': widget.type,
        'name': name,
        'contact': _contact.text.trim().isEmpty ? null : _contact.text.trim(),
        'phone': _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        'address': _address.text.trim().isEmpty ? null : _address.text.trim(),
      };
      if (_isEdit) {
        await PartnerService.update(widget.partner!.id, data);
      } else {
        await PartnerService.create(
          widget.shopId,
          Partner(
            id: '',
            shopId: widget.shopId,
            type: widget.type,
            name: name,
            contact: data['contact'] as String?,
            phone: data['phone'] as String?,
            address: data['address'] as String?,
          ),
        );
      }
      _toast(_isEdit ? '已保存' : '已新增');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _toast('保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    _isEdit
                        ? '编辑${_isCust ? '客户' : '供应商'}'
                        : '新增${_isCust ? '客户' : '供应商'}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '识别电话和地址',
                    icon: _scanning
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.photo_camera_outlined),
                    onPressed: _scanning ? null : _ocrForPartner,
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
          contextMenuBuilder: noShareEditableMenu,
                controller: _name,
                autofocus: !_isEdit,
                decoration: const InputDecoration(
                  labelText: '名称 *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
          contextMenuBuilder: noShareEditableMenu,
                controller: _contact,
                decoration: const InputDecoration(
                  labelText: '联系人',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
          contextMenuBuilder: noShareEditableMenu,
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: '电话',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
          contextMenuBuilder: noShareEditableMenu,
                controller: _address,
                decoration: const InputDecoration(
                  labelText: '地址',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 46,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('保存'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
