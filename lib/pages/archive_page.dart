import 'package:flutter/material.dart';
import '../services/archive_service.dart';
import '../services/local_db.dart';

/// 商品档案设置页
/// 结构对照「商品档案设置」截图：
///   [商品] 收起/展开商品相关功能
///     商品分类 / 商品单位 / 商品规格 / 自定义字段 / 条码对照表 / 条码方案 / 价格类型 / 商品性质档案
///   [客户] 展开/收起客户相关功能
///     客户
class ArchivePage extends StatefulWidget {
  const ArchivePage({super.key});

  @override
  State<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<ArchivePage> {
  bool _productExpanded = true;
  bool _customerExpanded = false;

  @override
  void initState() {
    super.initState();
    _productExpanded = !ArchiveService.isCollapsed('product_group');
    _customerExpanded = !ArchiveService.isCollapsed('customer_group');
  }

  void _toggleProduct() {
    setState(() => _productExpanded = !_productExpanded);
    ArchiveService.setCollapsed('product_group', !_productExpanded);
  }

  void _toggleCustomer() {
    setState(() => _customerExpanded = !_customerExpanded);
    ArchiveService.setCollapsed('customer_group', !_customerExpanded);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('商品档案设置', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1E293B),
        elevation: 0.5,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: [
          _groupCard(
            icon: Icons.inventory_2_outlined,
            iconColor: const Color(0xFFE11D2E),
            title: '商品',
            subtitle: _productExpanded ? '收起商品相关功能' : '展开商品相关功能',
            expanded: _productExpanded,
            onToggle: _toggleProduct,
            children: [
              _itemTile(
                icon: Icons.category_outlined,
                color: const Color(0xFFE11D2E),
                title: '商品分类',
                desc: '创建商品分类（如：白酒类、香烟类等）',
                onTap: () => _openArchiveList(
                  kind: ArchiveService.kindCategory,
                  title: '商品分类',
                  hint: '例如：白酒类、香烟类',
                  descHint: '分类说明（可不填）',
                ),
              ),
              _itemTile(
                icon: Icons.straighten,
                color: const Color(0xFF16A34A),
                title: '商品单位',
                desc: '创建常用单位（如：件、包、个等）',
                onTap: () => _openArchiveList(
                  kind: ArchiveService.kindUnit,
                  title: '商品单位',
                  hint: '例如：件、包、个、瓶',
                  descHint: '单位说明（可不填）',
                ),
              ),
              _itemTile(
                icon: Icons.tune,
                color: const Color(0xFFEA580C),
                title: '商品规格',
                desc: '创建商品规格（如：500ml、大包、小包等）',
                onTap: () => _openArchiveList(
                  kind: ArchiveService.kindSpec,
                  title: '商品规格',
                  hint: '例如：500ml、大包、小包',
                  descHint: '规格说明（可不填）',
                ),
              ),
              _itemTile(
                icon: Icons.list_alt,
                color: const Color(0xFF7C3AED),
                title: '自定义字段（原商品属性）',
                desc: '为商品增加自定义字段（如：产地、保质期等）',
                onTap: () => _openArchiveList(
                  kind: ArchiveService.kindField,
                  title: '自定义字段',
                  hint: '例如：产地、保质期、颜色',
                  descHint: '字段说明（可不填）',
                ),
              ),
              _itemTile(
                icon: Icons.qr_code_2,
                color: const Color(0xFF0891B2),
                title: '条码对照表',
                desc: '如：鞋子有两个条码690001和690002',
                onTap: () => _openBarcodeTable(),
              ),
              _itemTile(
                icon: Icons.qr_code_scanner,
                color: const Color(0xFFE11D2E),
                title: '条码方案',
                desc: '设置条码生成规则（前缀 + 流水号）',
                onTap: () => _openBarcodePlan(),
              ),
              _itemTile(
                icon: Icons.sell_outlined,
                color: const Color(0xFFDB2777),
                title: '价格类型',
                desc: '设置进价、零售价、批发价、吊牌价等',
                onTap: () => _openArchiveList(
                  kind: ArchiveService.kindPriceType,
                  title: '价格类型',
                  hint: '例如：进价、零售价、批发价、吊牌价',
                  descHint: '价格类型说明（可不填）',
                ),
              ),
              _itemTile(
                icon: Icons.local_offer_outlined,
                color: const Color(0xFF9333EA),
                title: '商品性质档案',
                desc: '设置商品开单性质',
                onTap: () => _openArchiveList(
                  kind: ArchiveService.kindNature,
                  title: '商品性质档案',
                  hint: '例如：正常品、赠品、样品',
                  descHint: '性质说明（可不填）',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _groupCard(
            icon: Icons.people_outline,
            iconColor: const Color(0xFF0891B2),
            title: '客户',
            subtitle: _customerExpanded ? '收起客户相关功能' : '展开客户相关功能',
            expanded: _customerExpanded,
            onToggle: _toggleCustomer,
            children: [
              _itemTile(
                icon: Icons.person_outline,
                color: const Color(0xFF0891B2),
                title: '客户',
                desc: '创建商品销售客户的姓名、电话、地址等',
                onTap: () => _openArchiveList(
                  kind: 'customer',
                  title: '客户',
                  hint: '客户名称',
                  descHint: '电话 / 地址（可不填）',
                  partnerType: 'customer',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ================= 分组卡片 =================
  Widget _groupCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool expanded,
    required VoidCallback onToggle,
    required List<Widget> children,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: iconColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(icon, size: 19, color: iconColor),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    color: const Color(0xFF94A3B8),
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            const Divider(height: 1, thickness: 0.6, color: Color(0xFFEEF2F7)),
            ...children,
          ],
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _itemTile({
    required IconData icon,
    required Color color,
    required String title,
    required String desc,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: Icon(icon, size: 20, color: color),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    desc,
                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 20, color: Color(0xFFCBD5E1)),
          ],
        ),
      ),
    );
  }

  // ================= 跳转 =================
  Future<void> _openArchiveList({
    required String kind,
    required String title,
    required String hint,
    required String descHint,
    String? partnerType,
  }) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _ArchiveListPage(
          kind: kind,
          title: title,
          hint: hint,
          descHint: descHint,
          partnerType: partnerType,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openBarcodeTable() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const _BarcodeTablePage()),
    );
  }

  Future<void> _openBarcodePlan() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const _BarcodePlanPage()),
    );
  }
}

// ============================================================
// 通用档案列表页（分类 / 单位 / 规格 / 自定义字段 / 价格类型 / 性质 / 客户）
// ============================================================
class _ArchiveListPage extends StatefulWidget {
  final String kind;
  final String title;
  final String hint;
  final String descHint;
  final String? partnerType;

