// 客户/供应商 编辑弹层（从 partner_list_page.dart 抽出，供多页复用）
import 'dart:async';
import 'package:flutter/material.dart';
import '../models/partner.dart';
import '../services/partner_service.dart';
import '../services/location_service.dart';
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
  double? _lat;
  double? _lng;
  bool _locating = false;
  // 地址联想：高德 Web 服务 输入提示
  List<Map<String, String>> _addressTips = [];
  Timer? _tipsTimer;
  int _tipsSeq = 0;
  bool _suppressTips = false;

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
    _lat = p?.lat;
    _lng = p?.lng;
    _address.addListener(_onAddressChanged);
  }

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _phone.dispose();
    _tipsTimer?.cancel();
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

  /// 地址输入变化时做防抖联想（高德 Web 服务）
  void _onAddressChanged() {
    if (_suppressTips) return;
    final kw = _address.text.trim();
    _tipsTimer?.cancel();
    if (kw.length < 2) {
      if (_addressTips.isNotEmpty) {
        setState(() => _addressTips = []);
      }
      return;
    }
    final seq = ++_tipsSeq;
    _tipsTimer = Timer(const Duration(milliseconds: 350), () async {
      final list = await LocationService.inputTips(kw);
      if (!mounted || seq != _tipsSeq) return;
      setState(() => _addressTips = list);
    });
  }

  void _onTipTap(Map<String, String> tip) {
    final name = tip['name'] ?? '';
    final addr = tip['addr'] ?? '';
    final full = addr.isNotEmpty && addr != '[]' && !name.contains(addr)
        ? '$name $addr'
        : name;
    final la = double.tryParse(tip['lat'] ?? '');
    final ln = double.tryParse(tip['lng'] ?? '');
    _tipsTimer?.cancel();
    _tipsSeq++;
    _suppressTips = true;
    _address.text = full;
    _suppressTips = false;
    setState(() {
      _addressTips = [];
      if (la != null && ln != null) {
        _lat = la;
        _lng = ln;
      }
    });
    FocusScope.of(context).unfocus();
  }

  /// 打开内置地图选点页，成功后反查中文地址（地址为空时回填）
  Future<void> _pickLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final r = await LocationService.pickLocation(
          lat: _lat, lng: _lng, addr: _address.text.trim());
      if (r == null) {
        _toast('未选择位置');
        return;
      }
      if (!mounted) return;
      setState(() {
        _lat = r[0];
        _lng = r[1];
      });
      if (_address.text.trim().isEmpty) {
        final addr = await LocationService.reverseGeocode(r[0], r[1]);
        if (addr != null && addr.isNotEmpty && mounted) {
          setState(() => _address.text = addr);
        }
      }
      _toast('已记录位置');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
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
        'lat': _lat,
        'lng': _lng,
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
            lat: _lat,
            lng: _lng,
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
                onChanged: (_) => _onAddressChanged(),
                decoration: InputDecoration(
                  labelText: '地址',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: _locating
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : IconButton(
                          tooltip: '地图定位',
                          icon: const Icon(Icons.location_on_outlined,
                              color: Colors.red),
                          onPressed: _pickLocation,
                        ),
                ),
              ),
              if (_addressTips.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  constraints: const BoxConstraints(maxHeight: 210),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: Colors.black12),
                    borderRadius: BorderRadius.circular(6),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x14000000),
                          blurRadius: 6,
                          offset: Offset(0, 2)),
                    ],
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    itemCount: _addressTips.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: Colors.black12),
                    itemBuilder: (_, i) {
                      final t = _addressTips[i];
                      final nm = t['name'] ?? '';
                      final ad = t['addr'] ?? '';
                      final showAd =
                          ad.isNotEmpty && ad != '[]' && !nm.contains(ad);
                      return InkWell(
                        onTap: () => _onTipTap(t),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(nm,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 14)),
                              if (showAd)
                                Text(ad,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.grey)),
                            ],
                          ),
                        ),
                      );
                    },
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
