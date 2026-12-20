import 'package:flutter/material.dart';
import '../models/combo.dart';
import '../services/combo_service.dart';
import '../services/shop_service.dart';
import '../utils/format.dart';
import 'combo_edit_page.dart';

/// 套餐列表：组合商品打包销售
class ComboPage extends StatefulWidget {
  const ComboPage({super.key});
  @override
  State<ComboPage> createState() => _ComboPageState();
}

class _ComboPageState extends State<ComboPage> {
  final _searchCtrl = TextEditingController();
  String? _shopId;
  bool _loading = true;
  List<Combo> _all = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _shopId ??= await ShopService.requireShopId();
      _all = await ComboService.list(_shopId!);
    } catch (_) {
      _all = [];
    }
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _openEditor({Combo? combo}) async {
    final shopId = _shopId;
    if (shopId == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ComboEditPage(shopId: shopId, combo: combo),
      ),
    );
    await _load();
  }

  Future<void> _confirmRemove(Combo c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除套餐'),
        content: Text('确定删除「${c.name}」吗？删除后不可恢复，已开出的单据不受影响。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除', style: TextStyle(color: Color(0xFFE11D2E))),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ComboService.remove(c.id);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已删除')));
  }

  List<Combo> get _filtered {
    final k = _searchCtrl.text.trim().toLowerCase();
    if (k.isEmpty) return _all;
    return _all.where((c) => c.name.toLowerCase().contains(k)).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F4F9),
      appBar: AppBar(
        title: const Text('套餐'),
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: const Color(0xFF0F172A),
        actions: [
          TextButton.icon(
            onPressed: _loading ? null : () => _openEditor(),
            icon: const Icon(Icons.add, size: 18, color: Color(0xFFE11D2E)),
            label: const Text('新建套餐',
                style: TextStyle(color: Color(0xFFE11D2E), fontSize: 13)),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : Column(
              children: [
                _searchBar(),
                Expanded(child: _listView()),
              ],
            ),
    );
  }

  Widget _searchBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Container(
        height: 36,
        decoration: BoxDecoration(
          color: const Color(0xFFF1F4F9),
          borderRadius: BorderRadius.circular(18),
        ),
        child: TextField(
          controller: _searchCtrl,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(fontSize: 13),
          decoration: const InputDecoration(
            hintText: '搜索套餐名称',
            hintStyle: TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
            prefixIcon: Icon(Icons.search, size: 18, color: Color(0xFF94A3B8)),
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 9),
          ),
        ),
      ),
    );
  }

  Widget _listView() {
    final list = _filtered;
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.card_giftcard, size: 56, color: Colors.grey.shade300),
            const SizedBox(height: 12),
            Text(
              _all.isEmpty ? '还没有套餐\n把几件商品打包成一个套餐来卖' : '没找到匹配的套餐',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
            ),
            if (_all.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: ElevatedButton(
                  onPressed: () => _openEditor(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE11D2E),
                    foregroundColor: Colors.white,
                    elevation: 0,
                  ),
                  child: const Text('新建套餐'),
                ),
              ),
          ],
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _comboTile(list[i]),
    );
  }

  Widget _comboTile(Combo c) {
    return GestureDetector(
      onTap: () => _openEditor(combo: c),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE11D2E).withOpacity(0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.card_giftcard,
                      size: 19, color: Color(0xFFE11D2E)),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              c.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 14.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (!c.isActive)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade200,
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Text('已停用',
                                  style: TextStyle(
                                      fontSize: 10, color: Colors.grey.shade600)),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${c.items.length} 种商品 · 共 ${Fmt.qty(c.totalQty)} 件 · ${c.discountPct}% 折扣',
                        style: TextStyle(
                            fontSize: 11.5, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '¥${Fmt.moneyShort(c.price)}',
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFE11D2E)),
                    ),
                    if (c.save > 0)
                      Text(
                        '省 ¥${Fmt.moneyShort(c.save)}',
                        style: const TextStyle(
                            fontSize: 10.5, color: Color(0xFF16A34A)),
                      ),
                  ],
                ),
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.more_vert,
                      size: 18, color: Colors.grey.shade500),
                  onSelected: (v) {
                    if (v == 'edit') {
                      _openEditor(combo: c);
                    } else if (v == 'toggle') {
                      ComboService.update(c.id, isActive: !c.isActive)
                          .then((_) => _load());
                    } else if (v == 'del') {
                      _confirmRemove(c);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                        value: 'edit',
                        child: Text('编辑', style: TextStyle(fontSize: 13))),
                    PopupMenuItem(
                      value: 'toggle',
                      child: Text(c.isActive ? '停用' : '启用',
                          style: const TextStyle(fontSize: 13)),
                    ),
                    const PopupMenuItem(
                      value: 'del',
                      child: Text('删除',
                          style: TextStyle(
                              fontSize: 13, color: Color(0xFFE11D2E))),
                    ),
                  ],
                ),
              ],
            ),
            if (c.items.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: c.items
                      .map((it) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1.5),
                            child: Row(
                              children: [
                                const Icon(Icons.circle,
                                    size: 4, color: Color(0xFFCBD5E1)),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    it.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFF475569)),
                                  ),
                                ),
                                Text(
                                  '×${Fmt.qty(it.qty)}${it.unit}',
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ))
                      .toList(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}