  const _ArchiveListPage({
    required this.kind,
    required this.title,
    required this.hint,
    required this.descHint,
    this.partnerType,
  });

  @override
  State<_ArchiveListPage> createState() => _ArchiveListPageState();
}

class _ArchiveListPageState extends State<_ArchiveListPage> {
  @override
  Widget build(BuildContext context) {
    final isPartner = widget.partnerType != null;
    final rows = isPartner ? _partnerRows() : ArchiveService.list(widget.kind);

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: Text(widget.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1E293B),
        elevation: 0.5,
      ),
      body: rows.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.inbox_outlined, size: 52, color: Colors.grey.shade300),
                  const SizedBox(height: 10),
                  Text('还没有${widget.title}',
                      style: const TextStyle(fontSize: 14, color: Color(0xFF94A3B8))),
                  const SizedBox(height: 6),
                  const Text('点右下角 ＋ 添加',
                      style: TextStyle(fontSize: 12, color: Color(0xFFCBD5E1))),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final r = rows[i];
                final name = (r['name'] ?? '').toString();
                final desc = (r['desc'] ?? r['phone'] ?? '').toString();
                return Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: ListTile(
                    dense: true,
                    title: Text(name,
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                    subtitle: desc.isEmpty
                        ? null
                        : Text(desc, style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 19, color: Color(0xFFE11D2E)),
                          onPressed: () => _edit(r),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 19, color: Color(0xFFEF4444)),
                          onPressed: () => _delete(r),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        backgroundColor: const Color(0xFFE11D2E),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add, size: 20),
        label: Text('新增${widget.title}'),
      ),
    );
  }

  List<Map<String, dynamic>> _partnerRows() {
    final list = LocalDb.I
        .rows('partners')
        .where((r) => (r['type'] ?? widget.partnerType) == widget.partnerType)
        .toList();
    list.sort((a, b) => (a['name'] ?? '')
        .toString()
        .compareTo((b['name'] ?? '').toString()));
    return list;
  }

  Future<void> _add() async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _ArchiveEditDialog(
        title: '新增${widget.title}',
        hint: widget.hint,
        descHint: widget.descHint,
        isPartner: widget.partnerType != null,
        kind: widget.kind,
      ),
    );
    if (changed == true && mounted) setState(() {});
  }

  Future<void> _edit(Map<String, dynamic> row) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _ArchiveEditDialog(
        title: '编辑${widget.title}',
        hint: widget.hint,
        descHint: widget.descHint,
        isPartner: widget.partnerType != null,
        kind: widget.kind,
        initial: row,
      ),
    );
    if (changed == true && mounted) setState(() {});
  }

  Future<void> _delete(Map<String, dynamic> row) async {
    final name = (row['name'] ?? '').toString();
    final used = widget.partnerType != null
        ? 0
        : ArchiveService.usedByProducts(widget.kind, name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('确认删除'),
        content: Text(used > 0
            ? '「$name」已被 $used 个商品使用，删除后商品上仍保留原文字。确定删除？'
            : '确定删除「$name」吗？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除', style: TextStyle(color: Color(0xFFEF4444))),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (widget.partnerType != null) {
      await LocalDb.I.delete('partners', row['id'].toString());
    } else {
      await ArchiveService.remove(row['id'].toString());
    }
    if (mounted) setState(() {});
  }
}

// ============================================================
// 新增 / 编辑 弹窗
// ============================================================
class _ArchiveEditDialog extends StatefulWidget {
  final String title;
  final String hint;
  final String descHint;
  final bool isPartner;
  final String kind;
  final Map<String, dynamic>? initial;

