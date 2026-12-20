import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/shop_service.dart';
import '../widgets/no_share_menu.dart';

/// 店铺设置：店名 / 电话 / 地址 / 微信 / 小票页脚
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _wechatCtrl = TextEditingController();
  final _footerCtrl = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  String _inviteCode = '';
  String _shopId = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _wechatCtrl.dispose();
    _footerCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final shop = await ShopService.myShop();
      if (shop != null) {
        _nameCtrl.text = (shop['name'] ?? '') as String? ?? '';
        _phoneCtrl.text = (shop['phone'] ?? '') as String? ?? '';
        _addressCtrl.text = (shop['address'] ?? '') as String? ?? '';
        _wechatCtrl.text = (shop['wechat'] ?? '') as String? ?? '';
        _footerCtrl.text = (shop['footer_text'] ?? '') as String? ?? '';
        _inviteCode = (shop['invite_code'] ?? '') as String? ?? '';
        _shopId = (shop['id'] ?? '') as String? ?? '';
      }
    } catch (e) {
      _toast('加载失败：$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _toast('店名不能为空');
      return;
    }
    setState(() => _saving = true);
    try {
      if (_shopId.isEmpty) {
        _toast('店铺信息未加载');
        return;
      }
      await ShopService.updateShop(_shopId, {
        'name': name,
        'phone': _phoneCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
        'wechat': _wechatCtrl.text.trim(),
        'footer_text': _footerCtrl.text.trim(),
      });
      _toast('已保存');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _toast('保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('店铺设置')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_inviteCode.isNotEmpty) _inviteCard(),
                const SizedBox(height: 8),
                _field(_nameCtrl, '店铺名称', hint: '例如：张三百货'),
                _field(_phoneCtrl, '联系电话', hint: '用于小票底部展示',
                    keyboard: TextInputType.phone),
                _field(_addressCtrl, '店铺地址', hint: '用于小票底部展示', maxLines: 2),
                _field(_wechatCtrl, '微信号', hint: '用于小票底部展示'),
                _field(_footerCtrl, '小票页脚', hint: '谢谢惠顾，欢迎再次光临', maxLines: 2),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: _saving
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('保存'),
                ),
              ],
            ),
    );
  }

  Widget _inviteCard() {
    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('邀请码（发给另一台手机加入）',
                      style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 4),
                  SelectableText(
                    _inviteCode,
                    contextMenuBuilder: noShareEditableMenu,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 4,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '复制',
              icon: const Icon(Icons.copy),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: _inviteCode));
                _toast('邀请码已复制');
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label, {
    String? hint,
    int maxLines = 1,
    TextInputType? keyboard,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: ctrl,
        maxLines: maxLines,
        keyboardType: keyboard,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }
}
