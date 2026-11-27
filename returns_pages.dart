// ============================================================
// returns_pages.dart - ضایعات و برگشت‌ها (برگشت فروش/خرید + ضایعات)
// برگشت از تولید از طریق اکشن روی کارت تولید (inventory_pages) انجام می‌شود.
// ============================================================
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/constants.dart';
import '../core/db.dart';
import '../core/helpers.dart';
import '../core/models.dart';
import '../providers/store.dart';
import '../widgets/widgets.dart';

class ReturnsPage extends StatefulWidget {
  const ReturnsPage({super.key});
  @override State<ReturnsPage> createState() => _ReturnsPageState();
}

class _ReturnsPageState extends State<ReturnsPage> {
  int _tab = 0;
  List<Map<String, dynamic>> _saleReturns = [];
  List<Map<String, dynamic>> _purchaseReturns = [];
  List<Map<String, dynamic>> _productionReturns = [];
  List<Map<String, dynamic>> _wastes = [];
  bool _loading = true;

  @override void initState() { super.initState(); _loadAll(); }

  Future<void> _loadAll() async {
    _saleReturns = await DB.rawQuery("SELECT sr.*, s.code sale_code, c.name customer_name FROM sale_returns sr LEFT JOIN sales s ON s.id = sr.sale_id LEFT JOIN customers c ON c.id = s.customer_id ORDER BY sr.id DESC LIMIT 200");
    _purchaseReturns = await DB.rawQuery("SELECT pr.*, p.code purchase_code, sp.name supplier_name FROM purchase_returns pr LEFT JOIN purchases p ON p.id = pr.purchase_id LEFT JOIN suppliers sp ON sp.id = p.supplier_id ORDER BY pr.id DESC LIMIT 200");
    // v55: لیست تولیدات برگشت‌خورده (status='returned') با نام فرمول و تاریخ
    _productionReturns = await DB.rawQuery(
      "SELECT p.*, r.name recipe_name FROM productions p LEFT JOIN recipes r ON r.id = p.recipe_id "
      "WHERE p.status = 'returned' ORDER BY p.id DESC LIMIT 200");
    _wastes = await DB.rawQuery("SELECT w.*, m.name material_name, u.symbol FROM wastes w LEFT JOIN materials m ON m.id = w.material_id LEFT JOIN units u ON u.id = w.unit_id ORDER BY w.id DESC LIMIT 200");
    if (mounted) setState(() => _loading = false);
  }

  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    return Scaffold(
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 4), child: SlidingTabSelector(
          index: _tab,
          // v55: اضافه شدن تب «برگشت تولید» (جدا از «برگشت فروش»)
          labels: const ['برگشت فروش', 'برگشت تولید', 'برگشت خرید', 'ضایعات'],
          colors: [AppColors.moduleColors['sales']!, AppColors.moduleColors['production']!, AppColors.moduleColors['purchases']!, AppColors.moduleColors['returns']!],
          onChanged: (i) => setState(() => _tab = i),
        )),
        Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(onRefresh: _loadAll, child: switch (_tab) {
              0 => _saleReturnsList(s),
              1 => _productionReturnsList(s),
              2 => _purchaseReturnsList(s),
              _ => _wastesList(s),
            })),
      ]),
      floatingActionButton: _tab == 3 ? LabeledFAB(label: 'ثبت ضایعات', icon: Icons.add, onPressed: () => _addWaste(context)) : null,
    );
  }

  // ---- برگشت از فروش ----
  Widget _saleReturnsList(Store s) {
    if (_saleReturns.isEmpty) return ListView(children: [const SizedBox(height: 40), const EmptyState(message: 'هنوز برگشت فروشی ثبت نشده. از کارت فاکتور، دکمه برگشت را بزنید.', icon: Icons.undo_rounded)]);
    return ListView.separated(padding: const EdgeInsets.fromLTRB(12, 4, 12, 80), itemCount: _saleReturns.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (_, i) {
        final r = _saleReturns[i];
        return TileCard(
          leading: CircleAvatar(backgroundColor: AppColors.moduleColors['sales']!.withOpacity(0.12), child: Icon(Icons.undo_rounded, color: AppColors.moduleColors['sales'])),
          title: 'برگشت فروش ${r['code']}', subtitle: 'فاکتور ${r['sale_code'] ?? '-'} • ${r['customer_name'] ?? '-'} • ${H.faDigits(r['date'] as String)} • ${H.money(r['total'])}',
          trailing: H.money(r['total']), accent: AppColors.moduleColors['sales'],
          actions: [IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () async {
            if (await ConfirmDialog.show(context, message: 'حذف این برگشت فروش؟ (کالاها در انبار می‌ماند)') == true) {
              await DB.delete('sale_returns', 'id = ?', [r['id']]);
              await _loadAll(); if (context.mounted) showSuccess(context, 'حذف شد');
            }
          })],
        );
      });
  }

  // ---- v55: برگشت از تولید ----
  // عملیات «برگشت از تولید» از کارت تولید (صفحه تولید) انجام می‌شود — اینجا فقط لیست
  // تولیدات برگشت‌خورده (status='returned') نمایش داده می‌شود تا کاربر تاریخچه را ببیند.
  Widget _productionReturnsList(Store s) {
    if (_productionReturns.isEmpty) return ListView(children: [const SizedBox(height: 40), const EmptyState(message: 'هنوز برگشت تولیدی ثبت نشده. از کارت تولید (صفحه تولید)، دکمه برگشت را بزنید.', icon: Icons.undo_rounded)]);
    return ListView.separated(padding: const EdgeInsets.fromLTRB(12, 4, 12, 80), itemCount: _productionReturns.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (_, i) {
        final r = _productionReturns[i];
        final producedQty = (r['produced_qty'] as num?)?.toDouble() ?? 0;
        final dateStr = (r['planned_date'] as String?)?.isNotEmpty == true
          ? r['planned_date'] as String : (r['created_at'] as String? ?? '');
        return TileCard(
          leading: CircleAvatar(backgroundColor: AppColors.moduleColors['production']!.withOpacity(0.12), child: Icon(Icons.undo_rounded, color: AppColors.moduleColors['production'])),
          title: 'برگشت تولید ${r['code']}', subtitle: '${r['recipe_name'] ?? '-'} • ${H.num(producedQty)} کیک • ${H.faDigits(dateStr)}',
          trailing: '${H.num(producedQty)} کیک', accent: AppColors.moduleColors['production'],
        );
      });
  }

  // ---- برگشت از خرید ----
  Widget _purchaseReturnsList(Store s) {
    if (_purchaseReturns.isEmpty) return ListView(children: [const SizedBox(height: 40), const EmptyState(message: 'هنوز برگشت خریدی ثبت نشده. از کارت رسید، دکمه برگشت را بزنید.', icon: Icons.undo_rounded)]);
    return ListView.separated(padding: const EdgeInsets.fromLTRB(12, 4, 12, 80), itemCount: _purchaseReturns.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (_, i) {
        final r = _purchaseReturns[i];
        return TileCard(
          leading: CircleAvatar(backgroundColor: AppColors.moduleColors['purchases']!.withOpacity(0.12), child: Icon(Icons.undo_rounded, color: AppColors.moduleColors['purchases'])),
          title: 'برگشت خرید ${r['code']}', subtitle: 'رسید ${r['purchase_code'] ?? '-'} • ${r['supplier_name'] ?? '-'} • ${H.faDigits(r['date'] as String)} • ${H.money(r['total'])}',
          trailing: H.money(r['total']), accent: AppColors.moduleColors['purchases'],
          actions: [IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () async {
            if (await ConfirmDialog.show(context, message: 'حذف این برگشت خرید؟') == true) {
              await DB.delete('purchase_returns', 'id = ?', [r['id']]);
              await _loadAll(); if (context.mounted) showSuccess(context, 'حذف شد');
            }
          })],
        );
      });
  }

  // ---- ضایعات ----
  Widget _wastesList(Store s) {
    if (_wastes.isEmpty) return ListView(children: [const SizedBox(height: 40), const EmptyState(message: 'هنوز ضایعی ثبت نشده', icon: Icons.delete_sweep_rounded)]);
    return ListView.separated(padding: const EdgeInsets.fromLTRB(12, 4, 12, 80), itemCount: _wastes.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (_, i) {
        final w = _wastes[i];
        return TileCard(
          leading: CircleAvatar(backgroundColor: AppColors.moduleColors['returns']!.withOpacity(0.12), child: Icon(Icons.delete_sweep_rounded, color: AppColors.moduleColors['returns'])),
          title: 'ضایعات ${w['code']}', subtitle: '${w['material_name'] ?? '-'} • ${H.qty(w['quantity'], w['symbol'] as String?)} • ${H.faDigits(w['date'] as String)}${w['reason'] != null ? " • ${w['reason']}" : ""}',
          trailing: H.qty(w['quantity']), accent: AppColors.moduleColors['returns'],
          actions: [IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () async {
            if (await ConfirmDialog.show(context, message: 'حذف سند ضایعات؟ ماده اولیه به انبار برگشت می‌خورد.') == true) {
              await context.read<Store>().deleteWaste(w['id'] as int);
              await _loadAll(); if (context.mounted) showSuccess(context, 'حذف شد و ماده به انبار برگشت');
            }
          })],
        );
      });
  }

  // ---- ثبت ضایعات ----
  Future<void> _addWaste(BuildContext context) async {
    final s = context.read<Store>();
    if (s.materials.isEmpty) { showError(context, 'ابتدا کالا/ماده اولیه تعریف کنید'); return; }
    int? matId = s.materials.first.id;
    final qty = TextEditingController();
    final reason = TextEditingController();
    String stage = 'production';
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: const Text('ثبت ضایعات'),
      content: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<int>(value: matId, decoration: const InputDecoration(labelText: 'کالا/ماده اولیه'), items: s.materials.map((m) => DropdownMenuItem(value: m.id, child: Text('${m.name} - موجودی: ${H.qty(m.stock, s.unitName(m.unitId))}'))).toList(), onChanged: (v) => ss(() => matId = v)),
        formField('مقدار ضایعات', qty, validator: H.requiredNum, kb: TextInputType.number),
        DropdownButtonFormField<String>(value: stage, decoration: const InputDecoration(labelText: 'مرحله'), items: const [
          DropdownMenuItem(value: 'production', child: Text('تولید')), DropdownMenuItem(value: 'storage', child: Text('انبار')),
          DropdownMenuItem(value: 'transport', child: Text('حمل‌ونقل')), DropdownMenuItem(value: 'other', child: Text('سایر')),
        ], onChanged: (v) => ss(() => stage = v ?? 'production')),
        formField('دلیل (اختیاری)', reason, maxLines: 2),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
        ElevatedButton.icon(onPressed: () {
          if (!formKey.currentState!.validate()) return;
          Navigator.pop(ctx, true);
        }, icon: const Icon(Icons.delete_sweep_rounded), label: const Text('ثبت ضایعات')),
      ],
    )));
    if (ok != true) return;
    final mat = s.materialById(matId);
    final q = H.parseDouble(qty.text) ?? 0;
    if (q <= 0) { showError(context, 'مقدار معتبر وارد کنید'); return; }
    if (mat != null && q > mat.stock && !s.negativeSales) {
      if (await ConfirmDialog.show(context, title: 'موجودی ناکافی', message: 'موجودی «${mat.name}» کمتر از مقدار ضایعات است. ادامه می‌دهید؟', confirmText: 'ادامه') != true) return;
    }
    try {
      await s.recordWaste(matId!, q, mat?.unitId, reason: reason.text.isEmpty ? stage : reason.text, stage: stage, allowNegative: true);
      await _loadAll();
      if (context.mounted) showSuccess(context, 'ضایعات ثبت شد و از انبار کسر شد');
    } catch (e) {
      if (context.mounted) showError(context, '$e');
    }
  }
}