  const _ArchiveEditDialog({
    required this.title,
    required this.hint,
    required this.descHint,
    required this.isPartner,
    required this.kind,
    this.initial,
  });

  @override
  State<_ArchiveEditDialog> createState() => _ArchiveEditDialogState();
}

class _ArchiveEditDialogState extends State<_ArchiveEditDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  String? _err;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: (widget.initial?['name'] ?? '').toString());
    _descCtrl = TextEditingController(
      text: (widget.initial?['desc'] ?? widget.initial?['phone'] ?? '').toString(),
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _err = '请填写名称');
      return;
    }
    final desc = _descCtrl.text.trim();
    final existing = widget.initial;

    if (widget.isPartner) {
      final data = {'name': name, 'phone': desc};
      if (existing == null) {
        await LocalDb.I.insert('partners', {
          'shop_id': LocalDb.defaultShopId,
          'type': 'customer',
          ...data,
        });
      } else {
        await LocalDb.I.update('partners', existing['id'].toString(), data);
      }
    } else {
      if (existing == null) {
        await ArchiveService.add(widget.kind, {'name': name, 'desc': desc});
      } else {
        await ArchiveService.update(existing['id'].toString(), {
          'name': name,
          'desc': desc,
        });
      }
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            decoration: InputDecoration(
              labelText: '名称',
              hintText: widget.hint,
              errorText: _err,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descCtrl,
            decoration: InputDecoration(
              labelText: widget.isPartner ? '电话 / 地址' : '说明',
              hintText: widget.descHint,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}

// ============================================================
// 条码对照表
// ============================================================
class _BarcodeTablePage extends StatefulWidget {
  const _BarcodeTablePage();

  @override
  State<_BarcodeTablePage> createState() => _BarcodeTablePageState();
}

class _BarcodeTablePageState extends State<_BarcodeTablePage> {
  static const String kind = 'barcode_map';

  @override
  Widget build(BuildContext context) {
    final rows = ArchiveService.list(kind);
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('条码对照表',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1E293B),
        elevation: 0.5,
      ),
      body: rows.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.qr_code_2, size: 52, color: Colors.grey.shade300),
                  const SizedBox(height: 10),
                  const Text('还没有条码对照记录',
                      style: TextStyle(fontSize: 14, color: Color(0xFF94A3B8))),
                  const SizedBox(height: 6),
                  const Text('一个商品可对应多个条码，扫码时自动匹配',
                      style: TextStyle(fontSize: 12, color: Color(0xFFCBD5E1))),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final r = rows[i];
                return Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.qr_code_2, color: Color(0xFF0891B2), size: 22),
                    title: Text((r['name'] ?? '').toString(),
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                    subtitle: Text('条码：${r['desc'] ?? ''}',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, size: 19, color: Color(0xFFEF4444)),
                      onPressed: () async {
                        await ArchiveService.remove(r['id'].toString());
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final ok = await showDialog<bool>(
            context: context,
            builder: (_) => const _ArchiveEditDialog(
              title: '新增条码对照',
              hint: '商品名称',
              descHint: '条码（如 690001）',
              isPartner: false,
              kind: kind,
            ),
          );
          if (ok == true && mounted) setState(() {});
        },
        backgroundColor: const Color(0xFF0891B2),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add, size: 20),
        label: const Text('新增对照'),
      ),
    );
  }
}

// ============================================================
// 条码方案
// ============================================================
class _BarcodePlanPage extends StatefulWidget {
  const _BarcodePlanPage();

  @override
  State<_BarcodePlanPage> createState() => _BarcodePlanPageState();
}

class _BarcodePlanPageState extends State<_BarcodePlanPage> {
  static const String kind = 'barcode_plan';
  final _prefixCtrl = TextEditingController();
  final _lenCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final rows = ArchiveService.list(kind);
    if (rows.isNotEmpty) {
      _prefixCtrl.text = (rows.first['name'] ?? '').toString();
      _lenCtrl.text = (rows.first['desc'] ?? '6').toString();
    } else {
      _prefixCtrl.text = 'SH';
      _lenCtrl.text = '6';
    }
  }

  @override
  void dispose() {
    _prefixCtrl.dispose();
    _lenCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final rows = ArchiveService.list(kind);
    final data = {'name': _prefixCtrl.text.trim(), 'desc': _lenCtrl.text.trim()};
    if (rows.isEmpty) {
      await ArchiveService.add(kind, data);
    } else {
      await ArchiveService.update(rows.first['id'].toString(), data);
    }
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('条码方案已保存')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('条码方案',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1E293B),
        elevation: 0.5,
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('条码生成规则',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                const Text('生成商品条码 = 前缀 + 流水号',
                    style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
                const SizedBox(height: 16),
                TextField(
                  controller: _prefixCtrl,
                  decoration: const InputDecoration(
                    labelText: '条码前缀',
                    hintText: '例如：SH',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _lenCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '流水号位数',
                    hintText: '例如：6',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: FilledButton(
                    onPressed: _save,
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D2E)),
                    child: const Text('保存方案', style: TextStyle(fontSize: 15)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
