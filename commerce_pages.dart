// ============================================================
// commerce_pages.dart - تولید، سفارش، فروش (فاکتور)، مشتری، تأمین‌کننده، خرید
// ============================================================
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show debugPrint; // v75-dev: برای log خطاهای journal
import 'package:provider/provider.dart';
import '../core/constants.dart';
import '../core/db.dart';
import '../core/helpers.dart';
import '../core/models.dart';
import '../core/stock_service.dart';
import '../core/ledger_service.dart'; // v75-dev: اتصال عملیات به حسابداری
import '../providers/store.dart';
import '../widgets/widgets.dart';
import 'invoice.dart';

// ProductionPage در inventory_pages.dart تعریف شده است

// ===================== ۹) فروش/فاکتور (با قیمت تمام‌شده و پیشنهادی + دو نوع) =====================
class SalesPage extends StatefulWidget {
  const SalesPage({super.key, this.prefillMaterialId, this.prefillQty, this.editSaleId});
  final int? prefillMaterialId;
  final double? prefillQty;
  // v64: اگر set شود، فرم ویرایش فاکتور با این id باز می‌شود (از InvoicePreview)
  final int? editSaleId;
  @override State<SalesPage> createState() => _SalesPageState();
}
class _SalesPageState extends State<SalesPage> {
  List<Map<String, dynamic>> _list = [];
  @override void initState() { super.initState(); _load(); _checkPrefill(); }
  // v61/v64: اگر با prefill آمده (از دکمه خروج انبار)، فرم فاکتور جدید با قلم آماده باز کن.
  // اگر با editSaleId آمده (از InvoicePreview)، فرم ویرایش آن فاکتور را باز کن.
  void _checkPrefill() {
    if (widget.editSaleId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadAndEdit());
    } else if (widget.prefillMaterialId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _edit(context, prefillMaterialId: widget.prefillMaterialId, prefillQty: widget.prefillQty));
    }
  }
  // v64: بارگذاری فاکتور و باز کردن فرم ویرایش
  Future<void> _loadAndEdit() async {
    final rows = await DB.query('sales', where: 'id = ?', whereArgs: [widget.editSaleId]);
    if (rows.isNotEmpty && mounted) {
      _edit(context, row: rows.first);
    }
  }
  Future<void> _load() async {
    // v48fix2: شمارش تعداد برگشت‌های هر فاکتور برای نمایش badge «برگشتی»
    // v48fix3: افزودن total_qty برای تشخیص فاکتور کامل‌برگشتی
    // v74fix باه ۵: فاکتورهای بایگانی‌شده (is_archived=1) از لیست اصلی فیلتر می‌شوند.
    _list = await DB.rawQuery(
      'SELECT s.*, c.name customer_name, '
      '(SELECT COUNT(*) FROM sale_returns sr WHERE sr.sale_id = s.id) AS returns_count, '
      '(SELECT COALESCE(SUM(sri.quantity),0) FROM sale_returns sr JOIN sale_return_items sri ON sri.sale_return_id = sr.id WHERE sr.sale_id = s.id) AS returned_qty, '
      '(SELECT COALESCE(SUM(si.quantity),0) FROM sale_items si WHERE si.sale_id = s.id) AS total_qty '
      'FROM sales s LEFT JOIN customers c ON c.id = s.customer_id '
      'WHERE s.is_archived = 0 ORDER BY s.id DESC LIMIT 200');
    if (mounted) setState(() {});
  }
  // v74fix باه ۵: لیست فاکتورهای بایگانی‌شده (برای تب بایگانی).
  List<Map<String, dynamic>> _archivedList = [];
  Future<void> _loadArchived() async {
    _archivedList = await DB.rawQuery(
      'SELECT s.*, c.name customer_name, '
      '(SELECT COUNT(*) FROM sale_returns sr WHERE sr.sale_id = s.id) AS returns_count, '
      '(SELECT COALESCE(SUM(sri.quantity),0) FROM sale_returns sr JOIN sale_return_items sri ON sri.sale_return_id = sr.id WHERE sr.sale_id = s.id) AS returned_qty, '
      '(SELECT COALESCE(SUM(si.quantity),0) FROM sale_items si WHERE si.sale_id = s.id) AS total_qty '
      'FROM sales s LEFT JOIN customers c ON c.id = s.customer_id '
      'WHERE s.is_archived = 1 ORDER BY s.id DESC LIMIT 200');
    if (mounted) setState(() {});
  }
  @override Widget build(BuildContext context) {
    return Scaffold(
      body: _list.isEmpty
        ? EmptyState(message: 'هنوز فاکتوری ثبت نشده', actionLabel: 'افزودن', onAction: () => _edit(context))
        : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 12, 12, 80), itemCount: _list.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final sl = _list[i];
              // نوع فاکتور: رسمی در صورت official، در غیر این صورت دستی
              final isOfficial = sl['invoice_type'] == 'official';
              // v48fix2: آیا این فاکتور برگشت خورده؟
              final returnsCount = (sl['returns_count'] as num?)?.toInt() ?? 0;
              final returnedQty = (sl['returned_qty'] as num?)?.toDouble() ?? 0;
              final hasReturn = returnsCount > 0;
              final paid = (sl['paid'] as num?)?.toDouble() ?? 0;
              final total = (sl['total'] as num?)?.toDouble() ?? 0;
              final method = sl['payment_method'] as String?;
              // v56: محاسبه پرداختی و باقی‌مانده برای نمایش در کارت
              // اگر روش چک است: پرداختی = مبلغ چک (paid)، باقی‌مانده = 0 (چک جایگزین نقد)
              //   - ولی چک وصول‌نشده هنوز بدهی است، پس در واقعیت باقی‌مانده = total - 0 = total
              //   - برای نمایش کارت: «چک» به‌عنوان پرداختی نمایش داده می‌شود، باقی‌مانده = total - paid
              final double effectivePaid = paid;
              final double remaining = (total - effectivePaid).clamp(0.0, double.infinity);
              final bool isCheque = method == 'cheque';
              final String paidLabel = isCheque ? 'چک' : 'پرداختی';
              final String statusLabel = hasReturn
                ? 'برگشتی'
                : (remaining <= 0.01 ? 'تسویه' : 'باقی');
              final statusColor = hasReturn ? AppColors.moduleColors['returns']! : AppColors.moduleColors['sales']!;
              // v48fix3: آیا فاکتور کامل برگشت خورده؟ (جمع برگشتی >= جمع فاکتور)
              final totalQty = (sl['total_qty'] as num?)?.toDouble() ?? 0;
              final fullyReturned = totalQty > 0 && returnedQty >= totalQty;
              return TileCard(
                leading: CircleAvatar(backgroundColor: AppColors.moduleColors['sales']!.withOpacity(0.12), child: Icon(isOfficial ? Icons.verified_rounded : Icons.receipt_long_rounded, color: AppColors.moduleColors['sales'])),
                title: 'فاکتور ${sl['code']}',
                // v56: subtitle شامل پرداختی و باقی‌مانده نیز
                subtitle: '${sl['customer_name'] ?? ' '} • ${H.toJalali(sl['date'] as String?)} • ${H.money(total)}'
                  '  •  $paidLabel: ${H.money(effectivePaid)}'
                  '${remaining > 0.01 ? "  •  باقی: ${H.money(remaining)}" : ""}'
                  '${hasReturn ? "  •  برگشت: ${H.num(returnedQty)}" : ""}',
                trailing: statusLabel, accent: statusColor,
                // v74fix باه ۳: فاکتور تسویه‌شده با فرم اصلاحیه (نه ویرایش اصلی).
                onTap: () => (remaining <= 0.01 && !hasReturn)
                    ? _saleCorrection(context, sl)
                    : _edit(context, row: sl),
                actions: [
                  IconButton(icon: const Icon(Icons.print_rounded, color: AppColors.info), tooltip: 'چاپ فاکتور', onPressed: () {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => InvoicePreviewPage(saleId: sl['id'] as int)));
                  }),
                  // v74fix باه ۲: فاکتور فروش تسویه‌شده قابل برگشت نیست (ابتدا باید اصلاحیه بزنید)
                  // منطق: اگر remaining ≤ 0.01 (تسویه) یا fullyReturned → دکمه غیرفعال
                  IconButton(icon: Icon(Icons.undo_rounded,
                      color: (fullyReturned || remaining <= 0.01) ? AppColors.info.withOpacity(0.4) : AppColors.moduleColors['returns']),
                    tooltip: fullyReturned
                        ? 'کامل برگشت خورده'
                        : (remaining <= 0.01 ? 'تسویه‌شده — ابتدا اصلاحیه بزنید' : 'برگشت از فروش'),
                    onPressed: (fullyReturned || remaining <= 0.01)
                        ? null
                        : () => _saleReturn(context, sl)),
                  // v48fix3: حذف فاکتور فقط وقتی ممکن است که فاکتور برگشت خورده باشد (قبلاً درخواست کاربر)
                  IconButton(icon: Icon(Icons.delete_outline, color: hasReturn ? AppColors.danger : AppColors.danger.withOpacity(0.35)),
                    tooltip: hasReturn ? 'حذف فاکتور (برگشت‌خورده)' : 'حذف فقط پس از برگشت از فروش',
                    onPressed: hasReturn ? () async {
                      if (await ConfirmDialog.show(context, message: 'این فاکتور $returnsCount برگشت فروش دارد. با حذف، برگشت‌ها هم حذف و موجودی/مانده مشتری اصلاح می‌شود. ادامه؟') == true) {
                        await context.read<Store>().deleteSale(sl['id'] as int);
                        await _load(); if (context.mounted) showSuccess(context, 'حذف شد و موجودی برگشت');
                      }
                    } : () => showError(context, 'ابتدا باید از این فاکتور «برگشت از فروش» بزنید، سپس می‌توانید حذف کنید.')),
                  // v74fix باه ۵: دکمه بایگانی (فقط برای فاکتورهای تسویه‌شده یا کامل‌برگشتی)
                  IconButton(
                    icon: Icon(Icons.archive_outlined,
                      color: (remaining <= 0.01 || fullyReturned) ? AppColors.info : AppColors.info.withOpacity(0.35)),
                    tooltip: (remaining <= 0.01 || fullyReturned) ? 'بایگانی فاکتور' : 'بایگانی فقط برای فاکتور تسویه‌شده',
                    onPressed: (remaining <= 0.01 || fullyReturned) ? () async {
                      try {
                        await context.read<Store>().archiveSale(sl['id'] as int);
                        await _load(); if (context.mounted) showSuccess(context, 'فاکتور به بایگانی منتقل شد');
                      } catch (e) {
                        if (context.mounted) showError(context, e.toString().replaceFirst('Exception: ', ''));
                      }
                    } : () => showError(context, 'ابتدا فاکتور را تسویه کنید سپس بایگانی کنید')),
                ],
              );
            }),
      floatingActionButton: LabeledFAB(label: 'فاکتور جدید', icon: Icons.add, onPressed: () => _edit(context)),
    );
  }
  // v61: دیالوگ مدیریت نام بانک‌ها (افزودن/ویرایش/حذف)
  Future<void> _showBankManager(BuildContext context, Store s, List<String> currentList) async {
    final controller = TextEditingController();
    final result = await showDialog<List<String>>(
      context: context,
      builder: (c) => _BankManagerDialog(initial: List<String>.from(currentList)),
    );
    if (result != null) {
      // ذخیره در settings
      await s.saveSetting('bank_names', result.join('|'));
    }
  }
  // v74fix باه ۳: فرم اصلاحیه فاکتور فروش (فقط برای فاکتورهای تسویه‌شده).
  // این فرم فقط یادداشت، تخفیف، و تاریخ را اجازه ویرایش می‌کند (نه اقلام، نه مبلغ).
  // کاربر می‌تواند اشتباهات جزئی (یادداشت، تخفیف) را بدون باز کردن فرم اصلی اصلاح کند.
  Future<void> _saleCorrection(BuildContext context, Map<String, dynamic> sl) async {
    final notes = TextEditingController(text: sl['notes'] as String? ?? '');
    final discount = TextEditingController(text: (sl['discount'] as num?)?.toDouble().toStringAsFixed(0));
    final date = TextEditingController(text: sl['date'] as String? ?? H.today());
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text('اصلاحیه فاکتور ${sl['code']}'),
      content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        // کادر خلاصه فاکتور (read-only)
        Container(padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: AppColors.moduleColors['sales']!.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['sales']!.withOpacity(0.25))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.lock_outline, size: 16, color: AppColors.warning),
              const SizedBox(width: 6),
              Expanded(child: Text('فاکتور تسویه‌شده — فقط اصلاح جزئی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.warning))),
            ]),
            const SizedBox(height: 8),
            _correctionRow('مشتری', sl['customer_name'] as String? ?? '-'),
            _correctionRow('مبلغ کل', H.money((sl['total'] as num?)?.toDouble() ?? 0)),
            _correctionRow('پرداختی', H.money((sl['paid'] as num?)?.toDouble() ?? 0), color: AppColors.success),
          ])),
        fieldCell(JalaliDatePicker(initialDate: date.text, label: 'تاریخ فاکتور', onChanged: (v) => date.text = v)),
        const SizedBox(height: 8),
        formField('تخفیف (ت)', discount, kb: TextInputType.number),
        formField('یادداشت', notes, maxLines: 2),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
        ElevatedButton.icon(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final disc = H.parseDouble(discount.text) ?? 0;
          await DB.update('sales', {
            'notes': notes.text.isEmpty ? null : notes.text,
            'discount': disc,
            'date': date.text,
            'updated_at': DateTime.now().toIso8601String(),
          }, 'id = ?', [sl['id']]);
          if (ctx.mounted) Navigator.pop(ctx, true);
        }, icon: const Icon(Icons.save), label: const Text('ثبت اصلاحیه')),
      ],
    )));
    if (ok == true) {
      await _load();
      if (context.mounted) showSuccess(context, 'اصلاحیه ثبت شد');
    }
  }
  // v74fix باه ۳: helper برای نمایش سطر در کادر خلاصه اصلاحیه.
  Widget _correctionRow(String label, dynamic value, {Color? color, bool bold = false}) {
    return Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
        Text(value is String ? value : H.money(value), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: bold ? FontWeight.w700 : FontWeight.w600, color: color)),
      ],
    ));
  }
  Future<void> _edit(BuildContext context, {Map<String, dynamic>? row, int? prefillMaterialId, double? prefillQty}) async {
    final s = context.read<Store>();
    final code = TextEditingController(text: row?['code'] as String? ?? await DB.nextCode('sales', 'S'));
    int? customerId = row?['customer_id'] as int?;
    final date = TextEditingController(text: row?['date'] as String? ?? H.today());
    final discount = TextEditingController(text: (row?['discount'] as num?)?.toStringAsFixed(0) ?? '0');
    final paid = TextEditingController(text: (row?['paid'] as num?)?.toStringAsFixed(0) ?? '0');
    final notes = TextEditingController(text: row?['notes'] as String? ?? '');
    String? method = row?['payment_method'] as String?;
    String invoiceType = row?['invoice_type'] as String? ?? s.defaultInvoiceType;
    // v61: لیست بانک‌ها از Store (قابل افزودن/ویرایش/حذف در تنظیمات) — به‌جای const hardcoded
    final bankList = s.bankNames;
    final cheques = <Map<String, TextEditingController>>[];
    // در ویرایش، چک‌های قبلی را از جدول cheques بارگذاری کن
    if (row != null) {
      for (final c in await DB.query('cheques', where: 'sale_id = ?', whereArgs: [row['id']])) {
        cheques.add({
          'no': TextEditingController(text: c['cheque_no'] as String? ?? ''),
          'bank': TextEditingController(text: c['bank'] as String? ?? ''),
          'amount': TextEditingController(text: (c['amount'] as num?)?.toDouble().toStringAsFixed(0) ?? '0'),
          'date': TextEditingController(text: c['due_date'] as String? ?? H.today()),
          'notes': TextEditingController(text: c['notes'] as String? ?? ''),
        });
      }
    }
    // اگر لیست خالی است و حالت جدید، یک چک پیش‌فرض اضافه کن
    if (cheques.isEmpty) {
      cheques.add({
        'no': TextEditingController(),
        'bank': TextEditingController(),
        'amount': TextEditingController(text: '0'),
        'date': TextEditingController(text: H.today()),
        'notes': TextEditingController(),
      });
    }
    // v48fix6: حساب/صندوق برای دریافتی فاکتور (نقد/کارتی/انتقال)
    int? saleAccountId = s.accounts.isNotEmpty ? s.accounts.first['id'] as int : null;
    List<Map<String, dynamic>> items = row == null ? [] : await DB.query('sale_items', where: 'sale_id = ?', whereArgs: [row['id']]);
    // v61: اگر prefillMaterialId داده شده (از دکمه خروج انبار)، یک قلم با ماده و مقدار آماده اضافه کن
    if (row == null && prefillMaterialId != null) {
      final mat = s.materialById(prefillMaterialId);
      if (mat != null) {
        items.add({
          'material_id': mat.id,
          'recipe_id': null,
          'description': mat.name,
          'quantity': prefillQty ?? 1.0,
          'unit_id': mat.unitId,
          'unit_price': mat.sellPrice,
          'cost_price': mat.cost,
          'tax': 0,
        });
      }
    }
    // ---- سایر هزینه‌های فاکتور (عنوان + مبلغ، تعریف‌شده توسط کاربر) ----
    final charges = <Map<String, TextEditingController>>[];
    if (row != null) {
      for (final c in await DB.query('sale_charges', where: 'sale_id = ?', whereArgs: [row['id']])) {
        charges.add({'title': TextEditingController(text: c['title'] as String? ?? ''), 'amount': TextEditingController(text: (c['amount'] as num?)?.toDouble().toStringAsFixed(0) ?? '0')});
      }
    }
    double chargesTotal() => charges.fold<double>(0, (sum, c) => sum + (H.parseDouble(c['amount']!.text) ?? 0));
    double subtotal() => items.fold<double>(0, (s, it) => s + ((it['quantity'] as num) * (it['unit_price'] as num)).toDouble());
    double totalCost() => items.fold<double>(0, (s, it) => s + ((it['quantity'] as num) * (it['cost_price'] as num? ?? 0)).toDouble());
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(row == null ? 'فاکتور فروش' : 'ویرایش فاکتور'),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        // v60fix: برچسب بخش «مشخصات فاکتور» برای تمیزتر شدن فرم
        SectionTitle(title: 'مشخصات فاکتور'),
        formRow([formField('کد', code), fieldCell(DropdownButtonFormField<int>(value: customerId, decoration: const InputDecoration(labelText: 'مشتری'), items: s.customers.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(), onChanged: (v) => ss(() => customerId = v)))]),
        formRow([
          fieldCell(DropdownButtonFormField<String>(value: invoiceType, decoration: const InputDecoration(labelText: 'نوع فاکتور'), items: const [
            DropdownMenuItem(value: 'simple', child: Text('دستی ساده')), DropdownMenuItem(value: 'official', child: Text('رسمی')),
          ], onChanged: (v) => ss(() => invoiceType = v ?? 'simple'))),
          dateField('تاریخ', date),
        ]),
        const SizedBox(height: 16),
        SectionTitle(title: 'اقلام فاکتور (${H.num(items.length)})', action: AddCircleButton(tooltip: 'افزودن قلم', color: AppColors.success, onPressed: () async {
          final it = await _addItem(context, s, invoiceType);
          if (it != null) { ss(() => items.add(it)); }
        })),
        if (items.isEmpty)
          Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.08), borderRadius: BorderRadius.circular(8)), child: const Center(child: Text('هنوز قلمی اضافه نشده. روی «افزودن قلم» بزنید.', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Color(0xFF8B7E6A))))),
        // ---- اقلام با رنگ متفاوت (متناوب) ----
        ...items.asMap().entries.map((e) {
          final it = e.value;
          final cp = (it['cost_price'] as num? ?? 0);
          final name = it['description'] as String? ?? s.recipeById(it['recipe_id'] as int?)?.name ?? s.materialById(it['material_id'] as int?)?.name ?? 'قلم ${e.key + 1}';
          final sub = '${H.qty(it['quantity'], s.unitName(it['unit_id'] as int?))} × ${H.money(it['unit_price'])}${cp > 0 ? " | تمام‌شده: ${H.money(cp)}" : ""}';
          final rowColor = e.key.isEven ? const Color(0xFFFDF6EC) : const Color(0xFFEFF6FB);
          final accent = e.key.isEven ? AppColors.moduleColors['sales']! : AppColors.info;
          return Container(margin: const EdgeInsets.only(bottom: 6), decoration: BoxDecoration(color: rowColor, borderRadius: BorderRadius.circular(10), border: Border(right: BorderSide(color: accent, width: 3))),
            child: ListTile(
              leading: CircleAvatar(backgroundColor: accent.withOpacity(0.15), child: Text('${e.key + 1}', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700, color: accent))),
              title: Text(name, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)),
              subtitle: Text(sub, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(H.money((it['quantity'] as num) * (it['unit_price'] as num)), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: accent)),
                IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger, size: 20), onPressed: () => ss(() => items.removeAt(e.key))),
              ]),
            ));
        }),
        if (items.isNotEmpty) Container(margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: AppColors.primary.withOpacity(0.08), borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.primary.withOpacity(0.2))), child: Column(children: [
          Row(children: [const Spacer(), Text('مجموع: ${H.money(subtotal())}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))]),
          if (totalCost() > 0) ...[
            Row(children: [const Spacer(), Text('قیمت تمام‌شده: ${H.money(totalCost())}', style: const TextStyle(fontSize: 12, color: AppColors.danger))]),
            Row(children: [const Spacer(), Text('سود: ${H.money(subtotal() - totalCost())}', style: const TextStyle(fontSize: 12, color: AppColors.success, fontWeight: FontWeight.w700))]),
          ],
        ])),
        const SizedBox(height: 16),
        // ---- سایر هزینه‌های فاکتور ----
        SectionTitle(title: 'سایر هزینه‌ها (${H.num(charges.length)})', action: AddCircleButton(tooltip: 'افزودن هزینه', color: AppColors.secondary, onPressed: () => ss(() => charges.add({'title': TextEditingController(), 'amount': TextEditingController(text: '0')})))),
        ...charges.asMap().entries.map((e) {
          final c = e.value;
          // v48fix: هر ردیف هزینه با margin پایینی تا به ردیف بعدی نچسبد
          return Container(margin: const EdgeInsets.only(bottom: 8), child: Card(child: Row(children: [
            Expanded(flex: 3, child: TextFormField(controller: c['title'], decoration: const InputDecoration(isDense: true, labelText: 'عنوان هزینه'), onChanged: (_) => ss(() {}))),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: TextFormField(controller: c['amount'], keyboardType: TextInputType.number, decoration: const InputDecoration(isDense: true, labelText: 'مبلغ'), onChanged: (_) => ss(() {}))),
            IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () => ss(() => charges.removeAt(e.key))),
          ])));
        }),
        if (charges.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2, bottom: 4), child: Row(children: [const Spacer(), Text('جمع سایر هزینه‌ها: ${H.money(chargesTotal())}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.secondary))])),
        // ---- v60fix: بخش پایانی فاکتور (روش پرداخت + چک + تخفیف + پیش‌پرداخت + خلاصه + یادداشت) ----
        // v60fix: روش پرداخت به پایین منتقل شد (کنار پیش‌پرداخت) — فاکتور تمیزتر شد.
        // ترتیب: تخفیف → روش پرداخت → پیش‌پرداخت → (چک‌ها اگر چک) → حساب دریافتی → خلاصه زنده → یادداشت.
        Container(margin: const EdgeInsets.only(top: 8, bottom: 4), padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.primary.withOpacity(0.04), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.primary.withOpacity(0.22))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const Icon(Icons.receipt_long_rounded, size: 16, color: AppColors.primary),
              const SizedBox(width: 6),
              const Text('خلاصه فاکتور و پرداخت', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary)),
            ]),
            const SizedBox(height: 10),
            // ردیف اول: تخفیف + پرداختی
            formRow([
              formField('تخفیف', discount, kb: TextInputType.number, onChanged: (_) => ss(() {})),
              formField('پرداختی', paid, kb: TextInputType.number, onChanged: (_) {
                // v61: خودکار آوردن باقی فاکتور در مبلغ چک اول (اگر فقط یک چک یا همه چک‌ها 0 هستند)
                ss(() {
                  if (method == 'cheque' && cheques.isNotEmpty) {
                    final sub = items.fold<double>(0, (sum, it) => sum + ((it['quantity'] as num) * (it['unit_price'] as num)).toDouble());
                    final disc = H.parseDouble(discount.text) ?? 0;
                    final extra = charges.fold<double>(0, (sum, c) => sum + (H.parseDouble(c['amount']!.text) ?? 0));
                    final paidAmt = H.parseDouble(paid.text) ?? 0;
                    // v61: باقی فاکتور = جمع اقلام - تخفیف + مالیات(approx) + سایر هزینه‌ها - پیش‌پرداخت
                    // مالیات تقریبی برای نمایش زنده (محاسبه دقیق در ذخیره)
                    double tax = 0;
                    if (s.vatEnabled && invoiceType == 'official') {
                      final taxRatePct = s.storeInfo?.taxRate ?? 0.09;
                      final subAfterDisc = (sub - disc) > 0 ? (sub - disc) : 0.0;
                      final ratio = sub > 0 ? subAfterDisc / sub : 1.0;
                      for (final it in items) {
                        final lineTax = (it['tax'] as num?)?.toDouble() ?? 0;
                        if (lineTax > 0) { tax += lineTax * ratio; }
                        else { final lineSub = (it['quantity'] as num) * (it['unit_price'] as num); tax += lineSub * ratio * taxRatePct; }
                      }
                    }
                    final grand = sub - disc + tax + extra;
                    final remaining = (grand - paidAmt).clamp(0.0, double.infinity);
                    // فقط چک اول را خودکار پر کن اگر مبلغش 0 است (تا چک‌های دستی کاربر را به هم نزنیم)
                    // یا اگر فقط یک چک وجود دارد
                    if (cheques.length == 1) {
                      cheques[0]['amount']!.text = remaining.toStringAsFixed(0);
                    } else if (cheques.length > 1) {
                      // اگر همه چک‌ها 0 هستند، اولی را پر کن
                      final allZero = cheques.every((c) => (H.parseDouble(c['amount']!.text) ?? 0) <= 0);
                      if (allZero) cheques[0]['amount']!.text = remaining.toStringAsFixed(0);
                    }
                  }
                });
              }),
            ]),
            const SizedBox(height: 6),
            // v60fix: روش پرداخت — به پایین منتقل شد (کنار پیش‌پرداخت)
            DropdownButtonFormField<String>(
              value: method,
              decoration: const InputDecoration(labelText: 'روش پرداخت', helperText: 'نحوه دریافت مبلغ فاکتور'),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('نقد')),
                DropdownMenuItem(value: 'card', child: Text('کارتی')),
                DropdownMenuItem(value: 'credit', child: Text('نسیه')),
                DropdownMenuItem(value: 'transfer', child: Text('انتقال')),
                DropdownMenuItem(value: 'cheque', child: Text('چک')),
              ],
              onChanged: (v) {
                ss(() => method = v);
                // v61: وقتی روش «چک» انتخاب می‌شود، مبلغ چک اول خودکار = باقی فاکتور
                if (v == 'cheque' && cheques.isNotEmpty) {
                  final sub = items.fold<double>(0, (sum, it) => sum + ((it['quantity'] as num) * (it['unit_price'] as num)).toDouble());
                  final disc = H.parseDouble(discount.text) ?? 0;
                  final extra = charges.fold<double>(0, (sum, c) => sum + (H.parseDouble(c['amount']!.text) ?? 0));
                  final paidAmt = H.parseDouble(paid.text) ?? 0;
                  double tax = 0;
                  if (s.vatEnabled && invoiceType == 'official') {
                    final taxRatePct = s.storeInfo?.taxRate ?? 0.09;
                    final subAfterDisc = (sub - disc) > 0 ? (sub - disc) : 0.0;
                    final ratio = sub > 0 ? subAfterDisc / sub : 1.0;
                    for (final it in items) {
                      final lineTax = (it['tax'] as num?)?.toDouble() ?? 0;
                      if (lineTax > 0) { tax += lineTax * ratio; }
                      else { final lineSub = (it['quantity'] as num) * (it['unit_price'] as num); tax += lineSub * ratio * taxRatePct; }
                    }
                  }
                  final grand = sub - disc + tax + extra;
                  final remaining = (grand - paidAmt).clamp(0.0, double.infinity);
                  cheques[0]['amount']!.text = remaining.toStringAsFixed(0);
                }
              },
            ),
            // v48fix6/v61/v62: انتخاب حساب/صندوق برای دریافتی (نقد/کارتی/انتقال/نسیه با پیش‌پرداخت)
            // v62: در روش «چک» هم اگر کاربر پیش‌پرداخت نقدی داده، حساب را نشان بده
            // تا prepaid نقدی در حساب ثبت شود (مشکل قبلی: prepaid نقدی در روش چک گم می‌شد).
            if (method != null && s.accounts.isNotEmpty && (method != 'cheque' || (H.parseDouble(paid.text) ?? 0) > 0)) Padding(
              padding: const EdgeInsets.only(top: 6),
              child: DropdownButtonFormField<int>(
                value: saleAccountId,
                decoration: InputDecoration(
                  labelText: 'حساب/صندوق دریافتی',
                  helperText: method == 'credit'
                    ? 'برای ثبت پیش‌پرداخت (در صورت وجود)'
                    : (method == 'cheque' ? 'حساب پیش‌پرداخت نقدی (چک جداگانه در کادر پایین)' : null),
                ),
                items: s.accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['name']} (${H.money((a['balance'] as num?)?.toDouble() ?? 0)})', style: const TextStyle(fontFamily: 'Vazirmatn')))).toList(),
                onChanged: (v) => ss(() => saleAccountId = v),
              ),
            ),
            // v58fix: کادر چک‌ها (چند چک، هر کدام با شماره/بانک/مبلغ/سررسید) + افزودن/حذف
            if (method == 'cheque') Container(margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.06), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.warning.withOpacity(0.25))),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  const Icon(Icons.account_balance_wallet_rounded, size: 16, color: AppColors.warning),
                  const SizedBox(width: 6),
                  Expanded(child: Text('چک‌های دریافتی (${cheques.length})', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.warning))),
                  // v61: دکمه مدیریت نام بانک‌ها
                  IconButton(
                    icon: const Icon(Icons.manage_accounts_rounded, size: 18, color: AppColors.warning),
                    tooltip: 'مدیریت نام بانک‌ها',
                    onPressed: () async {
                      await _showBankManager(context, s, bankList);
                      ss(() {}); // refresh برای آپدیت dropdown
                    },
                  ),
                  AddCircleButton(tooltip: 'افزودن چک', color: AppColors.warning, onPressed: () => ss(() => cheques.add({
                    'no': TextEditingController(), 'bank': TextEditingController(),
                    'amount': TextEditingController(text: '0'), 'date': TextEditingController(text: H.today()), 'notes': TextEditingController(),
                  }))),
                ]),
                const SizedBox(height: 8),
                ...cheques.asMap().entries.map((e) {
                  final ch = e.value;
                  return Container(margin: const EdgeInsets.only(bottom: 6), padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(6), border: Border.all(color: Colors.grey.shade300)),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Row(children: [
                        Text('چک ${e.key + 1}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700)),
                        const Spacer(),
                        IconButton(icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.danger), tooltip: 'حذف چک',
                          onPressed: cheques.length > 1 ? () => ss(() => cheques.removeAt(e.key)) : null),
                      ]),
                      formRow([formField('شماره چک', ch['no']!)]),
                      // v58fix: بانک به‌صورت dropdown + امکان تایپ دستی (Autofill)
                      Padding(padding: const EdgeInsets.only(top: 4), child: DropdownButtonFormField<String>(
                        value: bankList.contains((ch['bank']!.text)) ? ch['bank']!.text : null,
                        decoration: const InputDecoration(labelText: 'بانک', isDense: true),
                        items: [const DropdownMenuItem(value: '', child: Text('— انتخاب —')), ...bankList.map((b) => DropdownMenuItem(value: b, child: Text(b)))],
                        onChanged: (v) => ss(() => ch['bank']!.text = v ?? ''),
                      )),
                      Padding(padding: const EdgeInsets.only(top: 4), child: formField('نام بانک (دستی)', ch['bank']!)),
                      formRow([formField('مبلغ', ch['amount']!, kb: TextInputType.number)]),
                      formRow([dateField('تاریخ سررسید', ch['date']!), formField('توضیحات', ch['notes']!)]),
                    ]),
                  );
                }),
                // جمع چک‌ها
                Builder(builder: (_) {
                  final cheqTotal = cheques.fold<double>(0, (sum, c) => sum + (H.parseDouble(c['amount']!.text) ?? 0));
                  return Padding(padding: const EdgeInsets.only(top: 2), child: Row(children: [
                    const Spacer(),
                    Text('جمع چک‌ها: ${H.money(cheqTotal)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.warning)),
                  ]));
                }),
              ]),
            ),
            // v56: پنل زنده نمایش مبلغ فاکتور، پیش‌پرداخت/چک، و باقی‌مانده
            Builder(builder: (ctx) {
              final isDark = Theme.of(ctx).brightness == Brightness.dark;
              final sub = subtotal();
              final disc = H.parseDouble(discount.text) ?? 0;
              final extra = chargesTotal();
              // مالیات (تقریبی — برای نمایش زنده)
              final double taxRatePct = s.storeInfo?.taxRate ?? 0.09;
              double tax = 0;
              if (s.vatEnabled && invoiceType == 'official') {
                final double subAfterDisc = (sub - disc) > 0 ? (sub - disc) : 0;
                final double ratio = sub > 0 ? subAfterDisc / sub : 1.0;
                for (final it in items) {
                  final lineTax = (it['tax'] as num?)?.toDouble() ?? 0;
                  if (lineTax > 0) {
                    tax += lineTax * ratio;
                  } else {
                    final lineSub = (it['quantity'] as num).toDouble() * (it['unit_price'] as num).toDouble();
                    tax += lineSub * ratio * taxRatePct;
                  }
                }
              }
              final grand = sub - disc + tax + extra;
              final enteredPaid = H.parseDouble(paid.text) ?? 0;
              // v56: اگر روش چک است و پیش‌پرداخت صفر یا کمتر از کل است، مبلغ چک = کل فاکتور
              final bool isChequeFull = (method == 'cheque' && enteredPaid <= 0);
              final double chequeAmount = isChequeFull ? grand : 0;
              final double effectivePaid = isChequeFull ? 0 : enteredPaid;
              // v64: چک‌های pending نباید به‌عنوان «تسویه» حساب شوند. چک هنوز نقد نشده،
              // پس remaining واقعی = grand - نقدی (effectivePaid). چک pending به‌عنوان
              // «در جریان» جدا نمایش داده می‌شود و remaining را صفر نمی‌کند.
              // این یعنی در ویرایش فاکتور، تیک «تسویه» فقط وقتی می‌خورد که نقدی کل فاکتور را
              // پوشش داده باشد، نه چک pending.
              final double remainingReal = (grand - effectivePaid).clamp(0.0, double.infinity);
              // برای نمایش remaining قدیمی (که شامل چک بود) نگه می‌داریم برای سازگاری
              final double remaining = remainingReal;
              // v56: تابع محلی برای ردیف خلاصه
              Widget summaryRow(String label, String value, {Color? color, bool bold = false}) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11,
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                      color: color ?? (isDark ? const Color(0xFFB0A89B) : const Color(0xFF6B5D4F)))),
                    Text(value, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12,
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w600, color: color ?? (isDark ? Colors.white : Colors.black87))),
                  ]),
                );
              }
              return Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: (isDark ? const Color(0xFF2A211A) : Colors.white).withOpacity(0.5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.primary.withOpacity(0.15)),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  summaryRow('مبلغ فاکتور', H.money(grand)),
                  if (effectivePaid > 0)
                    summaryRow('پیش‌پرداخت', H.money(effectivePaid), color: AppColors.success),
                  if (chequeAmount > 0)
                    summaryRow('چک (در جریان)', H.money(chequeAmount), color: AppColors.warning),
                  if (remaining > 0)
                    summaryRow('باقی‌مانده', H.money(remaining), color: AppColors.danger, bold: true),
                  if (remaining <= 0 && grand > 0)
                    summaryRow('تسویه (نقدی)', '✓', color: AppColors.success, bold: true),
                  // v64: اگر چک در جریان هست ولی نقدی کافی نیست، توضیح اضافه کن
                  if (chequeAmount > 0 && remaining > 0)
                    Padding(padding: const EdgeInsets.only(top: 4),
                      child: Text('چک نقد‌نشده در «تسویه» حساب نمی‌شود تا وصل شود.',
                        style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: AppColors.warning.withOpacity(0.9)))),
                  // v74fix باه I: کادر مقایسه — مجموع پرداختی + چک + باقی‌مانده باید = مبلغ فاکتور باشد.
                  const Divider(height: 12),
                  summaryRow('مجموع (پرداختی + چک + باقی)', H.money(effectivePaid + chequeAmount + remaining),
                    color: AppColors.primary, bold: true),
                  // هشدار اعتبارسنجی: پرداختی + چک نباید از فاکتور بیشتر باشد
                  if ((effectivePaid + chequeAmount) > grand + 0.5) ...[
                    const SizedBox(height: 4),
                    Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: AppColors.danger.withOpacity(0.1), borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.danger.withOpacity(0.4))),
                      child: Row(children: [
                        Icon(Icons.error_outline, size: 14, color: AppColors.danger),
                        const SizedBox(width: 4),
                        Expanded(child: Text('پرداختی + چک (${H.money(effectivePaid + chequeAmount)}) بیشتر از فاکتور (${H.money(grand)}) است!',
                          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: AppColors.danger, fontWeight: FontWeight.w700))),
                      ])),
                  ],
                ]),
              );
            }),
          ]),
        ),
        // v60fix: یادداشت به‌عنوان بخش جداگانه (بیرون از کادر پرداخت) — تمیزتر
        const SizedBox(height: 10),
        SectionTitle(title: 'یادداشت'),
        formField('یادداشت (اختیاری)', notes, maxLines: 2),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (items.isEmpty) { showError(context, 'حداقل یک قلم اضافه کنید'); return; }
          // v74fix باه I: اعتبارسنجی — پرداختی + چک نباید از مبلغ فاکتور بیشتر باشد.
          {
            final sub = items.fold<double>(0, (s, it) => s + ((it['quantity'] as num).toDouble() * (it['unit_price'] as num).toDouble()));
            final disc = H.parseDouble(discount.text) ?? 0;
            final extra = charges.fold<double>(0, (s, c) => s + ((H.parseDouble(c['amount']!.text) ?? 0)));
            final g = (sub - disc + extra).clamp(0.0, double.infinity);
            final enteredP = H.parseDouble(paid.text) ?? 0;
            final chqTotal = (method == 'cheque') ? cheques.fold<double>(0, (s, c) => s + ((H.parseDouble(c['amount']!.text) ?? 0))): 0.0;
            final cashPre = (method == 'cheque') ? enteredP : 0.0;
            if ((cashPre + chqTotal) > g + 0.5) {
              showError(context, 'پرداختی + چک (${H.money(cashPre + chqTotal)}) بیشتر از مبلغ فاکتور (${H.money(g)}) است!\nمبلغ پرداختی یا چک را کاهش دهید.');
              return;
            }
          }
          // ---- v34.1: بررسی موجودی اقلام ----
          // ۱) برای کیک‌های تولیدی (type='finished'): بررسی قطعی — حتی اگر «فروش منفی» فعال باشد.
          //    کاربر نمی‌تواند کیکی که تولید نشده را بفروشد.
          // ۲) برای سایر مواد: بررسی فقط در صورت غیرفعال بودن «فروش منفی».
          for (final it in items) {
            final mid = it['material_id'] as int?;
            if (mid == null) continue;
            final mat = s.materialById(mid);
            if (mat == null) continue;
            final need = (it['quantity'] as num).toDouble();
            if (mat.stock < need) {
              if (mat.type == 'finished') {
                // ---- کیک تولیدی: محدودیت قطعی ----
                showError(context, 'کیک «${mat.name}» تولید نشده یا موجودی کافی نیست.\n'
                    'موجود: ${H.num(mat.stock)} • درخواستی: ${H.num(need)}\n'
                    'ابتدا در بخش «تولید» با وضعیت «تکمیل» این کیک را تولید کنید.');
                return;
              } else if (!s.negativeSales) {
                // ---- مواد خام/بسته‌بندی/سایر: محدودیت بر اساس تنظیمات ----
                showError(context, 'موجودی «${mat.name}» کافی نیست (موجود: ${H.num(mat.stock)})');
                return;
              }
            }
          }
          final now = DateTime.now().toIso8601String();
          final sub = subtotal();
          final disc = H.parseDouble(discount.text) ?? 0;
          final extra = chargesTotal();
          // ---- مالیات از تنظیمات + per-item tax (باگ: محاسبه ارزش افزوده غلط بود) ----
          // ۱) اگر «مالیات بر ارزش افزوده» در تنظیمات غیرفعال باشد → هیچ مالیاتی محاسبه نمی‌شود.
          // ۲) فاکتور رسمی: مالیات هر قلم به‌صورت جداگانه محاسبه و جمع می‌شود (per-item tax).
          //    اگر کاربر برای قلمی مالیات تعیین نکرده باشد، با نرخ فروشگاه محاسبه می‌شود.
          // ۳) فاکتور دستی (simple): بدون مالیات.
          // ۴) پایه محاسبه = جمع اقلام - تخفیف (مبنای صحیح ارزش افزوده).
          final double taxRatePct = s.storeInfo?.taxRate ?? 0.09;
          final bool vatEnabled = s.vatEnabled;
          // محاسبه مالیات هر قلم: اگر قلم مالیات ندارد و فاکتور رسمی است، با نرخ فروشگاه محاسبه کن
          double tax = 0;
          if (vatEnabled && invoiceType == 'official') {
            // نسبت تخفیف به کل (تا تخفیف به نسبت بین اقلام تقسیم شود)
            final double subAfterDisc = (sub - disc) > 0 ? (sub - disc) : 0;
            final double ratio = sub > 0 ? subAfterDisc / sub : 1.0;
            for (final it in items) {
              final lineTax = (it['tax'] as num?)?.toDouble() ?? 0;
              if (lineTax > 0) {
                tax += lineTax * ratio;
              } else {
                // اگر کاربر مالیات این قلم را وارد نکرده، با نرخ فروشگاه محاسبه کن
                final lineSub = (it['quantity'] as num).toDouble() * (it['unit_price'] as num).toDouble();
                tax += lineSub * ratio * taxRatePct;
              }
            }
          }
          final grand = sub - disc + tax + extra;
          // v58fix/v62: paidAmt = اگر روش چک، جمع چک‌ها؛ در غیر این صورت مقدار paid
          // (چک چندگانه: هر چک مبلغ خودش دارد، جمع آنها به‌عنوان paidAmt ذخیره می‌شود)
          double chequesTotal() => cheques.fold<double>(0, (sum, c) => sum + (H.parseDouble(c['amount']!.text) ?? 0));
          final paidAmt = method == 'cheque'
            ? chequesTotal()
            : (H.parseDouble(paid.text) ?? 0);
          // v62: prepaid نقدی در روش cheque — اگر کاربر هم چک داده هم پیش‌پرداخت نقدی،
          // prepaid نقدی باید جدا از چک‌ها در حساب/صندوق ثبت شود و از بدهی مشتری کم شود.
          // مشکل قبلی: در روش cheque، paidAmt = chequesTotal() و prepaid نقدی نادیده گرفته می‌شد،
          // نه در accounts وارد می‌شد و نه از بدهی کم می‌گشت.
          final double cashPrepaid = (method == 'cheque')
            ? (H.parseDouble(paid.text) ?? 0)  // در روش cheque، فیلد «پیش‌پرداخت» = نقدی/کارتی
            : 0.0;
          final isEdit = row != null;
          int id = row?['id'] as int? ?? 0;
          // محاسبه کد پرداخت قبل از تراکنش (جلوگیری از deadlock)
          // v62: برای cheque، کد جداگانه برای prepaid نقدی هم لازم است
          final totalPaymentAmount = paidAmt + cashPrepaid;
          final payCode = totalPaymentAmount > 0 ? await DB.nextCode('payments', 'RC') : '';
          // v62: کد پرداخت جداگانه برای prepaid نقدی در روش cheque
          final cashPayCode = (method == 'cheque' && cashPrepaid > 0) ? await DB.nextCode('payments', 'RC') : '';
          // v48fix3/v58fix: کدهای چک‌ها (یکی به ازای هر چک)
          // v74fix باه ۸ب: شماره چک دریافتی = شماره فاکتور فروش برای ردیابی
          final chqCodes = <String>[];
          if (method == 'cheque') {
            final saleCodeVal = code.text;
            for (var i = 0; i < cheques.length; i++) {
              if ((H.parseDouble(cheques[i]['amount']!.text) ?? 0) > 0) {
                // اولین چک: code = sales.code؛ چک‌های بعدی: code-index
                if (chqCodes.isEmpty) {
                  chqCodes.add(saleCodeVal);
                } else {
                  chqCodes.add('$saleCodeVal-${chqCodes.length + 1}');
                }
              }
            }
          }
          try {
            await DB.transaction((db) async {
              // ویرایش: ابتدا مصرف قبلی را برگردان
              if (isEdit) {
                // ---- v48 باگ ۲: حذف برگشت‌های فروش قبلی این فاکتور ----
                // هنگام ویرایش، اقلام تغییر می‌کنند؛ پس برگشت‌های قبلی باید باطل شوند
                // تا لایه‌های stockIn آن‌ها باقی نمانند و موجودی اضافه نشود.
                final oldSaleReturns = await db.query('sale_returns', where: 'sale_id = ?', whereArgs: [id]);
                final oldSaleRow = await db.query('sales', where: 'id = ?', whereArgs: [id]);
                final oldCid = oldSaleRow.isEmpty ? null : oldSaleRow.first['customer_id'] as int?;
                for (final sr in oldSaleReturns) {
                  final srId = sr['id'] as int;
                  final srTotal = (sr['total'] as num?)?.toDouble() ?? 0;
                  await StockService.reverseStockIn(db, 'sale_return', srId);
                  if (oldCid != null && srTotal > 0) {
                    await db.rawUpdate('UPDATE customers SET balance = balance + ? WHERE id = ?', [srTotal, oldCid]);
                  }
                  await db.delete('sale_return_items', where: 'sale_return_id = ?', whereArgs: [srId]);
                  await db.delete('sale_returns', where: 'id = ?', whereArgs: [srId]);
                }
                await StockService.reverseConsumption(db, 'sale', id);
                await db.delete('sale_items', where: 'sale_id = ?', whereArgs: [id]);
                // v48fix7: برگشت چک‌های قبلی این فاکتور (اگر بود) + اصلاح مانده
                final oldCheques = await db.query('cheques', where: 'sale_id = ?', whereArgs: [id]);
                for (final cq in oldCheques) {
                  final cqAmt = (cq['amount'] as num?)?.toDouble() ?? 0;
                  final cqStatus = cq['status'] as String? ?? 'pending';
                  final cqId = cq['id'] as int;
                  // اگر چک وصول‌شده بود، تراکنش حساب برگشت + مانده مشتری برگشت
                  if (cqStatus == 'cleared') {
                    final txnRows = await db.query('account_transactions', where: 'ref_type = ? AND ref_id = ?', whereArgs: ['cheque', cqId]);
                    for (final t in txnRows) {
                      final accId = t['account_id'] as int?;
                      final tType = t['type'] as String? ?? 'in';
                      if (accId != null) {
                        await db.rawUpdate('UPDATE accounts SET balance = balance ${tType == 'in' ? '-' : '+'} ?, updated_at = ? WHERE id = ?',
                          [cqAmt, now, accId]);
                      }
                    }
                    await db.delete('account_transactions', where: 'ref_type = ? AND ref_id = ?', whereArgs: ['cheque', cqId]);
                    if (oldCid != null && cq['party_type'] == 'customer') {
                      await db.rawUpdate('UPDATE customers SET balance = balance + ? WHERE id = ?', [cqAmt, oldCid]);
                    }
                  }
                  await db.delete('cheques', where: 'id = ?', whereArgs: [cqId]);
                }
                // اصلاح مانده مشتری قدیمی
                final oldTotal = (row['total'] as num?)?.toDouble() ?? 0;
                final oldPaid = (row['paid'] as num?)?.toDouble() ?? 0;
                final oldMethod = row['payment_method'] as String?;
                // v62: اگر قبلی چک بود، prepaid نقدی قبلی را از account_transactions برگردان
                // (account_transactions با ref_type='sale' برای prepaid نقدی در روش cheque)
                double oldCashPrepaid = 0;
                if (oldMethod == 'cheque') {
                  final oldCashTxns = await db.query('account_transactions',
                    where: 'ref_type = ? AND ref_id = ?', whereArgs: ['sale', id]);
                  for (final t in oldCashTxns) {
                    final tAccId = t['account_id'] as int?;
                    final tAmt = (t['amount'] as num?)?.toDouble() ?? 0;
                    if (tAccId != null && tAmt > 0) {
                      await db.rawUpdate('UPDATE accounts SET balance = balance - ?, updated_at = ? WHERE id = ?',
                        [tAmt, now, tAccId]);
                      oldCashPrepaid += tAmt;
                    }
                  }
                  await db.delete('account_transactions', where: 'ref_type = ? AND ref_id = ?', whereArgs: ['sale', id]);
                }
                // v48fix7/v62: اگر قبلی چک بود، بدهی = oldTotal - oldCashPrepaid
                // (prepaid نقدی قبلاً از بدهی کم شده بود؛ چک‌ها هنوز pending هستند)
                final oldDebt = oldMethod == 'cheque' ? (oldTotal - oldCashPrepaid) : (oldTotal - oldPaid);
                if (oldCid != null) {
                  await db.rawUpdate('UPDATE customers SET balance = balance - ? WHERE id = ?', [oldDebt, oldCid]);
                }
                // v62: حذف payments قبلی این فاکتور (نقدی + چکی) — بعداً دوباره ثبت می‌شوند
                await db.delete('payments', where: 'ref_type = ? AND ref_id = ?', whereArgs: ['sale', id]);
              }
              // ذخیره فاکتور
              // v66fix: sale.paid فقط شامل «نقدی» (cashPrepaid در روش چک، یا paidAmt در روش‌های دیگر) است.
              // چک‌های pending در paid حساب نمی‌شوند — وقتی نقد شوند (setChequeStatus → cleared)
              // به sale.paid اضافه می‌شوند. این باگ قبلی (دوبار شمردن مبلغ چک) را رفع می‌کند.
              final totalPaidForSale = method == 'cheque' ? cashPrepaid : paidAmt;
              final data = {'code': code.text, 'customer_id': customerId, 'date': date.text, 'total': grand, 'discount': disc,
                'tax': tax, 'paid': totalPaidForSale, 'payment_method': method, 'notes': notes.text,
                'invoice_type': invoiceType, 'created_at': row?['created_at'] as String? ?? now, 'updated_at': now};
              if (isEdit) await db.update('sales', data, where: 'id = ?', whereArgs: [id]);
              else id = await db.insert('sales', data);
              // ذخیره اقلام + خروج مواد از انبار (FIFO)
              for (final it in items) {
                // tax_pct فقط برای نمایش است و در جدول ذخیره نمی‌شود
                final itemMap = {...it, 'sale_id': id}..remove('id')..remove('tax_pct');
                await db.insert('sale_items', itemMap);
                final mid = it['material_id'] as int?;
                if (mid != null) {
                  final need = (it['quantity'] as num).toDouble();
                  // بهای تمام‌شده واقعی از FIFO
                  final realCost = await StockService.stockOut(db, mid, need, it['unit_id'] as int?,
                    refType: 'sale', refId: id, notes: 'فروش ${code.text}', allowNegative: s.negativeSales);
                  // ثبت بهای تمام‌شده واقعی در قلم
                  await db.rawUpdate('UPDATE sale_items SET cost_price = ? WHERE sale_id = ? AND material_id = ?',
                    [realCost > 0 ? realCost / need : (it['cost_price'] as num?)?.toDouble() ?? 0, id, mid]);
                }
              }
              // ---- ذخیره سایر هزینه‌های فاکتور ----
              await db.delete('sale_charges', where: 'sale_id = ?', whereArgs: [id]);
              for (final c in charges) {
                final t = c['title']!.text.trim();
                final amt = H.parseDouble(c['amount']!.text) ?? 0;
                if (t.isNotEmpty && amt != 0) {
                  await db.insert('sale_charges', {'sale_id': id, 'title': t, 'amount': amt});
                }
              }
              // اصلاح مانده مشتری جدید (بدهی = total - paid)
              // v48fix7/v62: برای چک، چون هنوز وصول نشده، چک جایگزین پول نقد نیست؛
              // اما prepaid نقدی (cashPrepaid) که کاربر در فیلد پیش‌پرداخت وارد کرده،
              // همان‌جا از بدهی کم می‌شود (مانند دریافت نقدی).
              // بدهی = total - (cash نقدی برای روش نقد + cashPrepaid برای روش چک)
              if (customerId != null) {
                final debtPaid = method == 'cheque' ? cashPrepaid : paidAmt;
                await db.rawUpdate('UPDATE customers SET balance = balance + ? WHERE id = ?', [grand - debtPaid, customerId]);
              }
              // ثبت پرداخت
              if (paidAmt > 0 && customerId != null) {
                // v58fix: اگر روش چک است، هر چک در جدول cheques ذخیره می‌شود
                String payNotes = 'دریافت فاکتور ${code.text}';
                if (method == 'cheque') {
                  final parts = <String>[];
                  for (final ch in cheques) {
                    final chqNo = ch['no']!.text.trim();
                    final chqBank = ch['bank']!.text.trim();
                    final chqDate = ch['date']!.text.trim();
                    final chqNote = ch['notes']!.text.trim();
                    final chqAmt = H.parseDouble(ch['amount']!.text) ?? 0;
                    if (chqAmt <= 0) continue;
                    if (parts.length < 3) {  // فقط 3 چک اول در notes
                      final p = <String>[];
                      if (chqNo.isNotEmpty) p.add('چک شماره $chqNo');
                      if (chqBank.isNotEmpty) p.add('بانک $chqBank');
                      if (chqDate.isNotEmpty) p.add('سررسید ${H.faDigits(chqDate)}');
                      if (chqNote.isNotEmpty) p.add(chqNote);
                      if (p.isNotEmpty) parts.add(p.join('، '));
                    }
                  }
                  if (parts.isNotEmpty) payNotes = '${payNotes} • ${parts.join(' | ')}';
                  // v58fix: ثبت هر چک در جدول cheques
                  final custName = s.customerById(customerId)?.name ?? 'مشتری';
                  int chqIdx = 0;
                  for (final ch in cheques) {
                    final chqNo = ch['no']!.text.trim();
                    final chqBank = ch['bank']!.text.trim();
                    final chqDate = ch['date']!.text.trim();
                    final chqNote = ch['notes']!.text.trim();
                    final chqAmt = H.parseDouble(ch['amount']!.text) ?? 0;
                    if (chqAmt <= 0) continue;
                    await db.insert('cheques', {
                      'code': chqCodes[chqIdx],
                      'type': 'receipt', 'party_type': 'customer', 'party_id': customerId, 'party_name': custName,
                      'amount': chqAmt, 'cheque_no': chqNo, 'bank': chqBank, 'branch': '',
                      'issue_date': date.text, 'due_date': chqDate,
                      'status': 'pending', 'sale_id': id, 'notes': chqNote, 'image_path': null,
                      'created_at': now,
                    });
                    chqIdx++;
                  }
                }
                await db.insert('payments', {
                  'code': payCode, 'type': 'receipt', 'party_type': 'customer', 'party_id': customerId,
                  'ref_type': 'sale', 'ref_id': id, 'amount': paidAmt, 'method': method,
                  'date': date.text, 'notes': payNotes, 'created_at': now,
                });
                // v48fix6: ثبت تراکنش در حساب/صندوق (برای روش نقد/کارتی/انتقال/نسیه)
                // v61: حتی برای روش «نسیه»، اگر کاربر پیش‌پرداخت داده، به حساب اضافه شود
                if (method != 'cheque' && saleAccountId != null && paidAmt > 0) {
                  await db.insert('account_transactions', {
                    'account_id': saleAccountId, 'type': 'in', 'amount': paidAmt,
                    'date': date.text, 'ref_type': 'sale', 'ref_id': id,
                    'counterparty_type': 'customer', 'counterparty_id': customerId,
                    'counterparty_name': s.customerById(customerId)?.name,
                    'notes': 'دریافت فاکتور ${code.text}', 'created_at': now,
                  });
                  await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?',
                    [paidAmt, now, saleAccountId]);
                }
                // v62: در روش cheque، prepaid نقدی جداگانه در حساب و payments ثبت می‌شود.
                // این نقدی همان‌جا از بدهی کم شده (در گام قبلی) و چک‌ها هنوز pending هستند.
                if (method == 'cheque' && cashPrepaid > 0 && saleAccountId != null) {
                  // ثبت یک ردیف payment جداگانه برای prepaid نقدی (روش = cash)
                  await db.insert('payments', {
                    'code': cashPayCode, 'type': 'receipt', 'party_type': 'customer', 'party_id': customerId,
                    'ref_type': 'sale', 'ref_id': id, 'amount': cashPrepaid, 'method': 'cash',
                    'date': date.text, 'notes': 'پیش‌پرداخت نقدی فاکتور ${code.text}', 'created_at': now,
                  });
                  // تراکنش حساب برای prepaid نقدی (با ref_type='sale' تا sale_return برگرداند)
                  await db.insert('account_transactions', {
                    'account_id': saleAccountId, 'type': 'in', 'amount': cashPrepaid,
                    'date': date.text, 'ref_type': 'sale', 'ref_id': id,
                    'counterparty_type': 'customer', 'counterparty_id': customerId,
                    'counterparty_name': s.customerById(customerId)?.name,
                    'notes': 'پیش‌پرداخت نقدی فاکتور ${code.text} (در کنار چک)', 'created_at': now,
                  });
                  await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?',
                    [cashPrepaid, now, saleAccountId]);
                }
              }
            });
            await s.refreshAll();
            // v75-dev بخش ۳: سند حسابداری فروش (بدهکار صندوق/مشتری / بستانکار فروش)
            // فقط برای فاکتور جدید (نه ویرایش). در ویرایش، journal قبلی (اگر هست) معکوس نمی‌شود
            // چون ممکن است داده‌های قدیمی قبل از v75-dev نباشند.
            if (!isEdit && grand > 0) {
              try {
                // تعیین کد حساب صندوق/بانک
                String saleAccCode = '1010';
                if (saleAccountId != null) {
                  final accRows = await DB.query('accounts', where: 'id = ?', whereArgs: [saleAccountId], limit: 1);
                  if (accRows.isNotEmpty) {
                    final accType = accRows.first['type'] as String? ?? 'cash';
                    saleAccCode = accType == 'bank' ? '1020' : (accType == 'card' ? '1030' : '1010');
                  }
                }
                final cashPaidForJournal = method == 'cheque' ? cashPrepaid : paidAmt;
                final creditAmountForJournal = grand - cashPaidForJournal;
                final custRows = customerId != null
                  ? await DB.query('customers', where: 'id = ?', whereArgs: [customerId], limit: 1)
                  : <Map<String, dynamic>>[];
                final custName = custRows.isNotEmpty ? custRows.first['name'] as String? : null;
                await LedgerService.saleJournal(
                  saleId: id, date: date.text, code: code.text,
                  cashPaid: cashPaidForJournal, creditAmount: creditAmountForJournal,
                  total: grand, discount: disc, customerName: custName, customerId: customerId,
                  accountCode: saleAccCode,
                );
              } catch (e) {
                debugPrint('saleJournal خطا: $e');
              }
            }
            await _load();
            if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'فاکتور ذخیره شد و موجودی انبار به‌روز شد'); }
          } catch (e) {
            if (ctx.mounted) showError(context, '$e');
          }
        }, child: const Text('ذخیره')),
      ],
    )));
  }
  Future<Map<String, dynamic>?> _addItem(BuildContext context, Store s, String invoiceType) async {
    // v60fix: گرفتن نسخه به‌روز Store از context — رفع باگ: بعد از تولید مجدد،
    // کیک‌های برگشت‌خورده قبلی که دوباره تولید شده‌اند در dropdown نمایش داده نمی‌شدند
    // چون s.materials ممکن بود قدیمی باشد (snapshot از زمان باز شدن dialog _edit).
    final store = context.read<Store>();
    // v60fix2: اطمینان از به‌روز بودن materials قبل از ساخت dropdown — اگر کاربر
    // در صفحه دیگر تولید کرده باشد و برگردد، materials باید آخرین باشد.
    await store.refreshMaterials();
    int? recipeId; int? matId; int? unitId;
    // ---- سوئیچ بین «انبار کالا» و «انبار کیک تولیدی» ----
    // کاربر می‌تواند موقع افزودن قلم بین دو انبار سوییچ کند:
    //  - 'materials': مواد اولیه/محصولات خام/بسته‌بندی/سایر (انبار کالا)
    //  - 'finished': فقط محصولات تولیدی تکمیل‌شده (انبار کیک تولیدی)
    String stockSource = 'finished'; // پیش‌فرض: انبار کیک تولیدی (مهم‌ترین برای قنادی)
    final desc = TextEditingController();
    final qty = TextEditingController(text: '1');
    final price = TextEditingController();          // فی واحد فروش (کاربر تأیید می‌کند)
    final cost = TextEditingController();           // قیمت تمام‌شده جدید (آخرین ورود انبار)
    final oldCost = TextEditingController();        // قیمت تمام‌شده قدیمی (میانگین انبار)
    final suggested = TextEditingController();      // قیمت پیشنهادی فروش
    // ---- مالیات این قلم (per-item tax) ----
    final defaultTaxPct = (s.vatEnabled && invoiceType == 'official') ? (s.storeInfo?.taxRate ?? 0.09) * 100 : 0.0;
    final taxPct = TextEditingController(text: defaultTaxPct.toStringAsFixed(0));
    final formKey = GlobalKey<FormState>();
    bool pricing = false;
    final result = await showDialog<Map<String, dynamic>>(context: context, builder: (c) => StatefulBuilder(builder: (c, ss) => FormDialog(
      title: const Text('افزودن قلم به فاکتور'),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (pricing) Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 8),
          const Text('در حال محاسبه قیمت…', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Color(0xFF8B7E6A))),
        ])),
        // ---- سوئیچ بین انبار کالا و انبار کیک تولیدی (v40: هر کادر جدا با border و فاصله‌گذاری مناسب) ----
        Container(margin: const EdgeInsets.only(bottom: AppSizes.fieldSpacing), padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(color: AppColors.moduleColors['finished_products']!.withOpacity(0.06), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['finished_products']!.withOpacity(0.2))),
          child: Row(children: [
            Expanded(child: GestureDetector(
              onTap: pricing ? null : () { ss(() { stockSource = 'finished'; matId = null; recipeId = null; desc.clear(); price.clear(); cost.clear(); oldCost.clear(); suggested.clear(); }); },
              child: Container(padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
                decoration: BoxDecoration(
                  color: stockSource == 'finished' ? AppColors.moduleColors['finished_products'] : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: stockSource == 'finished'
                    ? AppColors.moduleColors['finished_products']!
                    : AppColors.moduleColors['finished_products']!.withOpacity(0.35), width: 1.2)),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.bakery_dining_rounded, size: 18,
                    color: stockSource == 'finished' ? Colors.white : AppColors.moduleColors['finished_products']!),
                  const SizedBox(width: 6),
                  Text('انبار کیک تولیدی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700,
                    color: stockSource == 'finished' ? Colors.white : AppColors.moduleColors['finished_products']!)),
                ]),
              ),
            )),
            const SizedBox(width: 8),
            Expanded(child: GestureDetector(
              onTap: pricing ? null : () { ss(() { stockSource = 'materials'; matId = null; recipeId = null; desc.clear(); price.clear(); cost.clear(); oldCost.clear(); suggested.clear(); }); },
              child: Container(padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
                decoration: BoxDecoration(
                  color: stockSource == 'materials' ? AppColors.moduleColors['materials'] : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: stockSource == 'materials'
                    ? AppColors.moduleColors['materials']!
                    : AppColors.moduleColors['materials']!.withOpacity(0.35), width: 1.2)),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.inventory_2_rounded, size: 18,
                    color: stockSource == 'materials' ? Colors.white : AppColors.moduleColors['materials']!),
                  const SizedBox(width: 6),
                  Text('انبار کالا', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700,
                    color: stockSource == 'materials' ? Colors.white : AppColors.moduleColors['materials']!)),
                ]),
              ),
            )),
          ],
        )),
        // ---- Dropdown محصول/کیک بر اساس انبار انتخاب‌شده (با فاصله‌گذاری) ----
        Padding(padding: const EdgeInsets.only(bottom: AppSizes.fieldSpacing), child: DropdownButtonFormField<int>(
          value: matId,
          decoration: InputDecoration(
            labelText: stockSource == 'finished' ? 'انتخاب کیک از انبار تولیدی' : 'انتخاب کالا از انبار',
          ),
          items: () {
            // ---- فیلتر مواد بر اساس انبار انتخاب‌شده ----
            // v60fix: استفاده از store به‌روز (به‌جای s قدیمی) برای رفع باگ نمایش کیک‌های
            // تولید مجدد بعد از برگشت
            final list = store.materials.where((m) => m.isActive).toList();
            if (stockSource == 'finished') {
              // فقط محصولات نوع 'finished' (کیک‌های تولیدشده)
              // v48fix5: فقط کیک‌های موجود (stock>0) نمایش داده می‌شوند —
              // کیک‌های ناموجود (از تولیدات در حال اجرا/برنامه‌ریزی/لغو) مخفی می‌شوند
              // تا کاربر نتواند برای آن‌ها فاکتور صادر کند.
              return list.where((m) => m.type == 'finished' && m.stock > 0).map((m) {
                final lowStock = m.stock <= m.minStock;
                final stockMark = lowStock ? ' ⚠ کم‌موجود' : '';
                return DropdownMenuItem<int>(
                  value: m.id,
                  child: Text('${m.name} - موجودی: ${H.qty(m.stock, s.unitName(m.unitId))}$stockMark',
                    style: const TextStyle(fontFamily: 'Vazirmatn')),
                );
              }).toList();
            } else {
              // ---- انبار کالا: همه دسته‌بندی‌ها (مستثنی: finished) ----
              // v45: نمایش نام دسته‌بندی از تنظیمات کاربر
              return list.where((m) => m.type != 'finished').map((m) {
                final typeMark = ' [${s.categoryName(m.type)}]';
                final lowStock = m.stock <= m.minStock;
                final noStock = m.stock <= 0;
                final stockMark = noStock ? ' ❌ ناموجود' : (lowStock ? ' ⚠ کم‌موجود' : '');
                return DropdownMenuItem(value: m.id, child: Text('${m.name} - موجودی: ${H.qty(m.stock, s.unitName(m.unitId))}$typeMark$stockMark'));
              }).toList();
            }
          }(),
          onChanged: pricing ? null : (v) async {
            ss(() => matId = v);
            if (v != null) {
              final mat = store.materialById(v);
              if (mat == null) { ss(() {}); return; }
              ss(() => pricing = true);
              Future.microtask(() async {
                try {
                  // v60fix: محاسبه قیمت تمام‌شده قدیم/جدید
                  // برای کیک تولیدی (finished): بر اساس بهای مواد اولیه محاسبه می‌شود
                  //   - قدیم = با قیمت قدیمی مواد (میانگین لایه‌های موجود — همان بهای هنگام تولید)
                  //   - جدید = با قیمت جدید مواد (آخرین خرید هر ماده اولیه)
                  // برای کالای معمولی: همان روش قبلی (میانگین FIFO / آخرین ورود)
                  double oldC, newC;
                  if (mat.type == 'finished') {
                    final oldByMat = await store.cakeCostByMaterial(mat.id!, mode: 'old');
                    final newByMat = await store.cakeCostByMaterial(mat.id!, mode: 'new');
                    // اگر محاسبه بر اساس مواد موفق بود، از آن استفاده کن؛ وگرنه fallback به لایه‌های production
                    oldC = oldByMat > 0 ? oldByMat : await store.fifoAvgCost(mat.id!);
                    newC = newByMat > 0 ? newByMat : await store.latestUnitPrice(mat.id!);
                  } else {
                    final fifoAvg = await store.fifoAvgCost(mat.id!);
                    final latest = await store.latestUnitPrice(mat.id!);
                    oldC = fifoAvg > 0 ? fifoAvg : mat.cost;
                    newC = latest > 0 ? latest : mat.cost;
                  }
                  oldCost.text = oldC.toStringAsFixed(0);
                  cost.text = newC.toStringAsFixed(0);
                  final sp = mat.sellPrice > 0 ? mat.sellPrice : (newC > 0 ? newC * 1.3 : mat.cost * 1.3);
                  suggested.text = sp.toStringAsFixed(0);
                  price.text = sp.toStringAsFixed(0);
                  unitId = mat.unitId;
                  // v40: توضیح قلم از نام محصول/کالا پر شود
                  if (desc.text.isEmpty) desc.text = mat.name;
                  // v40: اگر محصول از انبار کیک است، recipe متناظر را هم خودکار انتخاب کن
                  if (stockSource == 'finished') {
                    final related = s.recipes.where((r) => r.isActive && (r.name == mat.name || r.name.contains(mat.name) || mat.name.contains(r.name))).toList();
                    if (related.isNotEmpty) recipeId = related.first.id;
                  }
                } finally {
                  ss(() => pricing = false);
                }
              });
            }
          },
        )),
        // ---- v40: فیلد فرمول حذف شد — کاربر درخواست داد — انتخاب خودکار از روی نام محصول ----
        formField('توضیح قلم', desc, hint: 'نام کالا یا توضیح'),
        formRow([
          fieldCell(DropdownButtonFormField<int>(value: unitId, decoration: const InputDecoration(labelText: 'واحد'), items: s.units.map((u) => DropdownMenuItem(value: u.id, child: Text(u.name))).toList(), onChanged: (v) => ss(() => unitId = v))),
          fieldCell(TextFormField(controller: qty, validator: H.requiredNum, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مقدار'))),
        ]),
        // ---- v48fix: بخش قیمت‌یابی و مالیات در یک کادر متمایز (قشنگ‌تر و خواناتر) ----
        Container(margin: const EdgeInsets.only(top: 6, bottom: 4), padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.moduleColors['costing']!.withOpacity(0.05), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['costing']!.withOpacity(0.22))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Icon(Icons.price_change_rounded, size: 16, color: AppColors.moduleColors['costing']),
              const SizedBox(width: 6),
              Text('قیمت‌یابی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.moduleColors['costing'])),
            ]),
            const SizedBox(height: 8),
            // ---- v75-dev بخش ۱: ۴ کادر مستقل قیمت‌یابی ----
            // ۱) بهای واحد قدیمی (میانگین تاریخی برای کیک / میانگین موزون انبار برای کالا)
            // ۲) بهای واحد جدید (آخرین ورود معتبر / بازهزینه‌یابی فرمول)
            // ۳) بهای کل قدیمی = qty × بهای واحد قدیمی
            // ۴) بهای کل جدید = qty × بهای واحد جدید
            formRow([
              fieldCell(TextFormField(controller: oldCost, readOnly: true, keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'بهای واحد قدیمی', helperText: 'میانگین تاریخی/موزون', isDense: true))),
              fieldCell(TextFormField(controller: cost, readOnly: true, keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'بهای واحد جدید', helperText: 'آخرین ورود/فرمول', isDense: true))),
            ]),
            // کادر بهای کل قدیمی/جدید (زنده با تغییر qty)
            Builder(builder: (_) {
              final q = H.parseDouble(qty.text) ?? 0;
              final oldP = H.parseDouble(oldCost.text) ?? 0;
              final newP = H.parseDouble(cost.text) ?? 0;
              final oldTotal = q * oldP;
              final newTotal = q * newP;
              return Container(
                margin: const EdgeInsets.only(top: 4, bottom: 4),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.primary.withOpacity(0.2), width: 0.8),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    const Text('بهای کل قدیمی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
                    Text(H.money(oldTotal), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.info)),
                  ]),
                  const SizedBox(height: 4),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    const Text('بهای کل جدید', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
                    Text(H.money(newTotal), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.success)),
                  ]),
                ]),
              );
            }),
            // v56: نمایش تفاوت قیمت قدیم/جدید (مواد اولیه با افزایش قیمت) — برای آگاهی کاربر
            if (oldCost.text.isNotEmpty && cost.text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4, bottom: 2), child: Builder(builder: (_) {
              final oldP = H.parseDouble(oldCost.text) ?? 0;
              final newP = H.parseDouble(cost.text) ?? 0;
              final diff = newP - oldP;
              final diffPct = oldP > 0 ? (diff / oldP * 100) : 0.0;
              final hasDiff = diff.abs() > 0.5;
              if (!hasDiff) return const SizedBox.shrink();
              final isIncrease = diff > 0;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: (isIncrease ? AppColors.danger : AppColors.success).withOpacity(0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: (isIncrease ? AppColors.danger : AppColors.success).withOpacity(0.3), width: 0.8),
                ),
                child: Row(children: [
                  Icon(isIncrease ? Icons.trending_up_rounded : Icons.trending_down_rounded, size: 16, color: isIncrease ? AppColors.danger : AppColors.success),
                  const SizedBox(width: 6),
                  Expanded(child: Text(
                    isIncrease
                      ? 'افزایش قیمت: ${H.money(diff.abs())} (${H.num(diffPct.toStringAsFixed(1))}٪) نسبت به میانگین انبار'
                      : 'کاهش قیمت: ${H.money(diff.abs())} (${H.num(diffPct.toStringAsFixed(1))}٪) نسبت به میانگین انبار',
                    style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: isIncrease ? AppColors.danger : AppColors.success),
                  )),
                ]),
              );
            })),
            formRow([
              fieldCell(TextFormField(controller: suggested, readOnly: true, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'پیشنهاد فروش', helperText: 'پیشنهاد خودکار'))),
              fieldCell(TextFormField(controller: price, validator: H.requiredNum, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'فی واحد فروش', helperText: 'تأیید کنید'))),
            ]),
            formRow([
              fieldCell(TextFormField(controller: taxPct, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مالیات این قلم (٪)', helperText: 'درصد مالیات این سطر', isDense: true))),
              Builder(builder: (_) {
                final cp = H.parseDouble(price.text) ?? 0;
                final q = H.parseDouble(qty.text) ?? 0;
                final tp = H.parseDouble(taxPct.text) ?? 0;
                final lineTax = cp * q * tp / 100;
                return Padding(padding: const EdgeInsets.only(top: 18), child: Text('مالیات سطر: ${H.money(lineTax)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.info)));
              }),
            ]),
          ]),
        ),
        if (cost.text.isNotEmpty && price.text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Builder(builder: (_) {
          final cp = H.parseDouble(cost.text) ?? 0;
          final pr = H.parseDouble(price.text) ?? 0;
          final q = H.parseDouble(qty.text) ?? 0;
          final margin = cp > 0 ? ((pr - cp) / cp * 100) : 0.0;
          final unitProfit = pr - cp;
          final totalProfit = unitProfit * q;
          // v75-dev بخش ۱: نمایش سود کل هم (نه فقط سود هر واحد)
          return Text('حاشیه سود: ${H.num(margin.toStringAsFixed(1))}٪ • سود هر واحد: ${H.money(unitProfit)} • سود کل: ${H.money(totalProfit)}', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: margin >= 0 ? AppColors.success : AppColors.danger));
        })),
        // ---- v48fix3: باکس «قیمت نهایی قلم» با رنگ متمایز ----
        Builder(builder: (_) {
          final q = H.parseDouble(qty.text) ?? 0;
          final p = H.parseDouble(price.text) ?? 0;
          final lineTotal = q * p;
          return Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.success.withOpacity(0.10),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.success.withOpacity(0.45), width: 1.2),
            ),
            child: Row(children: [
              Icon(Icons.payments_rounded, size: 20, color: AppColors.success),
              const SizedBox(width: 8),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('قیمت نهایی قلم', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.success.withOpacity(0.85))),
                Text('${H.num(q)} × ${H.money(p)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
              ])),
              Text(H.money(lineTotal), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.success)),
            ]),
          );
        }),
        // ---- هشدار موجودی (اگر مقدار درخواستی بیش از موجودی است) ----
        if (matId != null) Builder(builder: (_) {
          final mat = s.materialById(matId);
          if (mat == null) return const SizedBox();
          final q = H.parseDouble(qty.text) ?? 0;
          if (q > mat.stock) {
            final isFinished = mat.type == 'finished';
            return Container(margin: const EdgeInsets.only(top: 6), padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: AppColors.danger.withOpacity(0.1), borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.danger.withOpacity(0.3))),
              child: Row(children: [
                const Icon(Icons.warning_rounded, color: AppColors.danger, size: 18),
                const SizedBox(width: 6),
                Expanded(child: Text(isFinished
                  ? 'کیک «${mat.name}» تولید نشده یا موجودی کافی نیست. موجودی: ${H.qty(mat.stock, s.unitName(mat.unitId))}، درخواستی: ${H.qty(q, s.unitName(mat.unitId))}\nبرای ادامه، ابتدا در بخش «تولید» با وضعیت «تکمیل» این کیک را تولید کنید.'
                  : 'موجودی "${mat.name}" کافی نیست. موجودی: ${H.qty(mat.stock, s.unitName(mat.unitId))}، درخواستی: ${H.qty(q, s.unitName(mat.unitId))}${s.negativeSales ? "" : "\nبرای ادامه، در تنظیمات «اجازه فروش منفی» را فعال کنید."}',
                  style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.danger, fontWeight: FontWeight.w600))),
              ]));
          }
          return const SizedBox();
        }),
      ])))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('انصراف')),
        ElevatedButton.icon(onPressed: pricing ? null : () {
          if (!formKey.currentState!.validate()) return;
          final q = H.parseDouble(qty.text) ?? 0;
          final p = H.parseDouble(price.text) ?? 0;
          final tp = H.parseDouble(taxPct.text) ?? 0;
          // ---- v34.1: بررسی موجودی هنگام افزودن قلم ----
          // ۱) کیک تولیدی (type='finished'): محدودیت قطعی — حتی با negativeSales=true.
          // ۲) سایر مواد: محدودیت بر اساس negativeSales.
          if (matId != null) {
            final mat = s.materialById(matId);
            if (mat != null && mat.stock < q) {
              if (mat.type == 'finished') {
                showError(context, 'کیک «${mat.name}» تولید نشده یا موجودی کافی نیست.\n'
                    'موجود: ${H.num(mat.stock)} • درخواستی: ${H.num(q)}\n'
                    'ابتدا در بخش «تولید» با وضعیت «تکمیل» این کیک را تولید کنید.');
                return;
              } else if (!s.negativeSales) {
                showError(context, 'موجودی «${mat.name}» کافی نیست. در تنظیمات «اجازه فروش منفی» را فعال کنید.');
                return;
              }
            }
          }
          final lineTax = q * p * tp / 100;
          Navigator.pop(c, {
            'recipe_id': recipeId, 'material_id': matId, 'unit_id': unitId,
            'description': desc.text.isEmpty ? (s.materialById(matId)?.name ?? 'قلم') : desc.text,
            'quantity': q,
            'unit_price': p,
            'cost_price': H.parseDouble(cost.text) ?? 0,
            'suggested_price': H.parseDouble(suggested.text) ?? 0,
            'tax': lineTax,
            'tax_pct': tp,
          });
        }, icon: const Icon(Icons.check), label: const Text('افزودن')),
      ],
    )));
    return result;
  }
  Future<void> _saleReturn(BuildContext context, Map<String, dynamic> saleRow) async {
    final s = context.read<Store>();
    final saleId = saleRow['id'] as int;
    final items = await DB.query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
    if (items.isEmpty) { showError(context, 'این فاکتور قلمی برای برگشت ندارد'); return; }
    // ---- v48 باگ ۱: محاسبه باقی‌مانده قابل برگشت برای هر قلم ----
    // maxQty = quantity فاکتور - SUM(برگشت‌های قبلی این sale_item_id)
    final siIds = items.map((it) => it['id'] as int).toList();
    final prevReturnMap = <int, double>{};
    if (siIds.isNotEmpty) {
      final rows = await DB.rawQuery(
        'SELECT sale_item_id, SUM(quantity) q FROM sale_return_items '
        'WHERE sale_item_id IN (${siIds.map((_) => '?').join(',')}) GROUP BY sale_item_id',
        siIds);
      for (final r in rows) {
        prevReturnMap[r['sale_item_id'] as int] = (r['q'] as num?)?.toDouble() ?? 0;
      }
    }
    // اگر تمام اقلام قبلاً کامل برگشت‌خورده‌اند، اصلاً فرم باز نشود
    final allReturned = items.every((it) {
      final prev = prevReturnMap[it['id'] as int] ?? 0;
      return prev >= (it['quantity'] as num).toDouble();
    });
    if (allReturned) { showError(context, 'تمام اقلام این فاکتور قبلاً برگشت داده شده‌اند'); return; }

    final reasonCtrl = TextEditingController();
    // v65: برگشت کل فاکتور — به‌جای انتخاب qty هر قلم، همه اقلام قابل برگشت با max qty برگشت می‌خورند.
    // این کار مالی را امن نگه می‌دارد (نسبت = کل برگشتی / کل فاکتور = ۱۰۰٪، ساده‌تر و بی‌اشکال).
    final selected = <int, double>{};
    for (int i = 0; i < items.length; i++) {
      final it = items[i];
      final origQty = (it['quantity'] as num).toDouble();
      final prev = prevReturnMap[it['id'] as int] ?? 0;
      final maxQty = (origQty - prev).clamp(0.0, origQty);
      selected[i] = maxQty; // همه اقلام با max qty قابل برگشت
    }
    // v62: پیش‌محاسبه مبلغ کل فاکتور برای نمایش مبلغ برگشتی زنده
    final saleTotalAll = items.fold<double>(0, (s, it) => s + ((it['quantity'] as num?)?.toDouble() ?? 0) * ((it['unit_price'] as num?)?.toDouble() ?? 0));
    final prevReturnedTotal = items.fold<double>(0, (s, it) {
      final prev = prevReturnMap[it['id'] as int] ?? 0;
      return s + prev * ((it['unit_price'] as num?)?.toDouble() ?? 0);
    });
    final salePaid = (saleRow['paid'] as num?)?.toDouble() ?? 0;
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text('برگشت از فروش ${saleRow['code']}'),
      content: SizedBox(width: double.maxFinite, child: Form(key: formKey, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        // v65: هشدار — این عمل کل فاکتور را برمی‌گرداند
        Container(padding: const EdgeInsets.all(10), margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.12), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.warning.withOpacity(0.4))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.warning_amber_rounded, size: 20, color: AppColors.warning),
            const SizedBox(width: 8),
            Expanded(child: Text('این عمل کل فاکتور (همه اقلام باقیمانده) را برمی‌گرداند. پول پرداختی به نسبت برگشت به حساب برمی‌گردد و مانده مشتری اصلاح می‌شود.',
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.warning, height: 1.5))),
          ])),
        // نمایش لیست اقلام قابل برگشت (فقط اطلاعات، بدون ویرایش)
        ...items.asMap().entries.map((e) {
          final it = e.value;
          final origQty = (it['quantity'] as num).toDouble();
          final prev = prevReturnMap[it['id'] as int] ?? 0;
          final maxQty = (origQty - prev).clamp(0.0, origQty);
          final fullyReturned = maxQty <= 0;
          final name = it['description'] as String? ?? s.recipeById(it['recipe_id'] as int?)?.name ?? s.materialById(it['material_id'] as int?)?.name ?? 'قلم';
          return formItemTile(
            leading: Icon(fullyReturned ? Icons.check_circle_rounded : Icons.undo_rounded,
              size: 22, color: fullyReturned ? AppColors.success : AppColors.moduleColors['returns']),
            title: Text(name, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600)),
            subtitle: Text(fullyReturned
              ? 'قبلاً کامل برگشت داده شده'
              : 'برگشت: ${H.qty(maxQty)} × ${H.money(it['unit_price'])} = ${H.money(maxQty * ((it['unit_price'] as num?)?.toDouble() ?? 0))}',
              style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: fullyReturned ? Colors.red.shade700 : null)),
          );
        }),
        // v62/v65: پنل پیش‌نمایش مبلغ برگشتی
        Builder(builder: (_) {
          final returnTotal = selected.entries.fold<double>(0, (sum, e) {
            final up = (items[e.key]['unit_price'] as num?)?.toDouble() ?? 0;
            return sum + e.value * up;
          });
          final remainingAfter = saleTotalAll - returnTotal - prevReturnedTotal;
          final ratio = saleTotalAll > 0 ? returnTotal / saleTotalAll : 0;
          final cashRefundEstimate = salePaid * ratio;
          return Container(margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.warning.withOpacity(0.25))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.warning),
                const SizedBox(width: 6),
                const Text('خلاصه برگشت', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 6),
              _returnSummaryRow('مبلغ برگشتی این بار', H.money(returnTotal)),
              _returnSummaryRow('نسبت از فاکتور', '${(ratio * 100).toStringAsFixed(1)}٪'),
              _returnSummaryRow('برگشت تقریبی نقدی به بانک', H.money(cashRefundEstimate)),
              _returnSummaryRow('باقی‌مانده فاکتور پس از این برگشت', H.money(remainingAfter.clamp(0, double.infinity))),
            ]));
        }),
        const SizedBox(height: 16),
        formField('دلیل برگشت (اختیاری)', reasonCtrl, maxLines: 2),
      ])))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
        ElevatedButton.icon(onPressed: () {
          final hasAny = selected.values.any((q) => q > 0);
          if (!hasAny) { showError(context, 'هیچ قلم قابل برگشتی وجود ندارد'); return; }
          Navigator.pop(ctx, true);
        }, icon: const Icon(Icons.undo_rounded), label: const Text('ثبت برگشت کل فاکتور')),
      ],
    )));
    if (ok != true) return;
    final retItems = <Map<String, dynamic>>[];
    selected.forEach((i, q) {
      if (q > 0) {
        final it = items[i];
        retItems.add({
          'sale_item_id': it['id'], 'material_id': it['material_id'], 'description': it['description'],
          'quantity': q, 'unit_id': it['unit_id'], 'unit_price': (it['unit_price'] as num).toDouble(),
        });
      }
    });
    try {
      await s.createSaleReturn(saleId, retItems, reason: reasonCtrl.text.isEmpty ? null : reasonCtrl.text);
      await _load();
      if (context.mounted) showSuccess(context, 'برگشت فروش ثبت شد و کالاها به انبار برگشت');
    } catch (e) {
      if (context.mounted) showError(context, '$e');
    }
  }
  // v62: سطر خلاصه برگشت (label + value)
  Widget _returnSummaryRow(String label, String value) {
    return Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [
      Expanded(child: Text(label, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F)))),
      Text(value, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF3E2C1A))),
    ]));
  }
}

// ===================== ۱۰) مشتریان =====================
class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key});
  @override State<CustomersPage> createState() => _CustomersPageState();
}
class _CustomersPageState extends State<CustomersPage> {
  String _q = '';
  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    final list = s.customers.where((c) => c.name.contains(_q) || c.code.contains(_q) || (c.mobile?.contains(_q) ?? false)).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('مشتریان'),
        actions: [IconButton(icon: const Icon(Icons.assessment_rounded), tooltip: 'گزارش مشتریان', onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CustomerReportsPage())))],
      ),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: SearchField(hint: 'جستجوی مشتری…', onChanged: (v) => setState(() => _q = v))),
        Expanded(child: list.isEmpty
          ? EmptyState(message: 'هنوز مشتری ثبت نشده', actionLabel: 'افزودن', onAction: () => _edit(context))
          : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 0, 12, 80), itemCount: list.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, i) {
                final c = list[i];
                return TileCard(
                  leading: CircleAvatar(backgroundColor: AppColors.moduleColors['customers']!.withOpacity(0.12), child: Text(H.initials(c.name), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700))),
                  title: c.name, subtitle: 'کد: ${c.code} • ${c.mobile ?? c.phone ?? '-'} • مانده: ${H.money(c.balance)}',
                  trailing: c.type == 'business' ? 'حقوقی' : 'حقیقی', accent: AppColors.moduleColors['customers'],
                  onTap: () => _edit(context, customer: c),
                  actions: [IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () async {
                    if (await ConfirmDialog.show(context, message: 'حذف «${c.name}»؟') == true) { await s.deleteCustomer(c.id!); if (context.mounted) showSuccess(context, 'حذف شد'); }
                  })],
                );
              }),
        ),
      ]),
      floatingActionButton: LabeledFAB(label: 'مشتری جدید', icon: Icons.add, onPressed: () => _edit(context)),
    );
  }
  Future<void> _edit(BuildContext context, {Customer? customer}) async {
    final s = context.read<Store>();
    final code = TextEditingController(text: customer?.code ?? await DB.nextCode('customers', 'C'));
    final name = TextEditingController(text: customer?.name);
    final mobile = TextEditingController(text: customer?.mobile ?? '');
    final phone = TextEditingController(text: customer?.phone ?? '');
    final address = TextEditingController(text: customer?.address ?? '');
    final nationalId = TextEditingController(text: customer?.nationalId ?? '');
    final econ = TextEditingController(text: customer?.economicCode ?? '');
    final postal = TextEditingController(text: customer?.postalCode ?? '');
    final credit = TextEditingController(text: customer?.creditLimit.toStringAsFixed(0) ?? '0');
    final notes = TextEditingController(text: customer?.notes ?? '');
    String type = customer?.type ?? 'individual';
    final formKey = GlobalKey<FormState>();
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(customer == null ? 'مشتری جدید' : 'ویرایش مشتری'),
      content: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        formRow([formField('کد', code), formField('نام', name, validator: H.required)]),
        formRow([DropdownButtonFormField<String>(value: type, decoration: const InputDecoration(labelText: 'نوع'), items: const [
          DropdownMenuItem(value: 'individual', child: Text('حقیقی')), DropdownMenuItem(value: 'business', child: Text('حقوقی')),
        ], onChanged: (v) => ss(() => type = v ?? 'individual')), formField('کد ملی', nationalId)]),
        formRow([formField('کد اقتصادی', econ), formField('کد پستی', postal)]),
        formRow([formField('موبایل', mobile), formField('تلفن', phone)]),
        formField('آدرس', address, maxLines: 2),
        formField('سقف اعتبار (ت)', credit, kb: TextInputType.number),
        formField('یادداشت', notes, maxLines: 2),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final c = Customer(id: customer?.id, code: code.text, name: name.text, type: type, mobile: mobile.text.isEmpty ? null : mobile.text,
            phone: phone.text.isEmpty ? null : phone.text, address: address.text.isEmpty ? null : address.text,
            nationalId: nationalId.text.isEmpty ? null : nationalId.text,
            economicCode: econ.text.isEmpty ? null : econ.text, postalCode: postal.text.isEmpty ? null : postal.text,
            creditLimit: H.parseDouble(credit.text) ?? 0,
            balance: customer?.balance ?? 0, notes: notes.text.isEmpty ? null : notes.text, isActive: true);
          if (customer == null) await s.addCustomer(c); else await s.updateCustomer(c);
          if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'ذخیره شد'); }
        }, child: const Text('ذخیره')),
      ],
    )));
  }
}

// ===================== v68: گزارش مشتری‌ها =====================
class CustomerReportsPage extends StatefulWidget {
  const CustomerReportsPage({super.key});
  @override State<CustomerReportsPage> createState() => _CustomerReportsPageState();
}
class _CustomerReportsPageState extends State<CustomerReportsPage> {
  List<Map<String, dynamic>> _customers = [];
  bool _loading = true;
  String _sortKey = 'total_purchases';
  bool _asc = false;
  int _lastFingerprint = -1;  // v69fix: برای بروزرسانی بعد از برگشت فاکتور/پرداخت
  late Store _store;
  // v69fix: listener که وقتی store تغییر کرد (برگشت فاکتور، پرداخت، فروش)، گزارش را بروز می‌کند.
  void _onStoreChanged() {
    final totalBalance = _store.customers.fold<double>(0, (s, c) => s + c.balance);
    final fpHash = '${_store.customers.length}:${totalBalance.toStringAsFixed(0)}'.hashCode;
    if (_lastFingerprint >= 0 && _lastFingerprint != fpHash) {
      _load();  // async، داخل خودش setState را صدا می‌زند
    }
    _lastFingerprint = fpHash;
  }

  @override void initState() {
    super.initState();
    _store = context.read<Store>();
    _store.addListener(_onStoreChanged);
    _load();
  }
  @override void dispose() {
    _store.removeListener(_onStoreChanged);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await DB.rawQuery('''
        SELECT c.id, c.code, c.name, c.balance,
          -- v71fix: جمع خرید = SUM(sales.total) - SUM(sale_returns.total)
          -- تا فاکتور برگشت‌خورده به‌اشتباه در خرید مشتری شمرده نشود.
          COALESCE(SUM(s.total), 0) - COALESCE((SELECT SUM(sr.total) FROM sale_returns sr WHERE sr.sale_id IN (SELECT id FROM sales WHERE customer_id = c.id)), 0) AS total_purchases,
          COUNT(s.id) AS invoice_count,
          COALESCE(SUM(s.total), 0) - COALESCE((SELECT SUM(sr.total) FROM sale_returns sr WHERE sr.sale_id IN (SELECT id FROM sales WHERE customer_id = c.id)), 0) AS net_purchases
        FROM customers c
        LEFT JOIN sales s ON s.customer_id = c.id
        WHERE c.is_active = 1
        GROUP BY c.id
        ORDER BY total_purchases DESC
      ''');
      final result = <Map<String, dynamic>>[];
      for (final r in rows) {
        final cid = r['id'] as int;
        // v71fix: خرید ماه = SUM(sales.total) - SUM(sale_returns.total) در ۳۰ روز اخیر
        final monthlyRows = await DB.rawQuery(
          "SELECT (COALESCE((SELECT SUM(s.total) FROM sales s WHERE s.customer_id = ? AND s.date >= date('now', '-30 days'), 0), 0) - "
          "COALESCE((SELECT SUM(sr.total) FROM sale_returns sr INNER JOIN sales s ON s.id = sr.sale_id WHERE s.customer_id = ? AND sr.date >= date('now', '-30 days'), 0), 0)) AS m",
          [cid, cid]);
        final monthly = (monthlyRows.first['m'] as num?)?.toDouble() ?? 0;
        final topRows = await DB.rawQuery('''
          SELECT si.description AS name, SUM(si.quantity) AS qty
          FROM sale_items si
          JOIN sales s ON s.id = si.sale_id
          WHERE s.customer_id = ?
          GROUP BY si.description
          ORDER BY qty DESC
          LIMIT 1
        ''', [cid]);
        final topName = topRows.isNotEmpty ? (topRows.first['name'] as String? ?? '-') : '-';
        final topQty = topRows.isNotEmpty ? (topRows.first['qty'] as num?)?.toDouble() ?? 0 : 0;
        final copy = Map<String, dynamic>.from(r);
        copy['monthly_recent'] = monthly;
        copy['top_item_name'] = topName;
        copy['top_item_qty'] = topQty;
        result.add(copy);
      }
      _customers = result;
    } catch (_) {
      _customers = [];
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _sort(String key) {
    setState(() { if (_sortKey == key) { _asc = !_asc; } else { _sortKey = key; _asc = false; } });
  }

  double _num(Map<String, dynamic> r, String k) => (r[k] as num?)?.toDouble() ?? 0;
  int _intNum(Map<String, dynamic> r, String k) => (r[k] as num?)?.toInt() ?? 0;

  @override Widget build(BuildContext context) {
    // v69fix: listen به store — وقتی store تغییر کند (برگشت فاکتور/پرداخت)،
    // _onStoreChanged (addListener) گزارش را بروز می‌کند.
    context.watch<Store>();
    final sorted = [..._customers]..sort((a, b) {
      int cmp;
      if (_sortKey == 'name') {
        cmp = (a['name'] as String? ?? '').compareTo(b['name'] as String? ?? '');
      } else {
        cmp = _num(a, _sortKey).compareTo(_num(b, _sortKey));
      }
      return _asc ? cmp : -cmp;
    });
    final grandTotal = _customers.fold<double>(0, (s, r) => s + _num(r, 'total_purchases'));
    final grandDebt = _customers.fold<double>(0, (s, r) {
      final b = _num(r, 'balance'); return s + (b > 0 ? b : 0);
    });
    return Scaffold(
      appBar: AppBar(title: const Text('گزارش مشتریان')),
      body: _loading
        ? const Center(child: CircularProgressIndicator())
        : Column(children: [
          Padding(padding: const EdgeInsets.all(12), child: Row(children: [
            Expanded(child: _summaryCard('تعداد مشتریان', '${_customers.length}', Icons.people_rounded, AppColors.moduleColors['customers']!)),
            const SizedBox(width: 8),
            Expanded(child: _summaryCard('جمع خریدها', H.money(grandTotal), Icons.shopping_bag_rounded, AppColors.moduleColors['sales']!)),
            const SizedBox(width: 8),
            Expanded(child: _summaryCard('جمع بدهی‌ها', H.money(grandDebt), Icons.trending_up_rounded, AppColors.danger)),
          ])),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Card(child: Padding(padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8), child: Row(children: [
            _sortHeader('نام', 'name', flex: 3),
            _sortHeader('جمع خرید', 'total_purchases', flex: 2),
            _sortHeader('بدهی', 'balance', flex: 2),
            _sortHeader('خرید ماه', 'monthly_recent', flex: 2),
            _sortHeader('پرفروش‌ترین', 'top_item_qty', flex: 3),
          ])))),
          Expanded(child: sorted.isEmpty
            ? const EmptyState(message: 'مشتری‌ای ثبت نشده', icon: Icons.people_rounded)
            : ListView.builder(padding: const EdgeInsets.fromLTRB(12, 0, 12, 16), itemCount: sorted.length,
                itemBuilder: (_, i) {
                  final r = sorted[i];
                  final bal = _num(r, 'balance');
                  final balStr = bal > 0.01 ? H.money(bal) : (bal < -0.01 ? '(${H.money(-bal)})' : '0');
                  final balColor = bal > 0.01 ? AppColors.danger : (bal < -0.01 ? AppColors.success : AppColors.info);
                  return Card(margin: const EdgeInsets.only(bottom: 6), child: Padding(padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8), child: Row(children: [
                    Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r['name'] as String? ?? '-', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700)),
                      Text('کد: ${r['code']} • ${_intNum(r, 'invoice_count')} فاکتور', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
                    ])),
                    Expanded(flex: 2, child: Text(H.money(_num(r, 'total_purchases')), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.moduleColors['sales']!))),
                    Expanded(flex: 2, child: Text(balStr, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: balColor))),
                    Expanded(flex: 2, child: Text(H.money(_num(r, 'monthly_recent')), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F)))),
                    Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r['top_item_name'] as String? ?? '-', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                      Text('${H.num(_num(r, 'top_item_qty'))} عدد', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
                    ])),
                  ])));
                })),
          ],
        ),
    );
  }

  Widget _summaryCard(String label, String value, IconData icon, Color color) {
    return Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: color.withOpacity(0.25))),
      child: Column(children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(height: 4),
        Text(value, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w800, color: color)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF6B5D4F))),
      ]));
  }

  Widget _sortHeader(String label, String key, {int flex = 1}) {
    final active = _sortKey == key;
    return Expanded(flex: flex, child: InkWell(onTap: () => _sort(key), child: Row(children: [
      Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: active ? AppColors.moduleColors['customers']! : const Color(0xFF6B5D4F))),
      if (active) Icon(_asc ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 12, color: AppColors.moduleColors['customers']!),
    ])));
  }
}

// ===================== ۱۱) تأمین‌کنندگان =====================
class SuppliersPage extends StatefulWidget {
  const SuppliersPage({super.key});
  @override State<SuppliersPage> createState() => _SuppliersPageState();
}
class _SuppliersPageState extends State<SuppliersPage> {
  String _q = '';
  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    final list = s.suppliers.where((c) => c.name.contains(_q) || c.code.contains(_q)).toList();
    return Scaffold(
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: SearchField(hint: 'جستجوی تأمین‌کننده…', onChanged: (v) => setState(() => _q = v))),
        Expanded(child: list.isEmpty
          ? EmptyState(message: 'هنوز تأمین‌کننده‌ای ثبت نشده', actionLabel: 'افزودن', onAction: () => _edit(context))
          : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 0, 12, 80), itemCount: list.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, i) {
                final c = list[i];
                return TileCard(
                  leading: CircleAvatar(backgroundColor: AppColors.moduleColors['suppliers']!.withOpacity(0.12), child: Icon(Icons.local_shipping_rounded, color: AppColors.moduleColors['suppliers'])),
                  title: c.name, subtitle: 'کد: ${c.code} • ${c.mobile ?? c.phone ?? '-'} • مانده: ${H.money(c.balance)}',
                  onTap: () => _edit(context, supplier: c),
                  actions: [IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () async {
                    if (await ConfirmDialog.show(context, message: 'حذف «${c.name}»؟') == true) { await s.deleteSupplier(c.id!); if (context.mounted) showSuccess(context, 'حذف شد'); }
                  })],
                );
              }),
        ),
      ]),
      floatingActionButton: LabeledFAB(label: 'تأمین‌کننده جدید', icon: Icons.add, onPressed: () => _edit(context)),
    );
  }
  Future<void> _edit(BuildContext context, {Supplier? supplier}) async {
    final s = context.read<Store>();
    final code = TextEditingController(text: supplier?.code ?? await DB.nextCode('suppliers', 'SP'));
    final name = TextEditingController(text: supplier?.name);
    final mobile = TextEditingController(text: supplier?.mobile ?? '');
    final phone = TextEditingController(text: supplier?.phone ?? '');
    final address = TextEditingController(text: supplier?.address ?? '');
    final econ = TextEditingController(text: supplier?.economicCode ?? '');
    final notes = TextEditingController(text: supplier?.notes ?? '');
    final formKey = GlobalKey<FormState>();
    showDialog(context: context, builder: (ctx) => FormDialog(
      title: Text(supplier == null ? 'تأمین‌کننده جدید' : 'ویرایش'),
      content: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        formRow([formField('کد', code), formField('نام', name, validator: H.required)]),
        formRow([formField('موبایل', mobile), formField('تلفن', phone)]),
        formField('کد اقتصادی', econ),
        formField('آدرس', address, maxLines: 2),
        formField('یادداشت', notes, maxLines: 2),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final c = Supplier(id: supplier?.id, code: code.text, name: name.text, mobile: mobile.text.isEmpty ? null : mobile.text,
            phone: phone.text.isEmpty ? null : phone.text, address: address.text.isEmpty ? null : address.text,
            economicCode: econ.text.isEmpty ? null : econ.text, balance: supplier?.balance ?? 0,
            notes: notes.text.isEmpty ? null : notes.text, isActive: true);
          if (supplier == null) await s.addSupplier(c); else await s.updateSupplier(c);
          if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'ذخیره شد'); }
        }, child: const Text('ذخیره')),
      ],
    ));
  }
}

// ===================== ۱۲) خرید (با انتخاب واحد) =====================
class PurchasesPage extends StatefulWidget {
  const PurchasesPage({super.key, this.prefillMaterialId, this.prefillQty, this.prefillPrice});
  final int? prefillMaterialId;
  final double? prefillQty;
  final double? prefillPrice;
  @override State<PurchasesPage> createState() => _PurchasesPageState();
}
class _PurchasesPageState extends State<PurchasesPage> {
  List<Map<String, dynamic>> _list = [];
  @override void initState() { super.initState(); _load(); _checkPrefill(); }
  // v61: اگر با prefill آمده (از دکمه ورود انبار)، فرم رسید خرید با قلم آماده باز کن
  void _checkPrefill() {
    if (widget.prefillMaterialId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _edit(context, prefillMaterialId: widget.prefillMaterialId, prefillQty: widget.prefillQty, prefillPrice: widget.prefillPrice));
    }
  }
  Future<void> _load() async {
    // v66fix: اضافه شدن returns_total برای محاسبه باقی‌مانده واقعی
    // v74fix باه ۵: فاکتورهای بایگانی‌شده (is_archived=1) از لیست اصلی فیلتر می‌شوند.
    _list = await DB.rawQuery('''
      SELECT p.*, sp.name supplier_name,
        COALESCE((SELECT SUM(pr.total) FROM purchase_returns pr WHERE pr.purchase_id = p.id), 0) AS returns_total
      FROM purchases p LEFT JOIN suppliers sp ON sp.id = p.supplier_id
      WHERE p.is_archived = 0
      ORDER BY p.id DESC LIMIT 200
    ''');
    if (mounted) setState(() {});
  }
  @override Widget build(BuildContext context) {
    return Scaffold(
      body: _list.isEmpty
        ? EmptyState(message: 'هنوز خریدی ثبت نشده', actionLabel: 'افزودن', onAction: () => _edit(context))
        : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 12, 12, 80), itemCount: _list.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final p = _list[i];
              // v66fix: محاسبه باقی‌مانده واقعی (در نظر گرفتن برگشت‌ها)
              final total = (p['total'] as num?)?.toDouble() ?? 0;
              final paid = (p['paid'] as num?)?.toDouble() ?? 0;
              final returnsTotal = (p['returns_total'] as num?)?.toDouble() ?? 0;
              final effectiveTotal = total - returnsTotal;
              final effectivePaid = paid.clamp(0.0, double.infinity);
              final remaining = (effectiveTotal - effectivePaid).clamp(0.0, double.infinity);
              final hasReturn = returnsTotal > 0.01;
              final fullyReturned = effectiveTotal <= 0.01;
              final statusLabel = fullyReturned
                ? 'برگشتی کامل'
                : (hasReturn ? 'برگشتی جزئی' : (remaining <= 0.01 ? 'تسویه' : 'باقی'));
              final statusColor = fullyReturned || hasReturn
                ? AppColors.moduleColors['returns']!
                : (remaining <= 0.01 ? AppColors.success : AppColors.danger);
              return TileCard(
                leading: CircleAvatar(backgroundColor: AppColors.moduleColors['purchases']!.withOpacity(0.12), child: Icon(Icons.shopping_cart_rounded, color: AppColors.moduleColors['purchases'])),
                title: 'رسید ${p['code']}',
                subtitle: '${p['supplier_name'] ?? '-'} • ${H.toJalali(p['date'] as String?)} • ${H.money(total)}'
                  '  •  پرداختی: ${H.money(effectivePaid)}'
                  '${remaining > 0.01 ? "  •  باقی: ${H.money(remaining)}" : ""}'
                  '${hasReturn ? "  •  برگشت: ${H.money(returnsTotal)}" : ""}',
                trailing: statusLabel, accent: statusColor,
                // v74fix باه ۳: رسید تسویه‌شده با فرم اصلاحیه (نه ویرایش اصلی).
                onTap: () => (remaining <= 0.01 && !hasReturn)
                    ? _purchaseCorrection(context, p)
                    : _edit(context, row: p),
                actions: [IconButton(icon: Icon(Icons.undo_rounded,
                      color: (fullyReturned || remaining <= 0.01) ? AppColors.moduleColors['returns']!.withOpacity(0.4) : AppColors.moduleColors['returns']),
                    tooltip: fullyReturned
                        ? 'کامل برگشت خورده'
                        : (remaining <= 0.01 ? 'تسویه‌شده — ابتدا اصلاحیه بزنید' : 'برگشت از خرید'),
                    onPressed: (fullyReturned || remaining <= 0.01) ? null : () => _purchaseReturn(context, p)), IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () async {
                  final hasStockIn = (await DB.count('stock_batches', where: 'ref_type = ? AND ref_id = ?', whereArgs: ['purchase', p['id']])) > 0;
                  if (hasStockIn) { showError(context, 'این رسید خرید موجب ورود کالا به انبار شده است. برای حفظ سوابق FIFO، حذف آن غیرفعال است؛ ابتدا ورودها را برگشت بزنید.'); return; }
                  if (await ConfirmDialog.show(context, message: 'حذف رسید؟') == true) {
                    await context.read<Store>().deletePurchase(p['id'] as int);
                    await _load(); if (context.mounted) showSuccess(context, 'حذف شد');
                  }
                }), IconButton(
                  icon: Icon(Icons.archive_outlined,
                    color: (remaining <= 0.01 || fullyReturned) ? AppColors.info : AppColors.info.withOpacity(0.35)),
                  tooltip: (remaining <= 0.01 || fullyReturned) ? 'بایگانی رسید' : 'بایگانی فقط برای رسید تسویه‌شده',
                  onPressed: (remaining <= 0.01 || fullyReturned) ? () async {
                    try {
                      await context.read<Store>().archivePurchase(p['id'] as int);
                      await _load(); if (context.mounted) showSuccess(context, 'رسید به بایگانی منتقل شد');
                    } catch (e) {
                      if (context.mounted) showError(context, e.toString().replaceFirst('Exception: ', ''));
                    }
                  } : () => showError(context, 'ابتدا رسید را تسویه کنید سپس بایگانی کنید'),
                )],
              );
            }),
      floatingActionButton: LabeledFAB(label: 'خرید جدید', icon: Icons.add, onPressed: () => _edit(context)),
    );
  }
  // v74fix باه ۳: فرم اصلاحیه رسید خرید (فقط برای رسیدهای تسویه‌شده).
  // فقط یادداشت، تخفیف، تاریخ، و شماره فاکتور را اجازه ویرایش می‌کند.
  Future<void> _purchaseCorrection(BuildContext context, Map<String, dynamic> p) async {
    final notes = TextEditingController(text: p['notes'] as String? ?? '');
    final discount = TextEditingController(text: (p['discount'] as num?)?.toDouble().toStringAsFixed(0));
    final date = TextEditingController(text: p['date'] as String? ?? H.today());
    final invoiceNo = TextEditingController(text: p['invoice_no'] as String? ?? '');
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text('اصلاحیه رسید ${p['code']}'),
      content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: AppColors.moduleColors['purchases']!.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['purchases']!.withOpacity(0.25))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.lock_outline, size: 16, color: AppColors.warning),
              const SizedBox(width: 6),
              Expanded(child: Text('رسید تسویه‌شده — فقط اصلاح جزئی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.warning))),
            ]),
            const SizedBox(height: 8),
            _correctionRow('تأمین‌کننده', p['supplier_name'] as String? ?? '-'),
            _correctionRow('مبلغ کل', H.money((p['total'] as num?)?.toDouble() ?? 0)),
            _correctionRow('پرداختی', H.money((p['paid'] as num?)?.toDouble() ?? 0), color: AppColors.success),
          ])),
        fieldCell(JalaliDatePicker(initialDate: date.text, label: 'تاریخ رسید', onChanged: (v) => date.text = v)),
        const SizedBox(height: 8),
        formField('شماره فاکتور تأمین‌کننده', invoiceNo),
        formField('تخفیف (ت)', discount, kb: TextInputType.number),
        formField('یادداشت', notes, maxLines: 2),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
        ElevatedButton.icon(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final disc = H.parseDouble(discount.text) ?? 0;
          await DB.update('purchases', {
            'notes': notes.text.isEmpty ? null : notes.text,
            'discount': disc,
            'date': date.text,
            'invoice_no': invoiceNo.text.isEmpty ? null : invoiceNo.text,
            'updated_at': DateTime.now().toIso8601String(),
          }, 'id = ?', [p['id']]);
          if (ctx.mounted) Navigator.pop(ctx, true);
        }, icon: const Icon(Icons.save), label: const Text('ثبت اصلاحیه')),
      ],
    )));
    if (ok == true) {
      await _load();
      if (context.mounted) showSuccess(context, 'اصلاحیه ثبت شد');
    }
  }
  // helper برای نمایش سطر در کادر خلاصه اصلاحیه (نسخه این کلاس).
  Widget _correctionRow(String label, dynamic value, {Color? color, bool bold = false}) {
    return Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
        Text(value is String ? value : H.money(value), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: bold ? FontWeight.w700 : FontWeight.w600, color: color)),
      ],
    ));
  }
  Future<void> _edit(BuildContext context, {Map<String, dynamic>? row, int? prefillMaterialId, double? prefillQty, double? prefillPrice}) async {
    final s = context.read<Store>();
    final code = TextEditingController(text: row?['code'] as String? ?? await DB.nextCode('purchases', 'PU'));
    int? supplierId = row?['supplier_id'] as int?;
    final date = TextEditingController(text: row?['date'] as String? ?? H.today());
    final invoiceNo = TextEditingController(text: row?['invoice_no'] as String? ?? '');
    final discount = TextEditingController(text: (row?['discount'] as num?)?.toStringAsFixed(0) ?? '0');
    final paid = TextEditingController(text: (row?['paid'] as num?)?.toStringAsFixed(0) ?? '0');
    final notes = TextEditingController(text: row?['notes'] as String? ?? '');
    // v58fix: حساب برداشت برای پرداختی خرید
    int? purchaseAccountId = row?['account_id'] as int? ?? (s.accounts.isNotEmpty ? s.accounts.first['id'] as int : null);
    List<Map<String, dynamic>> items = row == null ? [] : await DB.query('purchase_items', where: 'purchase_id = ?', whereArgs: [row['id']]);
    // v61: اگر prefillMaterialId داده شده (از دکمه ورود انبار)، یک قلم با ماده و مقدار و قیمت آماده اضافه کن
    if (row == null && prefillMaterialId != null) {
      final mat = s.materialById(prefillMaterialId);
      if (mat != null) {
        items.add({
          'material_id': mat.id,
          'quantity': prefillQty ?? 1.0,
          'unit_id': mat.unitId,
          'unit_price': prefillPrice ?? mat.cost,
          'expiry_date': null,
        });
      }
    }
    double total() => items.fold<double>(0, (s, it) => s + ((it['quantity'] as num) * (it['unit_price'] as num)).toDouble());
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(row == null ? 'رسید خرید' : 'ویرایش رسید'),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        formRow([formField('کد', code), DropdownButtonFormField<int>(value: supplierId, decoration: const InputDecoration(labelText: 'تأمین‌کننده'), items: s.suppliers.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(), onChanged: (v) => ss(() => supplierId = v))]),
        formRow([dateField('تاریخ', date), formField('شماره فاکتور', invoiceNo)]),
        const SizedBox(height: 16),
        SectionTitle(title: 'اقلام خرید', action: AddCircleButton(tooltip: 'افزودن قلم', onPressed: () async {
          final it = await _addItem(ctx, s);
          if (it != null) ss(() => items.add(it));
        })),
        ...items.asMap().entries.map((e) => formItemTile(
          title: Text(s.materialById(e.value['material_id'] as int?)?.name ?? 'ماده'),
          subtitle: Text('${H.qty(e.value['quantity'], s.unitName(e.value['unit_id'] as int?))} × ${H.money(e.value['unit_price'])}'),
          trailing: IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () => ss(() => items.removeAt(e.key))),
        )),
        if (items.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Row(children: [const Spacer(), Text('مجموع: ${H.money(total())}', style: const TextStyle(fontWeight: FontWeight.w700))])),
        formRow([formField('تخفیف', discount, kb: TextInputType.number, onChanged: (_) => ss(() {})), formField('پرداختی', paid, kb: TextInputType.number, onChanged: (_) => ss(() {}))]),
        // v58fix + v74fix باه I: کادر مقایسه — مبلغ فاکتور / پرداختی / باقی‌مانده / مجموع
        Builder(builder: (_) {
          final sub = total(); final disc = H.parseDouble(discount.text) ?? 0;
          final grand = sub - disc; final paidAmt = H.parseDouble(paid.text) ?? 0;
          final remaining = (grand - paidAmt).clamp(0.0, double.infinity);
          return Container(
            margin: const EdgeInsets.only(top: 4, bottom: 4),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.primary.withOpacity(0.15)),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('مبلغ فاکتور', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
                Text(H.money(grand), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: Colors.black87)),
              ]),
              if (paidAmt > 0) Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('پرداختی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
                Text(H.money(paidAmt), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.success)),
              ]),
              if (remaining > 0.01) Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('باقی‌مانده (بدهی ما)', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
                Text(H.money(remaining), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.danger)),
              ]),
              const Divider(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('مجموع (پرداختی + باقی)', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primary)),
                Text(H.money(paidAmt + remaining), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary)),
              ]),
              if (remaining <= 0.01 && grand > 0) Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('تسویه کامل', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
                const Text('✓', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.success)),
              ]),
            ]),
          );
        }),
        // v58fix: انتخاب حساب/صندوق برای برداخت پرداختی
        if (s.accounts.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: DropdownButtonFormField<int>(
          value: purchaseAccountId,
          decoration: const InputDecoration(labelText: 'حساب/صندوق برداخت'),
          items: s.accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['name']} (موجودی: ${H.money((a['balance'] as num?)?.toDouble() ?? 0)})', style: const TextStyle(fontFamily: 'Vazirmatn')))).toList(),
          onChanged: (v) => ss(() => purchaseAccountId = v),
        )),
        formField('یادداشت', notes, maxLines: 2),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (items.isEmpty) { showError(context, 'اقلام خرید را اضافه کنید'); return; }
          final now = DateTime.now().toIso8601String();
          final sub = total(); final disc = H.parseDouble(discount.text) ?? 0;
          final grand = sub - disc;
          final paidAmt = H.parseDouble(paid.text) ?? 0;
          // v74fix باه I: اعتبارسنجی — پرداختی نباید از مبلغ فاکتور بیشتر باشد.
          if (paidAmt > grand + 0.5) {
            showError(context, 'پرداختی (${H.money(paidAmt)}) بیشتر از مبلغ فاکتور (${H.money(grand)}) است!\nمبلغ پرداختی را کاهش دهید.');
            return;
          }
          final isEdit = row != null;
          int id = row?['id'] as int? ?? 0;
          // محاسبه کد پرداخت قبل از تراکنش (جلوگیری از deadlock)
          final payCode = paidAmt > 0 ? await DB.nextCode('payments', 'PY') : '';
          try {
            await DB.transaction((db) async {
              // ویرایش: برگشت ورود قبلی + اصلاح مانده تأمین‌کننده قدیمی + برگشت تراکنش حساب قدیمی
              if (isEdit) {
                await StockService.reverseStockIn(db, 'purchase', id);
                await db.delete('purchase_items', where: 'purchase_id = ?', whereArgs: [id]);
                final oldSid = row!['supplier_id'] as int?;
                final oldTotal = (row['total'] as num?)?.toDouble() ?? 0;
                final oldPaid = (row['paid'] as num?)?.toDouble() ?? 0;
                if (oldSid != null) {
                  await db.rawUpdate('UPDATE suppliers SET balance = balance - ? WHERE id = ?', [oldTotal - oldPaid, oldSid]);
                }
                // v73fix: حذف چک‌های پرداختی متصل به این خرید + برگشت اثر چک‌های cleared
                final oldCheques = await db.query('cheques', where: 'purchase_id = ?', whereArgs: [id]);
                for (final cq in oldCheques) {
                  final cqId = cq['id'] as int;
                  final cqStatus = cq['status'] as String? ?? 'pending';
                  final cqAmt = (cq['amount'] as num?)?.toDouble() ?? 0;
                  // اگر چک cleared بود: accounts.balance قبلاً -= amount شده بود → باید += amount برگشت
                  // suppliers.balance قبلاً -= amount شده بود (v72fix) → باید += amount برگشت
                  if (cqStatus == 'cleared' && cqAmt > 0) {
                    final cqTxns = await db.query('account_transactions',
                      where: 'ref_type = ? AND ref_id = ?', whereArgs: ['cheque', cqId]);
                    for (final t in cqTxns) {
                      final tAccId = t['account_id'] as int?;
                      final tAmt = (t['amount'] as num?)?.toDouble() ?? 0;
                      if (tAccId != null && tAmt > 0) {
                        // payment: accounts -= tAmt شده بود → accounts += tAmt برگشت
                        await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?',
                          [tAmt, now, tAccId]);
                      }
                    }
                    // suppliers.balance += cqAmt (برعکس -= در وصول چک پرداختی v72fix)
                    if (oldSid != null) {
                      await db.rawUpdate('UPDATE suppliers SET balance = balance + ? WHERE id = ?', [cqAmt, oldSid]);
                    }
                  }
                  // حذف account_transactions چک + خود چک
                  await db.delete('account_transactions',
                    where: 'ref_type = ? AND ref_id = ?', whereArgs: ['cheque', cqId]);
                  await db.delete('cheques', where: 'id = ?', whereArgs: [cqId]);
                }
                // v58fix: برگشت تراکنش حساب قدیمی (اگر بود)
                final oldAccountId = row['account_id'] as int?;
                if (oldAccountId != null && oldPaid > 0) {
                  // حذف تراکنش‌های account قبلی برای این خرید
                  await db.delete('account_transactions', where: 'ref_type = ? AND ref_id = ?', whereArgs: ['purchase', id]);
                  // برگشت مبلغ به حساب قدیمی
                  await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?', [oldPaid, now, oldAccountId]);
                }
              }
              final data = {'code': code.text, 'supplier_id': supplierId, 'date': date.text, 'total': grand, 'discount': disc,
                'tax': 0, 'paid': paidAmt, 'invoice_no': invoiceNo.text.isEmpty ? null : invoiceNo.text,
                'notes': notes.text, 'account_id': purchaseAccountId,  // v58fix: ذخیره حساب برداشت
                'created_at': row?['created_at'] as String? ?? now, 'updated_at': now};
              if (isEdit) await db.update('purchases', data, where: 'id = ?', whereArgs: [id]);
              else id = await db.insert('purchases', data);
              // ذخیره اقلام + ورود به انبار (ساخت لایه FIFO)
              for (final it in items) {
                await db.insert('purchase_items', {...it, 'purchase_id': id}..remove('id'));
                final mid = it['material_id'] as int?;
                if (mid != null) {
                  await StockService.stockIn(db, mid, (it['quantity'] as num).toDouble(), it['unit_id'] as int?,
                    (it['unit_price'] as num).toDouble(), refType: 'purchase', refId: id,
                    expiryDate: it['expiry_date'] as String?, notes: 'خرید ${code.text}');
                }
              }
              // اصلاح مانده تأمین‌کننده (بدهی ما = total - paid)
              if (supplierId != null) {
                await db.rawUpdate('UPDATE suppliers SET balance = balance + ? WHERE id = ?', [grand - paidAmt, supplierId]);
              }
              // ثبت پرداخت + تراکنش حساب/صندوق
              if (paidAmt > 0 && supplierId != null) {
                await db.insert('payments', {
                  'code': payCode, 'type': 'payment', 'party_type': 'supplier', 'party_id': supplierId,
                  'ref_type': 'purchase', 'ref_id': id, 'amount': paidAmt, 'method': 'cash',
                  'date': date.text, 'notes': 'پرداخت خرید ${code.text}', 'created_at': now,
                });
                // v58fix: ثبت تراکنش در حساب/صندوق (کاهش موجودی)
                if (purchaseAccountId != null) {
                  final supName = s.supplierById(supplierId)?.name ?? 'تأمین‌کننده';
                  await db.insert('account_transactions', {
                    'account_id': purchaseAccountId, 'type': 'out', 'amount': -paidAmt,
                    'date': date.text, 'ref_type': 'purchase', 'ref_id': id,
                    'counterparty_type': 'supplier', 'counterparty_id': supplierId,
                    'counterparty_name': supName,
                    'notes': 'پرداخت خرید ${code.text}', 'created_at': now,
                  });
                  await db.rawUpdate('UPDATE accounts SET balance = balance - ?, updated_at = ? WHERE id = ?', [paidAmt, now, purchaseAccountId]);
                }
              }
            });
            await s.refreshAll();
            // v75-dev بخش ۳: سند حسابداری خرید (بدهکار موجودی / بستانکار صندوق/تأمین‌کننده)
            if (!isEdit && grand > 0) {
              try {
                String purAccCode = '1010';
                if (purchaseAccountId != null) {
                  final accRows = await DB.query('accounts', where: 'id = ?', whereArgs: [purchaseAccountId], limit: 1);
                  if (accRows.isNotEmpty) {
                    final accType = accRows.first['type'] as String? ?? 'cash';
                    purAccCode = accType == 'bank' ? '1020' : (accType == 'card' ? '1030' : '1010');
                  }
                }
                final creditAmount = grand - paidAmt;
                final supRows = supplierId != null
                  ? await DB.query('suppliers', where: 'id = ?', whereArgs: [supplierId], limit: 1)
                  : <Map<String, dynamic>>[];
                final supName = supRows.isNotEmpty ? supRows.first['name'] as String? : null;
                await LedgerService.purchaseJournal(
                  purchaseId: id, date: date.text, code: code.text,
                  cashPaid: paidAmt, creditAmount: creditAmount,
                  total: grand, discount: disc, supplierName: supName, supplierId: supplierId,
                  accountCode: purAccCode,
                );
              } catch (e) {
                debugPrint('purchaseJournal خطا: $e');
              }
            }
            await _load();
            if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'خرید ذخیره شد و موجودی انبار و حساب به‌روز شد'); }
          } catch (e) {
            if (ctx.mounted) showError(context, '$e');
          }
        }, child: const Text('ذخیره')),
      ],
    )));
  }
  Future<Map<String, dynamic>?> _addItem(BuildContext ctx, Store s) async {
    int? matId; int? unitId;
    final qty = TextEditingController(text: '1'); final price = TextEditingController(); final exp = TextEditingController();
    final formKey = GlobalKey<FormState>();
    return showDialog<Map<String, dynamic>>(context: ctx, builder: (c) => StatefulBuilder(builder: (c, ss) => FormDialog(
      title: const Text('افزودن قلم خرید'),
      content: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        // v48fix3: کادر «مشخصات قلم»
        Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.moduleColors['purchases']!.withOpacity(0.05), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['purchases']!.withOpacity(0.22))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Icon(Icons.shopping_cart_rounded, size: 16, color: AppColors.moduleColors['purchases']),
              const SizedBox(width: 6),
              Text('مشخصات قلم', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.moduleColors['purchases'])),
            ]),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(value: matId, decoration: const InputDecoration(labelText: 'ماده اولیه'), items: s.materials.where((m) => m.type != 'finished').map((m) => DropdownMenuItem(value: m.id, child: Text('${m.name} [${s.categoryName(m.type)}]', style: const TextStyle(fontFamily: 'Vazirmatn')))).toList(), onChanged: (v) {
              ss(() {
                matId = v;
                if (v != null) {
                  unitId = s.materialById(v)?.unitId;
                  // v48fix3: قیمت پیشنهادی از آخرین خرید ماده
                  final mat = s.materialById(v);
                  if (mat != null && price.text.isEmpty && mat.cost > 0) {
                    price.text = mat.cost.toStringAsFixed(0);
                  }
                }
              });
            }),
            // v48fix3: نمایش موجودی فعلی ماده (اگر انتخاب شده)
            if (matId != null) Builder(builder: (_) {
              final mat = s.materialById(matId);
              if (mat == null) return const SizedBox();
              return Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: [
                Icon(Icons.inventory_2_rounded, size: 14, color: mat.stock <= mat.minStock ? AppColors.danger : AppColors.info),
                const SizedBox(width: 4),
                Text('موجودی فعلی: ${H.qty(mat.stock, s.unitName(mat.unitId))}', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: mat.stock <= mat.minStock ? AppColors.danger : AppColors.info)),
              ]));
            }),
            const SizedBox(height: 6),
            DropdownButtonFormField<int>(value: unitId, decoration: const InputDecoration(labelText: 'واحد (عدد/گرم/کیلو)'), items: s.units.map((u) => DropdownMenuItem(value: u.id, child: Text('${u.name} (${u.symbol})'))).toList(), onChanged: (v) => ss(() => unitId = v)),
          ]),
        ),
        // v48fix3: کادر «قیمت و مقدار»
        Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.moduleColors['costing']!.withOpacity(0.05), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['costing']!.withOpacity(0.22))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Icon(Icons.payments_rounded, size: 16, color: AppColors.moduleColors['costing']),
              const SizedBox(width: 6),
              Text('قیمت و مقدار', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.moduleColors['costing'])),
            ]),
            const SizedBox(height: 8),
            formRow([formField('مقدار', qty, validator: H.requiredNum, kb: TextInputType.number), formField('فی واحد', price, validator: H.requiredNum, kb: TextInputType.number)]),
            dateField('تاریخ انقضا', exp),
          ]),
        ),
        // v48fix3: باکس «جمع کل این قلم»
        Builder(builder: (_) {
          final q = H.parseDouble(qty.text) ?? 0;
          final p = H.parseDouble(price.text) ?? 0;
          final lineTotal = q * p;
          return Container(margin: const EdgeInsets.only(bottom: 4), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: AppColors.success.withOpacity(0.10), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.success.withOpacity(0.45), width: 1.2)),
            child: Row(children: [
              Icon(Icons.payments_rounded, size: 18, color: AppColors.success),
              const SizedBox(width: 8),
              Expanded(child: Text('جمع این قلم', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.success.withOpacity(0.85)))),
              Text(H.money(lineTotal), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.success)),
            ]),
          );
        }),
      ])),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('انصراف')),
        ElevatedButton.icon(onPressed: () {
          if (!formKey.currentState!.validate()) return;
          if (matId == null) { showError(ctx, 'ماده اولیه را انتخاب کنید'); return; }
          Navigator.pop(c, {'material_id': matId, 'quantity': H.parseDouble(qty.text) ?? 0, 'unit_id': unitId,
            'unit_price': H.parseDouble(price.text) ?? 0, 'expiry_date': exp.text.isEmpty ? null : exp.text});
        }, icon: const Icon(Icons.add_circle_rounded), label: const Text('افزودن')),
      ],
    )));
  }

  // ---- برگشت از خرید (v65: کل فاکتور، نه جزئی) ----
  Future<void> _purchaseReturn(BuildContext context, Map<String, dynamic> purRow) async {
    final s = context.read<Store>();
    final purId = purRow['id'] as int;
    final items = await DB.query('purchase_items', where: 'purchase_id = ?', whereArgs: [purId]);
    if (items.isEmpty) { showError(context, 'این رسید قلمی برای برگشت ندارد'); return; }
    // v65: برگشت کل فاکتور — همه اقلام با max qty برگشت می‌خورند.
    final selected = <int, double>{};
    for (int i = 0; i < items.length; i++) {
      selected[i] = (items[i]['quantity'] as num).toDouble();
    }
    final reasonCtrl = TextEditingController();
    final purTotalAll = items.fold<double>(0, (sum, it) => sum + ((it['quantity'] as num?)?.toDouble() ?? 0) * ((it['unit_price'] as num?)?.toDouble() ?? 0));
    final purPaid = (purRow['paid'] as num?)?.toDouble() ?? 0;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text('برگشت از خرید ${purRow['code']}'),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        // v65: هشدار — این عمل کل فاکتور خرید را برمی‌گرداند
        Container(padding: const EdgeInsets.all(10), margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.12), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.warning.withOpacity(0.4))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.warning_amber_rounded, size: 20, color: AppColors.warning),
            const SizedBox(width: 8),
            Expanded(child: Text('این عمل کل فاکتور خرید (همه اقلام) را برمی‌گرداند. کالاها از انبار خارج می‌شوند، پول پرداختی به حساب برمی‌گردد و مانده تأمین‌کننده اصلاح می‌شود.',
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.warning, height: 1.5))),
          ])),
        ...items.asMap().entries.map((e) {
          final it = e.value;
          final maxQty = (it['quantity'] as num).toDouble();
          final name = s.materialById(it['material_id'] as int?)?.name ?? 'ماده';
          return formItemTile(
            leading: Icon(Icons.undo_rounded, size: 22, color: AppColors.moduleColors['returns']!),
            title: Text(name, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600)),
            subtitle: Text('برگشت: ${H.qty(maxQty)} × ${H.money(it['unit_price'])} = ${H.money(maxQty * ((it['unit_price'] as num?)?.toDouble() ?? 0))}',
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)),
          );
        }),
        // v65: پنل خلاصه برگشت
        Builder(builder: (_) {
          final returnTotal = selected.entries.fold<double>(0, (sum, e) {
            final up = (items[e.key]['unit_price'] as num?)?.toDouble() ?? 0;
            return sum + e.value * up;
          });
          final ratio = purTotalAll > 0 ? returnTotal / purTotalAll : 0;
          final paidRefundEstimate = purPaid * ratio;
          return Container(margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.warning.withOpacity(0.25))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.warning),
                const SizedBox(width: 6),
                const Text('خلاصه برگشت', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 6),
              _returnSummaryRow('مبلغ برگشتی این بار', H.money(returnTotal)),
              _returnSummaryRow('نسبت از فاکتور', '${(ratio * 100).toStringAsFixed(1)}٪'),
              _returnSummaryRow('برگشت تقریبی پول به حساب', H.money(paidRefundEstimate)),
            ]));
        }),
        const SizedBox(height: 16),
        formField('دلیل برگشت (اختیاری)', reasonCtrl, maxLines: 2),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
        ElevatedButton.icon(onPressed: () {
          if (selected.values.every((q) => q <= 0)) { showError(context, 'هیچ قلم قابل برگشتی وجود ندارد'); return; }
          Navigator.pop(ctx, true);
        }, icon: const Icon(Icons.undo_rounded), label: const Text('ثبت برگشت کل فاکتور')),
      ],
    )));
    if (ok != true) return;
    final retItems = <Map<String, dynamic>>[];
    selected.forEach((i, q) {
      if (q > 0) {
        final it = items[i];
        retItems.add({
          'purchase_item_id': it['id'], 'material_id': it['material_id'], 'description': s.materialById(it['material_id'] as int?)?.name ?? '',
          'quantity': q, 'unit_id': it['unit_id'], 'unit_price': (it['unit_price'] as num).toDouble(),
        });
      }
    });
    try {
      await s.createPurchaseReturn(purId, retItems, reason: reasonCtrl.text.isEmpty ? null : reasonCtrl.text);
      await _load();
      if (context.mounted) showSuccess(context, 'برگشت خرید ثبت شد و کالاها از انبار خارج شد');
    } catch (e) {
      if (context.mounted) showError(context, '$e');
    }
  }
  // v65: سطر خلاصه برگشت (همانند _SalesPageState) — در پنل خلاصه برگشت خرید استفاده می‌شود
  Widget _returnSummaryRow(String label, String value) {
    return Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [
      Expanded(child: Text(label, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F)))),
      Text(value, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF3E2C1A))),
    ]));
  }
}

// ===================== بدهی‌ها و تسویه =====================
class SettlementsPage extends StatefulWidget {
  const SettlementsPage({super.key});
  @override State<SettlementsPage> createState() => _SettlementsPageState();
}
class _SettlementsPageState extends State<SettlementsPage> {
  int _tab = 0; // 0=بدهکاران، 1=طلبکاران
  List<Map<String, dynamic>> _rows = [];
  double _totalDebt = 0;
  bool _loading = true;

  @override void initState() { super.initState(); _load(); }
  // v66fix: به‌جای نمایش کارت‌های شخص، فاکتورهای بدهی‌دار (باقی‌مانده > 0) را به‌صورت
  // کارت جداگانه نمایش می‌دهیم. کلیک روی هر فاکتور → باز کردن همان فاکتور برای تسویه.
  // تب ۰ «بدهی ما» = فاکتورهای خرید با باقی‌مانده > 0 (به تأمین‌کننده بدهکاریم) +
  //                  فاکتورهای فروش با باقی‌مانده > 0 که مشتری آتی است (balance < 0).
  // تب ۱ «طلب ما» = فاکتورهای فروش با باقی‌مانده > 0 (مشتری بدهکار) +
  //                  فاکتورهای خرید با باقی‌مانده > 0 که ما به تأمین‌کننده طلبکاریم (balance < 0).
  Future<void> _load() async {
    try {
      final custOp = _tab == 0 ? '<' : '>';
      final supOp = _tab == 0 ? '>' : '<';
      // فاکتورهای فروش بدهی‌دار از مشتری‌های مطابق
      // v71fix: party_balance را هم select می‌کنیم تا در فاکتور برگشت‌خورده
      // (effectiveTotal = 0) بتوانیم remaining = |party_balance| محاسبه کنیم.
      final sales = await DB.rawQuery(
        "SELECT s.id, s.code, s.date, s.total, s.paid, "
        "COALESCE((SELECT SUM(sr.total) FROM sale_returns sr WHERE sr.sale_id = s.id), 0) AS returns_total, "
        "s.customer_id AS party_id, c.name AS party_name, c.balance AS party_balance, 'customer' AS ptype "
        "FROM sales s LEFT JOIN customers c ON c.id = s.customer_id "
        "WHERE c.is_active = 1 AND c.balance $custOp 0 "
        "ORDER BY s.id DESC LIMIT 100");
      // فاکتورهای خرید بدهی‌دار از تأمین‌کننده‌های مطابق
      final purchases = await DB.rawQuery(
        "SELECT p.id, p.code, p.date, p.total, p.paid, "
        "COALESCE((SELECT SUM(pr.total) FROM purchase_returns pr WHERE pr.purchase_id = p.id), 0) AS returns_total, "
        "p.supplier_id AS party_id, sp.name AS party_name, sp.balance AS party_balance, 'supplier' AS ptype "
        "FROM purchases p LEFT JOIN suppliers sp ON sp.id = p.supplier_id "
        "WHERE sp.is_active = 1 AND sp.balance $supOp 0 "
        "ORDER BY p.id DESC LIMIT 100");
      final all = [...sales, ...purchases];
      // فیلتر: فقط فاکتورهای با باقی‌مانده > 0
      final debtInvoices = <Map<String, dynamic>>[];
      double total = 0;
      for (final inv in all) {
        final t = (inv['total'] as num?)?.toDouble() ?? 0;
        final p = (inv['paid'] as num?)?.toDouble() ?? 0;
        final r = (inv['returns_total'] as num?)?.toDouble() ?? 0;
        final partyBal = (inv['party_balance'] as num?)?.toDouble() ?? 0;
        final effectiveTotal = t - r;
        final effectivePaid = p.clamp(0.0, double.infinity);
        // v71fix: remaining محاسبه:
        // - فاکتور عادی/برگشت جزئی: remaining = effectiveTotal - effectivePaid
        // - فاکتور برگشت‌کامل (effectiveTotal <= 0): remaining = |party_balance|
        //   چون در برگشت کامل، پول (نقدی + چک cleared) نزد ماست و ما به اندازه
        //   آن به مشتری بدهکاریم → |party_balance| = بدهی ما.
        double remaining;
        if (effectiveTotal <= 0.01) {
          // برگشت کامل → remaining = |balance| (بدهی ما)
          remaining = partyBal.abs();
        } else {
          remaining = (effectiveTotal - effectivePaid).clamp(0.0, double.infinity);
        }
        if (remaining > 0.01) {
          // کپی Map تا تغییرات بی‌خطر باشد (mutation روی Map برگشتی از DB ممکن است مشکل‌ساز باشد)
          final copy = Map<String, dynamic>.from(inv);
          copy['remaining'] = remaining;
          copy['effective_total'] = effectiveTotal;
          copy['effective_paid'] = effectivePaid;
          debtInvoices.add(copy);
          total += remaining;
        }
      }
      // مرتب‌سازی بر اساس نام شخص سپس تاریخ
      debtInvoices.sort((a, b) {
        final na = (a['party_name'] as String? ?? '').toLowerCase();
        final nb = (b['party_name'] as String? ?? '').toLowerCase();
        final cmp = na.compareTo(nb);
        if (cmp != 0) return cmp;
        final da = a['date'] as String? ?? '';
        final db = b['date'] as String? ?? '';
        return da.compareTo(db);
      });
      _rows = debtInvoices;
      _totalDebt = total;
    } catch (e) {
      // v66fix: در صورت بروز هر خطا، لیست خالی بگذار تا صفحه هنگ نکند
      _rows = [];
      _totalDebt = 0;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // v51: کلیک کارت → باز کردن صفحه سوابق فاکتور + دکمه تسویه
  // (جریان امن فعلی حفظ می‌شود: تسویه → ذخیره → refreshAll → لیست بازخوانی → صفر)
  Future<void> _openPartyDetail(Map<String, dynamic> p) async {
    final s = context.read<Store>();
    final ptype = p['ptype'] as String;
    final isCustomer = ptype == 'customer';
    final pid = p['id'] as int;
    final balance = (p['balance'] as num).toDouble();
    final isDebtor = balance > 0;
    // v65: خواندن آخرین فاکتورهای این شخص با در نظر گرفتن برگشت‌ها
    // مهم: sale.paid / purchase.paid در store به‌طور خودکار به نسبت برگشت کاهش می‌یابد،
    // پس paid فعلی در DB = مبلغ واقعی پرداخت‌شده (بعد از برگشت). بنابراین:
    //   effectiveTotal = total - returns_total
    //   effectivePaid   = paid  (مقدار فعلی، که در store کاهش یافته)
    //   invRemaining    = effectiveTotal - effectivePaid
    final List<Map<String, dynamic>> invoices = isCustomer
      ? await DB.rawQuery('''
          SELECT s.id, s.code, s.date, s.total, s.paid, s.status,
            COALESCE((SELECT SUM(sr.total) FROM sale_returns sr WHERE sr.sale_id = s.id), 0) AS returns_total
          FROM sales s WHERE s.customer_id = ? ORDER BY s.id DESC LIMIT 20
        ''', [pid])
      : await DB.rawQuery('''
          SELECT p.id, p.code, p.date, p.total, p.paid, p.status,
            COALESCE((SELECT SUM(pr.total) FROM purchase_returns pr WHERE pr.purchase_id = p.id), 0) AS returns_total
          FROM purchases p WHERE p.supplier_id = ? ORDER BY p.id DESC LIMIT 20
        ''', [pid]);
    final List<Map<String, dynamic>> payments = await DB.rawQuery(
      'SELECT code, type, amount, method, date, notes FROM payments WHERE party_type = ? AND party_id = ? ORDER BY id DESC LIMIT 20',
      [ptype, pid]);
    // v65: فاکتورهای بدهی‌دار (باقی‌مانده > 0 با در نظر گرفتن برگشت‌ها) را فیلتر می‌کنیم.
    // effectiveTotal = total - returns_total، effectivePaid = paid (مقدار فعلی که در store کاهش یافته).
    // اگر فقط یک فاکتور بدهی‌دار هست، مستقیم به فاکتور/فرم پرداخت می‌رویم (بدون bottom sheet).
    final debtInvoices = invoices.where((inv) {
      final invTotal = (inv['total'] as num?)?.toDouble() ?? 0;
      final invPaid = (inv['paid'] as num?)?.toDouble() ?? 0;
      final returnsTotal = (inv['returns_total'] as num?)?.toDouble() ?? 0;
      final effectiveTotal = invTotal - returnsTotal;
      final effectivePaid = invPaid.clamp(0.0, double.infinity);
      return (effectiveTotal - effectivePaid) > 0.01;
    }).toList();
    if (debtInvoices.length == 1) {
      // v64: مستقیم به فاکتور بدهی‌دار برو
      final inv = debtInvoices.first;
      final invId = inv['id'] as int;
      if (isCustomer) {
        Navigator.push(context, MaterialPageRoute(builder: (_) => InvoicePreviewPage(saleId: invId, autoOpenPay: true)));
      } else {
        _payFromPurchase(context, s, invId);
      }
      return;
    }

    if (!mounted) return;
    await showModalBottomSheet(context: context, isScrollControlled: true, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        final dirLabel = isDebtor
            ? (isCustomer ? 'دریافت از مشتری' : 'پرداخت به تأمین‌کننده')
            : (isCustomer ? 'پرداخت به مشتری (آتی)' : 'دریافت از تأمین‌کننده');
        return SafeArea(child: Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(isCustomer ? Icons.person : Icons.local_shipping, color: isDebtor ? AppColors.danger : AppColors.success),
            const SizedBox(width: 8),
            Expanded(child: Text(p['name'] as String, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 8),
          Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: (isDebtor ? AppColors.danger : AppColors.success).withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              Icon(isDebtor ? Icons.arrow_downward : Icons.arrow_upward, color: isDebtor ? AppColors.danger : AppColors.success),
              const SizedBox(width: 8),
              Expanded(child: Text('${isDebtor ? "مانده بدهی" : "مانده طلب"}: ${H.money(balance.abs())}\n$dirLabel', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13))),
            ])),
          const SizedBox(height: 16),
          // دکمه بزرگ تسویه — همان جریان امن فعلی
          SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: () {
            Navigator.pop(ctx);
            _settle(p);
          }, icon: const Icon(Icons.account_balance_wallet_rounded), label: const Text('ثبت تسویه / پرداخت', style: TextStyle(fontFamily: 'Vazirmatn')),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.moduleColors['settlements'] ?? AppColors.primary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 12))),
          ),
          const SizedBox(height: 16),
          Text('آخرین فاکتورها', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (invoices.isEmpty)
            const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('فاکتوری ثبت نشده', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Color(0xFF8B7E6A))))
          else ...invoices.map((inv) {
            // v57fix/v65: کلیک روی فاکتور → باز کردن پیش‌نمایش فاکتور + امکان تسویه از همان فاکتور
            final invId = inv['id'] as int?;
            final invPaid = (inv['paid'] as num?)?.toDouble() ?? 0;
            final invTotal = (inv['total'] as num?)?.toDouble() ?? 0;
            // v65: در نظر گرفتن برگشت‌ها — effective_total = total - returns_total
            //      effective_paid = paid (مقدار فعلی که در store به نسبت برگشت کاهش یافته)
            final returnsTotal = (inv['returns_total'] as num?)?.toDouble() ?? 0;
            final effectiveTotal = invTotal - returnsTotal;
            final effectivePaid = invPaid.clamp(0.0, double.infinity);
            final invRemaining = (effectiveTotal - effectivePaid).clamp(0.0, double.infinity);
            final hasDebt = invRemaining > 0.01;
            return ListTile(
              dense: true, contentPadding: EdgeInsets.zero,
              onTap: () {
                if (invId == null) return;
                Navigator.pop(ctx);
                // v57fix: برای مشتری، InvoicePreviewPage را باز کن (شامل دکمه پرداخت/تسویه)
                if (isCustomer) {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => InvoicePreviewPage(saleId: invId)));
                } else {
                  // v63: برای تأمین‌کننده، فرم پرداخت از فاکتور خرید را باز کن
                  _payFromPurchase(context, s, invId);
                }
              },
              leading: Icon(Icons.receipt_long_rounded, size: 20, color: AppColors.moduleColors[isCustomer ? 'sales' : 'purchases']),
              title: Row(children: [
                Expanded(child: Text('فاکتور ${inv['code']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13))),
                if (hasDebt) Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: AppColors.danger.withOpacity(0.15), borderRadius: BorderRadius.circular(6)), child: const Text('بدهی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, fontWeight: FontWeight.w700, color: AppColors.danger))),
                if (returnsTotal > 0.01) Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), margin: const EdgeInsets.only(right: 4), decoration: BoxDecoration(color: AppColors.moduleColors['returns']!.withOpacity(0.15), borderRadius: BorderRadius.circular(6)), child: Text('برگشتی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, fontWeight: FontWeight.w700, color: AppColors.moduleColors['returns']!))),
              ]),
              // v64: subtitle با effective total و باقی‌مانده
              subtitle: Text('${H.toJalali(inv['date'] as String?)} • جمع: ${H.money(effectiveTotal)}${hasDebt ? " • باقی‌مانده: ${H.money(invRemaining)}" : ""}${returnsTotal > 0.01 ? " • برگشتی: ${H.money(returnsTotal)}" : ""}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
              trailing: Text('${H.money(effectivePaid)} پرداخت', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)),
            );
          }),
          const SizedBox(height: 12),
          Text('سوابق پرداخت/دریافت', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (payments.isEmpty)
            const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('پرداختی ثبت نشده', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Color(0xFF8B7E6A))))
          else ...payments.map((pay) => ListTile(dense: true, contentPadding: EdgeInsets.zero,
            leading: Icon(pay['type'] == 'receipt' ? Icons.south_west : Icons.north_east, size: 20, color: pay['type'] == 'receipt' ? AppColors.success : AppColors.danger),
            title: Text('${pay['code']} — ${H.money((pay['amount'] as num?)?.toDouble() ?? 0)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)),
            subtitle: Text('${H.toJalali(pay['date'] as String?)} • ${pay['method'] ?? ''}${pay['notes'] != null && (pay['notes'] as String).isNotEmpty ? " • ${pay['notes']}" : ""}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
          )),
        ])));
      });
  }

  // v63/v65: پرداخت از فاکتور خرید (برای تأمین‌کننده) — مشابه _payFromInvoice در invoice.dart
  // مبلغ پرداختی به purchase.paid اضافه، بدهی تأمین‌کننده کم، و تراکنش حساب ثبت می‌شود.
  // مهم: purchase.paid در store (createPurchaseReturn) به نسبت برگشت کاهش می‌یابد،
  // پس paid فعلی = مبلغ واقعی پرداخت‌شده (بعد از برگشت). فقط effective_total = total - returns_total.
  Future<void> _payFromPurchase(BuildContext context, Store store, int purchaseId) async {
    final rows = await DB.query('purchases', where: 'id = ?', whereArgs: [purchaseId]);
    if (rows.isEmpty) return;
    final pur = rows.first;
    final total = (pur['total'] as num?)?.toDouble() ?? 0;
    final paid = (pur['paid'] as num?)?.toDouble() ?? 0;
    // v65: در نظر گرفتن برگشت‌های خرید — effective_total = total - returns_total
    final returnsRows = await DB.query('purchase_returns', where: 'purchase_id = ?', whereArgs: [purchaseId]);
    final returnsTotal = returnsRows.fold<double>(0, (s, r) => s + ((r['total'] as num?)?.toDouble() ?? 0));
    final effectiveTotal = total - returnsTotal;
    // v65: paid فعلی در store کاهش یافته، پس effective_paid = paid (بدون کسر اضافی)
    final effectivePaid = paid.clamp(0.0, double.infinity);
    final remaining = (effectiveTotal - effectivePaid).clamp(0.0, double.infinity);
    if (remaining <= 0.01) {
      showError(context, 'این فاکتور تسویه شده است');
      return;
    }
    final supplierId = pur['supplier_id'] as int?;
    if (supplierId == null) {
      showError(context, 'فاکتور تأمین‌کننده ندارد');
      return;
    }
    // v66fix: فیلد مبلغ خالی (نه باقی‌مانده) — کاربر مبلغ پرداختی را وارد می‌کند.
    final amount = TextEditingController();
    final notes = TextEditingController(text: 'پرداخت از فاکتور خرید ${pur['code']}');
    String method = 'cash';
    int? accountId = store.accounts.isNotEmpty ? store.accounts.first['id'] as int : null;
    final formKey = GlobalKey<FormState>();
    final supplierName = store.supplierById(supplierId)?.name ?? 'تأمین‌کننده';

    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => AlertDialog(
      title: Text('پرداخت از فاکتور خرید ${pur['code']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
      content: SizedBox(width: double.maxFinite, child: Form(key: formKey, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        // v66fix: کادر خلاصه فاکتور — مبلغ کل، پیش‌پرداخت، باقی‌مانده
        Container(padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: AppColors.moduleColors['purchases']!.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['purchases']!.withOpacity(0.25))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.receipt_long_rounded, color: AppColors.moduleColors['purchases'], size: 18),
              const SizedBox(width: 6),
              Expanded(child: Text('فاکتور ${pur['code']} • $supplierName', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700))),
            ]),
            const SizedBox(height: 8),
            _paySummaryRow('مبلغ کل فاکتور', H.money(effectiveTotal)),
            _paySummaryRow('پرداختی', H.money(effectivePaid), color: AppColors.success),
            _paySummaryRow('باقی‌مانده', H.money(remaining), color: AppColors.danger, bold: true),
          ])),
        TextFormField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مبلغ پرداخت (تومان)', labelStyle: TextStyle(fontFamily: 'Vazirmatn'), hintText: 'مبلغ را وارد کنید'), validator: H.requiredNum),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(value: method, decoration: const InputDecoration(labelText: 'روش پرداخت'),
          items: const [DropdownMenuItem(value: 'cash', child: Text('نقدی')), DropdownMenuItem(value: 'card', child: Text('کارتی')), DropdownMenuItem(value: 'transfer', child: Text('انتقال')), DropdownMenuItem(value: 'cheque', child: Text('چک'))],
          onChanged: (v) => ss(() => method = v ?? 'cash')),
        if (store.accounts.isNotEmpty && method != 'cheque') Padding(padding: const EdgeInsets.only(top: 8), child: DropdownButtonFormField<int>(
          value: accountId,
          decoration: const InputDecoration(labelText: 'حساب/بانک برداشت'),
          items: store.accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['name']} (موجودی: ${H.money((a['balance'] as num?)?.toDouble() ?? 0)})', style: const TextStyle(fontFamily: 'Vazirmatn')))).toList(),
          onChanged: (v) => ss(() => accountId = v),
        )),
        if (method == 'cheque')
          Container(padding: const EdgeInsets.all(8), margin: const EdgeInsets.only(top: 8), decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.08), borderRadius: BorderRadius.circular(8)),
            child: const Row(children: [
              Icon(Icons.info_outline_rounded, size: 16, color: AppColors.warning),
              SizedBox(width: 6),
              Expanded(child: Text('چک به‌صورت «در جریان» ثبت می‌شود و تا وصول، بدهی کاهش نمی‌یابد.', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.warning))),
            ])),
        TextFormField(controller: notes, decoration: const InputDecoration(labelText: 'یادداشت'), maxLines: 2),
      ])))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
        ElevatedButton.icon(onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.check_circle_outline), label: const Text('ثبت پرداخت')),
      ],
    )));
    if (ok != true) return;

    final amt = H.parseDouble(amount.text) ?? 0;
    if (amt <= 0) { showError(context, 'مبلغ معتبر وارد کنید'); return; }
    try {
      final now = DateTime.now().toIso8601String();
      final code = await DB.nextCode('payments', 'PY');
      // v74fix باه ۸ب: شماره چک پرداختی = شماره خرید (purchases.code) تا قابل ردیابی باشد.
      final chqCode = method == 'cheque' ? (pur['code'] as String? ?? await DB.nextCode('cheques', 'CHQ')) : '';
      await DB.transaction((db) async {
        if (method == 'cheque') {
          // v63: چک به‌صورت pending — بدون اثر روی بدهی/حساب
          await db.insert('cheques', {
            'code': chqCode, 'type': 'payment', 'party_type': 'supplier', 'party_id': supplierId, 'party_name': supplierName,
            'amount': amt, 'cheque_no': '', 'bank': '', 'branch': '',
            'issue_date': H.today(), 'due_date': H.today(),
            'status': 'pending', 'sale_id': null, 'purchase_id': purchaseId,
            'notes': notes.text, 'image_path': null, 'created_at': now,
          });
        } else {
          // نقدی/کارتی/انتقال
          await db.insert('payments', {
            'code': code, 'type': 'payment', 'party_type': 'supplier', 'party_id': supplierId,
            'ref_type': 'purchase', 'ref_id': purchaseId, 'amount': amt, 'method': method,
            'date': H.today(), 'notes': notes.text, 'created_at': now,
          });
          // کم کردن بدهی تأمین‌کننده
          await db.rawUpdate('UPDATE suppliers SET balance = balance - ? WHERE id = ?', [amt, supplierId]);
          // اضافه به purchase.paid
          final newPaid = paid + amt;
          await db.rawUpdate('UPDATE purchases SET paid = ?, updated_at = ? WHERE id = ?', [newPaid, now, purchaseId]);
          // تراکنش حساب
          if (accountId != null) {
            await db.insert('account_transactions', {
              'account_id': accountId, 'type': 'out', 'amount': -amt,
              'date': H.today(), 'ref_type': 'purchase', 'ref_id': purchaseId,
              'counterparty_type': 'supplier', 'counterparty_id': supplierId,
              'counterparty_name': supplierName,
              'notes': notes.text.isEmpty ? 'پرداخت خرید ${pur['code']}' : notes.text, 'created_at': now,
            });
            await db.rawUpdate('UPDATE accounts SET balance = balance - ?, updated_at = ? WHERE id = ?', [amt, now, accountId]);
          }
        }
      });
      await store.refreshAll();
      if (context.mounted) showSuccess(context, method == 'cheque' ? 'چک در جریان ثبت شد' : 'پرداخت ${H.money(amt)} ثبت شد و به حساب/بانک متصل شد');
    } catch (e) {
      if (context.mounted) showError(context, '$e');
    }
  }
  // v66fix: سطر خلاصه برای کادر پیش‌پرداخت/باقی‌مانده در فرم پرداخت
  Widget _paySummaryRow(String label, String value, {Color? color, bool bold = false}) {
    return Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [
      Expanded(child: Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: color ?? const Color(0xFF6B5D4F), fontWeight: bold ? FontWeight.w700 : FontWeight.w400))),
      Text(value, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: bold ? FontWeight.w800 : FontWeight.w700, color: color ?? const Color(0xFF3E2C1A))),
    ]));
  }

  Future<void> _settle(Map<String, dynamic> p) async {
    final s = context.read<Store>();
    final balance = (p['balance'] as num).toDouble();
    final isDebtor = balance > 0;
    final amount = TextEditingController(text: balance.abs().toStringAsFixed(0));
    final date = TextEditingController(text: H.today());
    final notes = TextEditingController(text: 'تسویه حساب');
    final formKey = GlobalKey<FormState>();
    String mType = 'cash';
    int? settleAccountId;  // v48fix5: حسابی که تسویه به آن وصل می‌شود
    // v63: فیلدهای چک (وقتی روش «چک» انتخاب شود)
    final chequeNoCtrl = TextEditingController();
    final chequeDueDateCtrl = TextEditingController(text: H.today());
    String? chequeBank = s.bankNames.isNotEmpty ? s.bankNames.first : null;
    final ptype = p['ptype'] as String;
    final isCustomer = ptype == 'customer';
    final payType = isDebtor ? (isCustomer ? 'receipt' : 'payment') : (isCustomer ? 'payment' : 'receipt');
    final dirLabel = isDebtor
        ? (isCustomer ? 'دریافت از مشتری' : 'پرداخت به تأمین‌کننده')
        : (isCustomer ? 'پرداخت به مشتری (آتی)' : 'دریافت از تأمین‌کننده');

    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text('تسویه: ${p['name']}'),
      content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: (isDebtor ? AppColors.danger : AppColors.success).withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            Icon(isDebtor ? Icons.arrow_downward : Icons.arrow_upward, color: isDebtor ? AppColors.danger : AppColors.success),
            const SizedBox(width: 8),
            Expanded(child: Text('${isDebtor ? "مانده بدهی" : "مانده طلب"}: ${H.money(balance.abs())}\n$dirLabel', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13))),
          ])),
        formField('مبلغ تسویه (ت)', amount, kb: TextInputType.number, validator: H.requiredNum),
        DropdownButtonFormField<String>(value: mType, decoration: const InputDecoration(labelText: 'روش پرداخت'), items: const [
          DropdownMenuItem(value: 'cash', child: Text('نقدی')), DropdownMenuItem(value: 'card', child: Text('کارتی')),
          DropdownMenuItem(value: 'transfer', child: Text('انتقال')), DropdownMenuItem(value: 'cheque', child: Text('چک')),
        ], onChanged: (v) => ss(() => mType = v ?? 'cash')),
        // v63: وقتی روش «چک» است، فیلدهای چک نمایش داده می‌شود و چک به‌صورت pending ثبت می‌شود
        // (نه به‌صورت نقدی که قبلاً اشتباه بود — مبلغ چک نباید به حساب اضافه و بدهی کم شود).
        if (mType == 'cheque') ...[
          formField('شماره چک', chequeNoCtrl, kb: TextInputType.number),
          DropdownButtonFormField<String>(
            value: chequeBank,
            decoration: const InputDecoration(labelText: 'بانک'),
            items: s.bankNames.map((b) => DropdownMenuItem(value: b, child: Text(b))).toList(),
            onChanged: (v) => ss(() => chequeBank = v),
          ),
          dateField('سررسید چک', chequeDueDateCtrl),
          Container(padding: const EdgeInsets.all(8), margin: const EdgeInsets.only(top: 4), decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.08), borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.warning),
              const SizedBox(width: 6),
              Expanded(child: Text('چک در وضعیت «در جریان» ثبت می‌شود و تا وصول، بدهی/طرف حساب کاهش نمی‌یابد.', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.warning))),
            ])),
        ] else ...[
        dateField('تاریخ', date),
        // v48fix5: انتخاب حساب (صندوق) برای اتصال تسویه به حساب‌ها
        if (s.accounts.isNotEmpty) DropdownButtonFormField<int>(
          value: settleAccountId ?? s.accounts.first['id'] as int,
          decoration: const InputDecoration(labelText: 'حساب/صندوق'),
          items: s.accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['name']} (${H.money((a['balance'] as num?)?.toDouble() ?? 0)})'))).toList(),
          onChanged: (v) => ss(() => settleAccountId = v),
        ),
        ],
        formField('یادداشت', notes, maxLines: 2),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton.icon(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final amt = H.parseDouble(amount.text) ?? 0;
          if (amt <= 0) { showError(context, 'مبلغ معتبر وارد کنید'); return; }
          if (mType == 'cheque' && chequeNoCtrl.text.trim().isEmpty) { showError(context, 'شماره چک را وارد کنید'); return; }
          if (mType == 'cheque' && chequeDueDateCtrl.text.isEmpty) { showError(context, 'سررسید چک را وارد کنید'); return; }
          final now = DateTime.now().toIso8601String();
          final code = await DB.nextCode('payments', payType == 'receipt' ? 'RC' : 'PY');
          // v74fix باه ۸ب: کد چک تسویه = کد payment برای ردیابی (در تسویه عمومی، فاکتور متصل نیست).
          final chqCode = mType == 'cheque' ? code : '';
          try {
            await DB.transaction((db) async {
              if (mType == 'cheque') {
                // v63: ثبت چک به‌صورت pending — بدون اثر روی balance یا account
                // (چک هنوز نقد نشده، پس بدهی/طلب کاهش نمی‌یابد).
                // این رفع مشکل قبلی بود که مبلغ چک به payments/account اضافه و
                // بدهی کم می‌شد (مبلغ تسویه را بیشتر می‌کرد).
                await db.insert('cheques', {
                  'code': chqCode,
                  'type': payType, // receipt (دریافتی از مشتری) یا payment (پرداخت به تأمین‌کننده)
                  'party_type': ptype, 'party_id': p['id'], 'party_name': p['name'],
                  'amount': amt, 'cheque_no': chequeNoCtrl.text.trim(), 'bank': chequeBank ?? '', 'branch': '',
                  'issue_date': date.text, 'due_date': chequeDueDateCtrl.text,
                  'status': 'pending',
                  'sale_id': null, 'purchase_id': null,
                  'notes': notes.text.isEmpty ? 'تسویه با چک' : notes.text, 'image_path': null,
                  'created_at': now,
                });
              } else {
                // روش‌های نقدی/کارتی/انتقال — همانند قبل
                await db.insert('payments', {
                  'code': code, 'type': payType, 'party_type': ptype, 'party_id': p['id'],
                  'ref_type': 'settlement', 'amount': amt, 'method': mType,
                  'date': date.text, 'notes': notes.text, 'created_at': now,
                });
                final delta = isDebtor ? -amt : amt;
                await db.rawUpdate('UPDATE ${isCustomer ? 'customers' : 'suppliers'} SET balance = balance + ? WHERE id = ?', [delta, p['id']]);
                // v48fix5: ثبت تراکنش در حساب/صندوق (اگر حسابی انتخاب شده)
                final accId = settleAccountId ?? (s.accounts.isNotEmpty ? s.accounts.first['id'] as int : null);
                if (accId != null) {
                  await db.insert('account_transactions', {
                    'account_id': accId,
                    'type': payType == 'receipt' ? 'in' : 'out',
                    'amount': payType == 'receipt' ? amt : -amt,
                    'date': date.text,
                    'ref_type': 'settlement',
                    'counterparty_type': ptype,
                    'counterparty_id': p['id'],
                    'counterparty_name': p['name'],
                    'notes': notes.text.isEmpty ? 'تسویه حساب' : notes.text,
                    'created_at': now,
                  });
                  await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?',
                    [payType == 'receipt' ? amt : -amt, now, accId]);
                }
              }
            });
            await s.refreshAll();
            await _load();
            if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, mType == 'cheque' ? 'چک در جریان ثبت شد (پس از وصول، بدهی/طلب اصلاح می‌شود)' : 'تسویه ثبت شد و به حساب اصلاح شد'); }
          } catch (e) { if (ctx.mounted) showError(context, '$e'); }
        }, icon: const Icon(Icons.check_circle_outline), label: Text(mType == 'cheque' ? 'ثبت چک' : 'ثبت تسویه')),
      ],
    )));
  }

  @override Widget build(BuildContext context) {
    // v66fix: totalDebt = مجموع باقی‌مانده فاکتورها (محاسبه در _load)
    final totalDebt = _totalDebt;
    return Scaffold(
      appBar: AppBar(title: const Text('بدهی‌ها و تسویه')),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: SlidingTabSelector(
          index: _tab,
          labels: const ['بدهی ما (پرداخت)', 'طلب ما (دریافت)'],
          colors: const [AppColors.danger, AppColors.success],
          onChanged: (i) { setState(() { _tab = i; _loading = true; }); _load(); },
        )),
        if (!_loading && _rows.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [
          Icon(_tab == 0 ? Icons.trending_down : Icons.trending_up, color: _tab == 0 ? AppColors.danger : AppColors.success, size: 18),
          const SizedBox(width: 6),
          Text('${_tab == 0 ? "جمع بدهی‌های ما" : "جمع طلب‌های ما"}: ${H.money(totalDebt)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700)),
        ])),
        const SizedBox(height: 8),
        if (!_loading && _rows.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: AppColors.info.withOpacity(0.08), borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            const Icon(Icons.info_outline_rounded, size: 14, color: AppColors.info),
            const SizedBox(width: 6),
            Expanded(child: const Text('برای تسویه، روی فاکتور موردنظر بزنید.', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: AppColors.info))),
          ]))),
        const SizedBox(height: 8),
        Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _rows.isEmpty
            ? EmptyState(message: _tab == 0 ? 'بدهی فعلی ندارید' : 'طلب فعلی ندارید', icon: Icons.account_balance_wallet_rounded)
            : ListView.builder(padding: const EdgeInsets.all(16), itemCount: _rows.length, itemBuilder: (_, i) {
                final inv = _rows[i];
                final isCustomer = inv['ptype'] == 'customer';
                final invId = inv['id'] as int;
                final code = inv['code'] as String? ?? '';
                final date = inv['date'] as String? ?? '';
                final partyName = inv['party_name'] as String? ?? '-';
                final effectiveTotal = (inv['effective_total'] as num?)?.toDouble() ?? 0;
                final effectivePaid = (inv['effective_paid'] as num?)?.toDouble() ?? 0;
                final remaining = (inv['remaining'] as num?)?.toDouble() ?? 0;
                final returnsTotal = (inv['returns_total'] as num?)?.toDouble() ?? 0;
                final invTypeLabel = isCustomer ? 'فاکتور فروش' : 'رسید خرید';
                final accent = isCustomer ? AppColors.moduleColors['sales']! : AppColors.moduleColors['purchases']!;
                // v66fix: کلیک روی فاکتور → باز کردن همان فاکتور برای تسویه
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: accent.withOpacity(0.25), width: 1)),
                  child: InkWell(
                    onTap: () async {
                      final s = context.read<Store>();
                      if (isCustomer) {
                        // v68fix: از تب «طلب ما»، فرم پرداخت خودکار باز می‌شود
                        Navigator.push(context, MaterialPageRoute(builder: (_) => InvoicePreviewPage(saleId: invId, autoOpenPay: true)));
                      } else {
                        await _payFromPurchase(context, s, invId);
                        if (mounted) { setState(() { _loading = true; }); await _load(); }
                      }
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        CircleAvatar(backgroundColor: accent.withOpacity(0.12), radius: 16, child: Icon(isCustomer ? Icons.person : Icons.local_shipping, size: 18, color: accent)),
                        const SizedBox(width: 8),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('$invTypeLabel $code', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700)),
                          Text(partyName, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
                        ])),
                        Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: AppColors.danger.withOpacity(0.12), borderRadius: BorderRadius.circular(6)),
                          child: Text('باقی: ${H.money(remaining)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.danger))),
                      ]),
                      const SizedBox(height: 6),
                      Row(children: [
                        Text(H.toJalali(date), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
                        const Spacer(),
                        Text('جمع: ${H.money(effectiveTotal)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF6B5D4F))),
                        const SizedBox(width: 8),
                        Text('پرداخت: ${H.money(effectivePaid)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: AppColors.success, fontWeight: FontWeight.w600)),
                        if (returnsTotal > 0.01) ...[
                          const SizedBox(width: 8),
                          Text('برگشت: ${H.money(returnsTotal)}', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: AppColors.moduleColors['returns'])),
                        ],
                      ]),
                    ])),
                  ),
                );
              })),
      ]),
    );
  }
}

// ===================== v48fix3: چک‌های دریافتی/پرداختی =====================
class ChequesPage extends StatefulWidget {
  const ChequesPage({super.key});
  @override State<ChequesPage> createState() => _ChequesPageState();
}
class _ChequesPageState extends State<ChequesPage> {
  int _tab = 0; // 0=دریافتی، 1=پرداختی، 2=بایگانی
  String _statusFilter = 'all';
  static const _statuses = ['all', 'pending', 'cleared', 'bounced', 'cancelled'];
  static const _statusLabels = {'all': 'همه', 'pending': 'در جریان', 'cleared': 'وصول‌شده', 'bounced': 'برگشتی', 'cancelled': 'باطل'};
  static const _statusColors = {'all': AppColors.primary, 'pending': AppColors.warning, 'cleared': AppColors.success, 'bounced': AppColors.danger, 'cancelled': AppColors.info};

  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    final all = _tab == 0 ? s.receiptCheques : (_tab == 1 ? s.paymentCheques : s.archivedCheques);
    final list = _statusFilter == 'all' ? all : all.where((c) => c['status'] == _statusFilter).toList();
    // آمار
    final total = list.fold<double>(0, (sum, c) => sum + (c['amount'] as num).toDouble());
    final pending = all.where((c) => c['status'] == 'pending').fold<double>(0, (sum, c) => sum + (c['amount'] as num).toDouble());
    return Scaffold(
      appBar: AppBar(title: const Text('چک‌ها')),
      body: Column(children: [
        // سوییچ دریافتی/پرداختی/بایگانی
        Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: Row(children: [
          Expanded(child: _tabBtn('دریافتی', _tab == 0, AppColors.moduleColors['cheques']!, () => setState(() => _tab = 0))),
          const SizedBox(width: 6),
          Expanded(child: _tabBtn('پرداختی', _tab == 1, AppColors.moduleColors['purchases']!, () => setState(() => _tab = 1))),
          const SizedBox(width: 6),
          Expanded(child: _tabBtn('بایگانی', _tab == 2, AppColors.info, () => setState(() => _tab = 2))),
        ])),
        // فیلتر وضعیت
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), child: SizedBox(height: 36, child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: _statuses.length, separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final st = _statuses[i];
            final active = _statusFilter == st;
            final color = _statusColors[st]!;
            return ChoiceChip(label: Text(_statusLabels[st]!, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: active ? Colors.white : color)),
              selected: active, selectedColor: color, backgroundColor: color.withOpacity(0.1), side: BorderSide(color: color.withOpacity(0.3)),
              onSelected: (_) => setState(() => _statusFilter = st));
          },
        ))),
        // آمار
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('جمع ${_statusFilter == 'all' ? 'همه' : _statusLabels[_statusFilter]!}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
            Text(H.money(total), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700, color: _statusColors[_statusFilter])),
          ])),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('در جریان (همه)', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
            Text(H.money(pending), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.warning)),
          ])),
        ])))),
        // لیست چک‌ها
        Expanded(child: list.isEmpty
          ? EmptyState(message: 'چکی در این دسته ثبت نشده', actionLabel: 'افزودن', onAction: () => _edit(context, s))
          : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 8, 12, 80), itemCount: list.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, i) {
                final c = list[i];
                final status = c['status'] as String? ?? 'pending';
                final stColor = _statusColors[status]!;
                final stLabel = _statusLabels[status]!;
                final dueDate = c['due_date'] as String? ?? '-';
                final issueDate = c['issue_date'] as String?;
                return Card(
                  child: InkWell(
                    onTap: () => _edit(context, s, existing: c),
                    borderRadius: BorderRadius.circular(AppSizes.radius),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(children: [
                        CircleAvatar(backgroundColor: stColor.withOpacity(0.12), child: Icon(Icons.account_balance_wallet_rounded, color: stColor)),
                        const SizedBox(width: 10),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c['party_name'] as String? ?? '—', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)),
                          Text('چک ${c['cheque_no'] ?? '-'} • ${c['bank'] ?? '-'}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
                          Text('سررسید: ${H.faDigits(dueDate)}${issueDate != null ? " • صدور: ${H.faDigits(issueDate)}" : ""}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
                        ])),
                        const SizedBox(width: 8),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(H.money((c['amount'] as num).toDouble()), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.moduleColors['cheques'])),
                          Container(margin: const EdgeInsets.only(top: 4), padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: stColor.withOpacity(0.12), borderRadius: BorderRadius.circular(12), border: Border.all(color: stColor.withOpacity(0.3), width: 0.8)),
                            child: Text(stLabel, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: stColor))),
                        ]),
                        if (status == 'pending') ...[
                          const SizedBox(width: 6),
                          PopupMenuButton<String>(icon: const Icon(Icons.more_vert, size: 20), tooltip: 'تغییر وضعیت',
                            onSelected: (v) async {
                              if (v == 'cleared') {
                                // v48fix7: وصول چک → ابتدا حساب را از کاربر بپرس
                                await _settleChequeWithAccount(context, s, c);
                              } else {
                                await s.setChequeStatus(c['id'] as int, v);
                              }
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(value: 'cleared', child: Text('وصول شد')),
                              const PopupMenuItem(value: 'bounced', child: Text('برگشت خورد')),
                              const PopupMenuItem(value: 'cancelled', child: Text('باطل شد')),
                            ],
                          ),
                        ] else if (status != 'pending' && _tab != 2) ...[
                          // v74fix باه ۴: چک وصول/برگشتی/باطل فقط قابل بایگانی است (نه ویرایش status).
                          const SizedBox(width: 6),
                          IconButton(
                            icon: Icon(Icons.archive_outlined, size: 20, color: AppColors.moduleColors['cheques']!.withOpacity(0.7)),
                            tooltip: 'بایگانی چک',
                            onPressed: () async {
                              try {
                                await s.archiveCheque(c['id'] as int);
                                if (context.mounted) showSuccess(context, 'چک به بایگانی منتقل شد');
                              } catch (e) {
                                if (context.mounted) showError(context, e.toString().replaceFirst('Exception: ', ''));
                              }
                            },
                          ),
                        ] else if (_tab == 2) ...[
                          // تب بایگانی: دکمه خروج از بایگانی
                          const SizedBox(width: 6),
                          IconButton(
                            icon: Icon(Icons.unarchive_outlined, size: 20, color: AppColors.success),
                            tooltip: 'خروج از بایگانی',
                            onPressed: () async {
                              await s.unarchiveCheque(c['id'] as int);
                              if (context.mounted) showSuccess(context, 'چک از بایگانی خارج شد');
                            },
                          ),
                        ],
                      ]),
                    ),
                  ),
                );
              })),
      ]),
      floatingActionButton: LabeledFAB(label: 'چک جدید', icon: Icons.add, onPressed: () => _edit(context, s)),
    );
  }
  Widget _tabBtn(String label, bool active, Color color, VoidCallback onTap) {
    return GestureDetector(onTap: onTap, child: Container(padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(color: active ? color : color.withOpacity(0.08), borderRadius: BorderRadius.circular(10),
        border: Border.all(color: active ? color : color.withOpacity(0.3), width: 1.2)),
      child: Center(child: Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: active ? Colors.white : color))),
    ));
  }

  // v48fix7: وصول چک با انتخاب حساب (در popup سریع)
  Future<void> _settleChequeWithAccount(BuildContext context, Store s, Map<String, dynamic> cheque) async {
    if (s.accounts.isEmpty) {
      showError(context, 'ابتدا یک حساب بسازید');
      return;
    }
    int? accId = s.accounts.first['id'] as int;
    await showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text('وصول چک ${cheque['code']}'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('مبلغ: ${H.money((cheque['amount'] as num?)?.toDouble() ?? 0)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700))),
        Padding(padding: const EdgeInsets.only(bottom: AppSizes.fieldSpacing), child: DropdownButtonFormField<int>(
          value: accId,
          decoration: const InputDecoration(labelText: 'حساب/صندوق وصول'),
          items: s.accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['name']} (${H.money((a['balance'] as num?)?.toDouble() ?? 0)})', style: const TextStyle(fontFamily: 'Vazirmatn')))).toList(),
          onChanged: (v) => ss(() => accId = v),
        )),
        const Text('با ثبت، مبلغ به این حساب اضافه و مانده طرف حساب اصلاح می‌شود.', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          await s.setChequeStatus(cheque['id'] as int, 'cleared', accountId: accId);
          if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'چک وصول شد و به حساب نشست'); }
        }, child: const Text('وصول')),
      ],
    )));
  }

  Future<void> _edit(BuildContext context, Store s, {Map<String, dynamic>? existing}) async {
    final type = existing?['type'] as String? ?? (_tab == 0 ? 'receipt' : 'payment');
    // v74fix باه ۴: اگر چک قبلاً وصول (cleared) شده، تغییر وضعیت غیرفعال است.
    final bool isClearedExisting = existing?['status'] == 'cleared';
    final partyName = TextEditingController(text: existing?['party_name'] as String? ?? '');
    final amount = TextEditingController(text: existing != null ? (existing['amount'] as num).toDouble().toStringAsFixed(0) : '');
    final chequeNo = TextEditingController(text: existing?['cheque_no'] as String? ?? '');
    final bank = TextEditingController(text: existing?['bank'] as String? ?? '');
    final issueDate = TextEditingController(text: existing?['issue_date'] as String? ?? H.today());
    final dueDate = TextEditingController(text: existing?['due_date'] as String? ?? H.today());
    final notes = TextEditingController(text: existing?['notes'] as String? ?? '');
    String status = existing?['status'] as String? ?? 'pending';
    int? partyId = existing?['party_id'] as int?;
    String partyType = existing?['party_type'] as String? ?? (_tab == 0 ? 'customer' : 'supplier');
    int? clearAccountId;  // v48fix5: حسابی که چک به آن وصول می‌شود
    final formKey = GlobalKey<FormState>();
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(existing == null ? 'چک جدید' : 'ویرایش چک'),
      content: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        // نوع چک
        DropdownButtonFormField<String>(value: type, decoration: const InputDecoration(labelText: 'نوع چک'), items: const [
          DropdownMenuItem(value: 'receipt', child: Text('دریافتی (از مشتری)')),
          DropdownMenuItem(value: 'payment', child: Text('پرداختی (به تأمین‌کننده)')),
        ], onChanged: (v) => ss(() { partyType = v == 'receipt' ? 'customer' : 'supplier'; })),
        formField('نام طرف حساب', partyName, validator: H.required, hint: 'نام مشتری یا تأمین‌کننده'),
        formField('مبلغ چک (ت)', amount, validator: H.requiredNum, kb: TextInputType.number),
        formRow([formField('شماره چک', chequeNo), formField('بانک', bank)]),
        formRow([
          fieldCell(JalaliDatePicker(initialDate: issueDate.text, label: 'تاریخ صدور', onChanged: (v) => issueDate.text = v)),
          fieldCell(JalaliDatePicker(initialDate: dueDate.text, label: 'تاریخ سررسید', onChanged: (v) => dueDate.text = v)),
        ]),
        formField('توضیحات (اختیاری)', notes, maxLines: 1),
        // v74fix باه ۴: اگر چک قبلاً وصول (cleared) شده، تغییر وضعیت غیرفعال است.
        // فقط قابل بایگانی (از صفحه اصلی). در ویرایش فقط سایر فیلدها قابل تغییر.
        DropdownButtonFormField<String>(
          value: status,
          decoration: const InputDecoration(labelText: 'وضعیت'),
          items: isClearedExisting ? const [
            DropdownMenuItem(value: 'cleared', child: Text('وصول‌شده (قفل)')),
          ] : const [
            DropdownMenuItem(value: 'pending', child: Text('در جریان')),
            DropdownMenuItem(value: 'cleared', child: Text('وصول‌شده')),
            DropdownMenuItem(value: 'bounced', child: Text('برگشتی')),
            DropdownMenuItem(value: 'cancelled', child: Text('باطل')),
          ],
          onChanged: isClearedExisting ? null : (v) => ss(() => status = v ?? 'pending'),
        ),
        if (isClearedExisting) ...[
          const SizedBox(height: 4),
          Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              Icon(Icons.lock_outline, size: 16, color: AppColors.warning),
              const SizedBox(width: 6),
              Expanded(child: Text('چک وصول‌شده قابل تغییر وضعیت نیست. برای بایگانی از لیست چک‌ها اقدام کنید.',
                style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.warning))),
            ])),
        ],
        // v48fix5: انتخاب حساب برای وصول (وقتی وضعیت = cleared)
        if (status == 'cleared') ...[
          const SizedBox(height: 4),
          Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: AppColors.success.withOpacity(0.08), borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.account_balance_rounded, size: 16, color: AppColors.success),
                const SizedBox(width: 6),
                Text('وصول به حساب', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.success)),
              ]),
              const SizedBox(height: 6),
              DropdownButtonFormField<int>(
                value: clearAccountId,
                decoration: const InputDecoration(labelText: 'حساب/صندوق وصول'),
                items: s.accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['name']} (${H.money((a['balance'] as num?)?.toDouble() ?? 0)})', style: const TextStyle(fontFamily: 'Vazirmatn')))).toList(),
                onChanged: (v) => ss(() => clearAccountId = v),
                validator: (v) => v == null ? 'حساب را انتخاب کنید' : null,
              ),
              Text('با ثبت، مبلغ به موجودی این حساب اضافه/کسر و مانده طرف حساب اصلاح می‌شود.',
                style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
            ]),
          ),
        ],
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final amt = H.parseDouble(amount.text) ?? 0;
          final code = existing == null ? await DB.nextCode('cheques', 'CHQ') : existing['code'] as String?;
          final oldStatus = existing?['status'] as String? ?? 'pending';
          final data = {
            'code': code, 'type': type, 'party_type': partyType, 'party_id': partyId, 'party_name': partyName.text,
            'amount': amt, 'cheque_no': chequeNo.text, 'bank': bank.text, 'branch': '',
            'issue_date': issueDate.text, 'due_date': dueDate.text, 'status': status,
            'notes': notes.text.isEmpty ? null : notes.text, 'image_path': null,
          };
          if (existing == null) {
            await s.addCheque(data);
          } else {
            // v48fix5: اگر وضعیت تغییر کرده، از setChequeStatus استفاده کن (تراکنش مالی ثبت می‌شود)
            if (oldStatus != status) {
              await s.setChequeStatus(existing['id'] as int, status, accountId: clearAccountId);
            } else {
              await s.updateCheque({...data, 'id': existing['id']});
            }
          }
          if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, status == 'cleared' && oldStatus != 'cleared' ? 'چک وصول شد و به حساب/مانده اصلاح شد' : 'ذخیره شد'); }
        }, child: const Text('ذخیره')),
      ],
    )));
  }
}

// v48fix5: صفحه حساب‌ها و صندوق — مدیریت حساب‌های نقدی، جابجایی بین حساب‌ها و تراکنش‌ها
class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key});
  @override State<AccountsPage> createState() => _AccountsPageState();
}
class _AccountsPageState extends State<AccountsPage> {
  int? _selectedAccountId;
  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    final accs = s.accounts;
    if (_selectedAccountId == null && accs.isNotEmpty) _selectedAccountId = accs.first['id'] as int;
    return Scaffold(
      appBar: AppBar(title: const Text('حساب‌ها و صندوق'), actions: [
        // v48fix7: مدیریت حساب‌های بسته‌شده
        IconButton(icon: const Icon(Icons.folder_off_outlined), tooltip: 'حساب‌های بسته', onPressed: () => _showClosedAccounts(context, s)),
      ]),
      body: Column(children: [
        // ---- مجموع موجودی همه حساب‌ها ----
        Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: AppColors.moduleColors['accounts']!.withOpacity(0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.moduleColors['accounts']!.withOpacity(0.3))),
          child: Row(children: [
            Icon(Icons.savings_rounded, color: AppColors.moduleColors['accounts'], size: 26),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('مجموع موجودی همه حساب‌ها', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
              Text(H.money(s.totalAccountsBalance), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.moduleColors['accounts'])),
            ])),
            const SizedBox(width: 8),
            Text('${H.num(accs.length)} حساب', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.moduleColors['accounts']!.withOpacity(0.8))),
          ]),
        )),
        // ---- لیست حساب‌ها (horizontal) ----
        SizedBox(height: 92, child: ListView.separated(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 6, 12, 6), itemCount: accs.length + 1, separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            if (i == accs.length) {
              return InkWell(onTap: () => _editAccount(context, s), borderRadius: BorderRadius.circular(12),
                child: Container(width: 110, decoration: BoxDecoration(color: AppColors.moduleColors['accounts']!.withOpacity(0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.moduleColors['accounts']!.withOpacity(0.4), width: 1.2)),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.add_circle_rounded, color: AppColors.moduleColors['accounts'], size: 28),
                    SizedBox(height: 4),
                    Text('افزودن حساب', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.moduleColors['accounts'])),
                  ]),
                ));
            }
            final a = accs[i];
            final selected = a['id'] == _selectedAccountId;
            final balance = (a['balance'] as num?)?.toDouble() ?? 0;
            final typeLabel = a['type'] == 'cash' ? 'صندوق' : (a['type'] == 'bank' ? 'بانک' : 'کارت');
            return InkWell(onTap: () => setState(() => _selectedAccountId = a['id'] as int),
              onLongPress: () => _showAccountContextMenu(context, s, a),
              borderRadius: BorderRadius.circular(12),
              child: Container(width: 130, padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: selected ? AppColors.moduleColors['accounts']!.withOpacity(0.14) : (Theme.of(context).brightness == Brightness.dark ? const Color(0xFF2A211A) : Colors.white),
                  borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.moduleColors['accounts']!.withOpacity(selected ? 0.6 : 0.25), width: selected ? 1.5 : 1.0)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(a['type'] == 'cash' ? Icons.point_of_sale_rounded : (a['type'] == 'bank' ? Icons.account_balance_rounded : Icons.credit_card_rounded),
                      size: 16, color: AppColors.moduleColors['accounts']),
                    const SizedBox(width: 4),
                    Expanded(child: Text(a['name'] as String, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis)),
                    // v51: دکمه واضح ویرایش/حذف روی هر کارت حساب
                    SizedBox(width: 24, height: 24, child: PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      iconSize: 16,
                      icon: const Icon(Icons.more_vert_rounded, color: Color(0xFF8B7E6A)),
                      onSelected: (v) async {
                        if (v == 'edit') {
                          _editAccount(context, s, existing: a);
                        } else if (v == 'close') {
                          if (await ConfirmDialog.show(context, message: 'بستن این حساب؟ از لیست فعال حذف می‌شود ولی سابقه حفظ می‌شود.') == true) {
                            try { await s.closeAccount(a['id'] as int); if (context.mounted) showSuccess(context, 'حساب بسته شد'); }
                            catch (e) { if (context.mounted) showError(context, '$e'); }
                          }
                        } else if (v == 'delete') {
                          if (await ConfirmDialog.show(context, message: 'حذف دائمی این حساب؟ فقط اگر موجودی صفر و تراکنشی ندارد.') == true) {
                            try { await s.deleteAccount(a['id'] as int); if (context.mounted) showSuccess(context, 'حذف شد'); }
                            catch (e) { if (context.mounted) showError(context, '$e'); }
                          }
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'edit', child: Row(children: [Icon(Icons.edit_outlined, color: AppColors.primary, size: 18), SizedBox(width: 8), Text('ویرایش', style: TextStyle(fontFamily: 'Vazirmatn'))])),
                        const PopupMenuItem(value: 'close', child: Row(children: [Icon(Icons.folder_off_outlined, color: AppColors.warning, size: 18), SizedBox(width: 8), Text('بستن حساب', style: TextStyle(fontFamily: 'Vazirmatn'))])),
                        const PopupMenuItem(value: 'delete', child: Row(children: [Icon(Icons.delete_outline, color: AppColors.danger, size: 18), SizedBox(width: 8), Text('حذف حساب', style: TextStyle(fontFamily: 'Vazirmatn'))])),
                      ],
                    )),
                  ]),
                  const Spacer(),
                  Text(typeLabel, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, color: Color(0xFF8B7E6A))),
                  const SizedBox(height: 2),
                  Text(H.money(balance), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w800, color: balance >= 0 ? AppColors.success : AppColors.danger), maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
            );
          },
        )),
        // ---- دکمه‌های عملیات ----
        Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 4), child: Row(children: [
          Expanded(child: _opBtn('واریز وجه', Icons.add_circle_rounded, AppColors.success, () => _manualMove(context, s, isIn: true))),
          const SizedBox(width: 6),
          Expanded(child: _opBtn('برداشت وجه', Icons.remove_circle_rounded, AppColors.warning, () => _manualMove(context, s, isIn: false))),
          const SizedBox(width: 6),
          Expanded(child: _opBtn('انتقال بین حساب‌ها', Icons.swap_horiz_rounded, AppColors.primary, () => _transfer(context, s))),
        ])),
        // ---- تراکنش‌های حساب انتخاب‌شده ----
        Builder(builder: (_) {
          final selName = _selectedAccountId == null ? '' : (accs.firstWhere((a) => a['id'] == _selectedAccountId, orElse: () => <String, dynamic>{})['name'] ?? '');
          return SectionTitle(title: _selectedAccountId == null ? 'تراکنش‌ها' : 'تراکنش‌های $selName',
            action: AddCircleButton(tooltip: 'واریز', onPressed: () => _manualMove(context, s, isIn: true)));
        }),
        Expanded(child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _selectedAccountId == null ? Future.value([]) : s.accountTransactions(_selectedAccountId!),
          builder: (ctx, snap) {
            final list = snap.data ?? [];
            if (list.isEmpty) return const EmptyState(message: 'تراکنشی ثبت نشده');
            return ListView.separated(padding: const EdgeInsets.fromLTRB(12, 4, 12, 80), itemCount: list.length, separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (_, i) {
                final t = list[i];
                final amt = (t['amount'] as num).toDouble();
                final isIn = amt > 0;
                final typeLabel = t['ref_type'] == 'cheque' ? 'وصول چک' : (t['ref_type'] == 'transfer' ? 'انتقال' : (t['ref_type'] == 'manual' ? 'دستی' : (t['ref_type'] ?? 'تراکنش')));
                return Card(child: ListTile(leading: CircleAvatar(backgroundColor: (isIn ? AppColors.success : AppColors.danger).withOpacity(0.12), child: Icon(isIn ? Icons.south_west_rounded : Icons.north_east_rounded, color: isIn ? AppColors.success : AppColors.danger, size: 18)),
                  title: Text(typeLabel, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600)),
                  subtitle: Text('${H.faDigits(t['date'] as String? ?? '')}${t['notes'] != null ? " • ${t['notes']}" : ""}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
                  trailing: Text(H.money(amt.abs()), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w800, color: isIn ? AppColors.success : AppColors.danger)),
                ));
              });
          },
        )),
      ]),
      floatingActionButton: LabeledFAB(label: 'حساب جدید', icon: Icons.add, onPressed: () => _editAccount(context, s)),
    );
  }
  Widget _opBtn(String label, IconData icon, Color color, VoidCallback onTap) {
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(10),
      child: Container(padding: const EdgeInsets.symmetric(vertical: 10), decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: color.withOpacity(0.3))),
        child: Column(children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: color), textAlign: TextAlign.center),
        ]),
      ),
    );
  }

  // v48fix2: منوی long-press حساب — ویرایش/بستن/حذف
  Future<void> _showAccountContextMenu(BuildContext context, Store s, Map<String, dynamic> a) async {
    showModalBottomSheet(context: context, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.all(12), child: Row(children: [
          Icon(a['type'] == 'cash' ? Icons.point_of_sale_rounded : (a['type'] == 'bank' ? Icons.account_balance_rounded : Icons.credit_card_rounded),
            color: AppColors.moduleColors['accounts'], size: 22),
          const SizedBox(width: 8),
          Expanded(child: Text(a['name'] as String, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700))),
        ])),
        const Divider(height: 1),
        ListTile(leading: const Icon(Icons.edit_outlined, color: AppColors.primary),
          title: const Text('ویرایش', style: TextStyle(fontFamily: 'Vazirmatn')),
          onTap: () { Navigator.pop(ctx); _editAccount(context, s, existing: a); }),
        ListTile(leading: const Icon(Icons.folder_off_outlined, color: AppColors.warning),
          title: const Text('بستن حساب (آرشیو)', style: TextStyle(fontFamily: 'Vazirmatn')),
          onTap: () async {
            Navigator.pop(ctx);
            if (await ConfirmDialog.show(context, message: 'بستن این حساب؟ از لیست فعال حذف می‌شود ولی سابقه حفظ می‌شود.') == true) {
              try { await s.closeAccount(a['id'] as int); if (context.mounted) showSuccess(context, 'حساب بسته شد'); }
              catch (e) { if (context.mounted) showError(context, '$e'); }
            }
          }),
        ListTile(leading: const Icon(Icons.delete_outline, color: AppColors.danger),
          title: const Text('حذف حساب', style: TextStyle(fontFamily: 'Vazirmatn')),
          subtitle: const Text('فقط اگر موجودی صفر و تراکنشی ندارد', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10)),
          onTap: () async {
            Navigator.pop(ctx);
            if (await ConfirmDialog.show(context, message: 'حذف دائمی این حساب؟') == true) {
              try { await s.deleteAccount(a['id'] as int); if (context.mounted) showSuccess(context, 'حذف شد'); }
              catch (e) { if (context.mounted) showError(context, '$e'); }
            }
          }),
        const SizedBox(height: 6),
      ])),
    );
  }

  Future<void> _editAccount(BuildContext context, Store s, {Map<String, dynamic>? existing}) async {
    final name = TextEditingController(text: existing?['name'] as String? ?? '');
    final code = TextEditingController(text: existing?['code'] as String? ?? await DB.nextCode('accounts', 'ACC'));
    final balance = TextEditingController(text: existing != null ? (existing['balance'] as num?)?.toDouble().toStringAsFixed(0) ?? '0' : '0');
    String type = existing?['type'] as String? ?? 'cash';
    final notes = TextEditingController(text: existing?['notes'] as String? ?? '');
    final formKey = GlobalKey<FormState>();
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(existing == null ? 'حساب/صندوق جدید' : 'ویرایش حساب'),
      content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        formField('نام حساب', name, validator: H.required, hint: 'مثلاً صندوق فروش، حساب بانکی ملت'),
        formRow([formField('کد', code), formField('موجودی اولیه (ت)', balance, kb: TextInputType.number)]),
        DropdownButtonFormField<String>(value: type, decoration: const InputDecoration(labelText: 'نوع حساب'), items: const [
          DropdownMenuItem(value: 'cash', child: Text('صندوق (نقدی)')),
          DropdownMenuItem(value: 'bank', child: Text('حساب بانکی')),
          DropdownMenuItem(value: 'card', child: Text('کارت')),
        ], onChanged: (v) => ss(() => type = v ?? 'cash')),
        formField('توضیحات (اختیاری)', notes, maxLines: 1),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        if (existing != null) ...[
          // v48fix7: دکمه بستن/باز کردن حساب
          TextButton(onPressed: () async {
            final isActive = (existing['is_active'] as int?) == 1;
            final msg = isActive ? 'بستن این حساب؟ از لیست فعال حذف می‌شود ولی سابقه حفظ می‌شود.' : 'باز کردن این حساب؟ به لیست فعال برمی‌گردد.';
            if (await ConfirmDialog.show(context, message: msg) == true) {
              try {
                if (isActive) { await s.closeAccount(existing['id'] as int); }
                else { await s.reopenAccount(existing['id'] as int); }
                if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, isActive ? 'حساب بسته شد' : 'حساب باز شد'); }
              } catch (e) {
                if (ctx.mounted) showError(context, '$e');
              }
            }
          }, child: Text((existing['is_active'] as int?) == 1 ? 'بستن' : 'باز کردن', style: TextStyle(color: AppColors.warning))),
          TextButton(onPressed: () async {
            if (await ConfirmDialog.show(context, message: 'حذف این حساب؟ (فقط اگر موجودی صفر و تراکنشی ندارد)') == true) {
              try {
                await s.deleteAccount(existing['id'] as int);
                if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'حذف شد'); }
              } catch (e) {
                if (ctx.mounted) showError(context, '$e');
              }
            }
          }, child: const Text('حذف', style: TextStyle(color: AppColors.danger))),
        ],
        ElevatedButton(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final data = {'code': code.text, 'name': name.text, 'type': type, 'balance': H.parseDouble(balance.text) ?? 0, 'is_active': 1, 'notes': notes.text.isEmpty ? null : notes.text};
          if (existing == null) {
            await s.addAccount(data);
          } else {
            await s.updateAccount({...data, 'id': existing['id']});
          }
          if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'ذخیره شد'); }
        }, child: const Text('ذخیره')),
      ],
    )));
  }

  // v48fix7: نمایش حساب‌های بسته‌شده + امکان باز کردن یا حذف
  Future<void> _showClosedAccounts(BuildContext context, Store s) async {
    final all = await s.allAccounts();
    final closed = all.where((a) => (a['is_active'] as int?) != 1).toList();
    if (!context.mounted) return;
    await showDialog(context: context, builder: (ctx) => AlertDialog(
      title: Row(children: [const Icon(Icons.folder_off_outlined, color: AppColors.warning), const SizedBox(width: 8), const Text('حساب‌های بسته‌شده')]),
      content: SizedBox(width: double.maxFinite, child: closed.isEmpty
        ? const EmptyState(message: 'حساب بسته‌شده‌ای وجود ندارد', icon: Icons.check_circle_outline)
        : ListView.separated(shrinkWrap: true, itemCount: closed.length, separatorBuilder: (_, __) => const SizedBox(height: 4),
            itemBuilder: (_, i) {
              final a = closed[i];
              final bal = (a['balance'] as num?)?.toDouble() ?? 0;
              return TileCard(
                leading: CircleAvatar(backgroundColor: AppColors.warning.withOpacity(0.12), child: const Icon(Icons.lock_rounded, color: AppColors.warning, size: 18)),
                title: a['name'] as String, subtitle: 'کد: ${a['code']} • موجودی: ${H.money(bal)}',
                actions: [
                  IconButton(icon: const Icon(Icons.lock_open_rounded, color: AppColors.success), tooltip: 'باز کردن', onPressed: () async {
                    try { await s.reopenAccount(a['id'] as int); if (ctx.mounted) Navigator.pop(ctx); if (context.mounted) showSuccess(context, 'حساب باز شد'); }
                    catch (e) { if (ctx.mounted) showError(context, '$e'); }
                  }),
                  IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), tooltip: 'حذف', onPressed: () async {
                    if (await ConfirmDialog.show(context, message: 'حذف دائمی این حساب؟') == true) {
                      try { await s.deleteAccount(a['id'] as int); if (ctx.mounted) Navigator.pop(ctx); if (context.mounted) showSuccess(context, 'حذف شد'); }
                      catch (e) { if (ctx.mounted) showError(context, '$e'); }
                    }
                  }),
                ],
              );
            }),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('بستن'))],
    ));
  }

  Future<void> _manualMove(BuildContext context, Store s, {required bool isIn}) async {
    if (s.accounts.isEmpty) { showError(context, 'ابتدا یک حساب بسازید'); return; }
    final amount = TextEditingController();
    final notes = TextEditingController();
    int? accountId = _selectedAccountId ?? s.accounts.first['id'] as int;
    final formKey = GlobalKey<FormState>();
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(isIn ? 'واریز وجه به حساب' : 'برداشت وجه از حساب'),
      content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        // v48fix7: فاصله بین کادرها
        Padding(padding: const EdgeInsets.only(bottom: AppSizes.fieldSpacing), child: DropdownButtonFormField<int>(value: accountId, decoration: const InputDecoration(labelText: 'حساب'),
          items: s.accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['name']} (${H.money((a['balance'] as num?)?.toDouble() ?? 0)})'))).toList(),
          onChanged: (v) => ss(() => accountId = v))),
        formField('مبلغ (ت)', amount, validator: H.requiredNum, kb: TextInputType.number),
        formField('توضیحات (اختیاری)', notes, maxLines: 1),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final amt = H.parseDouble(amount.text) ?? 0;
          await s.manualAccountMove(accountId!, amt, note: notes.text.isEmpty ? null : notes.text, isIn: isIn);
          if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, isIn ? 'واریز شد' : 'برداشت شد'); }
        }, child: const Text('ثبت')),
      ],
    )));
  }
  Future<void> _transfer(BuildContext context, Store s) async {
    if (s.accounts.length < 2) { showError(context, 'برای انتقال حداقل ۲ حساب لازم است'); return; }
    final amount = TextEditingController();
    final notes = TextEditingController();
    int? fromId = s.accounts.first['id'] as int;
    int? toId = s.accounts[1]['id'] as int;
    final formKey = GlobalKey<FormState>();
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: const Text('انتقال وجه بین حساب‌ها'),
      content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        // v48fix7: فاصله بین کادرها
        Padding(padding: const EdgeInsets.only(bottom: AppSizes.fieldSpacing), child: DropdownButtonFormField<int>(value: fromId, decoration: const InputDecoration(labelText: 'از حساب'),
          items: s.accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['name']} (${H.money((a['balance'] as num?)?.toDouble() ?? 0)})'))).toList(),
          onChanged: (v) => ss(() => fromId = v))),
        Padding(padding: const EdgeInsets.only(bottom: AppSizes.fieldSpacing), child: DropdownButtonFormField<int>(value: toId, decoration: const InputDecoration(labelText: 'به حساب'),
          items: s.accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['name']} (${H.money((a['balance'] as num?)?.toDouble() ?? 0)})'))).toList(),
          onChanged: (v) => ss(() => toId = v))),
        formField('مبلغ انتقال (ت)', amount, validator: H.requiredNum, kb: TextInputType.number),
        formField('توضیحات (اختیاری)', notes, maxLines: 1),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final amt = H.parseDouble(amount.text) ?? 0;
          try {
            await s.transferBetweenAccounts(fromId!, toId!, amt, note: notes.text.isEmpty ? null : notes.text);
            if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'انتقال انجام شد'); }
          } catch (e) {
            if (ctx.mounted) showError(context, '$e');
          }
        }, child: const Text('انتقال')),
      ],
    )));
  }
}

// v61: دیالوگ مدیریت نام بانک‌ها (افزودن/ویرایش/حذف)
// لیست بانک‌ها در settings ذخیره می‌شود و در dropdown چک‌ها استفاده می‌شود.
class _BankManagerDialog extends StatefulWidget {
  final List<String> initial;
  const _BankManagerDialog({required this.initial});
  @override State<_BankManagerDialog> createState() => _BankManagerDialogState();
}
class _BankManagerDialogState extends State<_BankManagerDialog> {
  late List<String> _banks;
  final _newCtrl = TextEditingController();
  @override void initState() { super.initState(); _banks = List<String>.from(widget.initial); }
  @override void dispose() { _newCtrl.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(children: [
          const Icon(Icons.account_balance_rounded, color: AppColors.warning, size: 22),
          const SizedBox(width: 8),
          const Text('مدیریت نام بانک‌ها', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
        ]),
        content: SizedBox(width: double.maxFinite, child: Column(mainAxisSize: MainAxisSize.min, children: [
          // فرم افزودن بانک جدید
          Row(children: [
            Expanded(child: TextField(
              controller: _newCtrl,
              decoration: const InputDecoration(labelText: 'نام بانک جدید', isDense: true, hintText: 'مثلاً ملت'),
              onSubmitted: (_) => _add(),
            )),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.add_circle_rounded, color: AppColors.success, size: 28),
              tooltip: 'افزودن',
              onPressed: _add,
            ),
          ]),
          const SizedBox(height: 12),
          const Align(alignment: Alignment.centerRight, child: Text('بانک‌های موجود:', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF6B5D4F)))),
          const SizedBox(height: 4),
          // لیست بانک‌ها با امکان ویرایش/حذف
          Flexible(
            child: _banks.isEmpty
              ? const Padding(padding: EdgeInsets.all(12), child: Text('هیچ بانکی ثبت نشده', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Color(0xFF8B7E6A))))
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: _banks.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final bank = _banks[i];
                    return ListTile(
                      dense: true,
                      leading: CircleAvatar(backgroundColor: AppColors.warning.withOpacity(0.12), radius: 14, child: Text('${i + 1}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.warning))),
                      title: Text(bank, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 18, color: AppColors.info),
                          tooltip: 'ویرایش',
                          onPressed: () => _edit(i),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                          tooltip: 'حذف',
                          onPressed: () => setState(() => _banks.removeAt(i)),
                        ),
                      ]),
                    );
                  },
                ),
          ),
        ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف', style: TextStyle(fontFamily: 'Vazirmatn'))),
          ElevatedButton.icon(
            icon: const Icon(Icons.save, size: 18),
            label: const Text('ذخیره', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.success, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(context, _banks),
          ),
        ],
      ),
    );
  }
  void _add() {
    final name = _newCtrl.text.trim();
    if (name.isEmpty) return;
    if (_banks.any((b) => b == name)) { showError(context, 'این بانک قبلاً ثبت شده'); return; }
    setState(() { _banks.add(name); _newCtrl.clear(); });
  }
  void _edit(int i) async {
    final ctrl = TextEditingController(text: _banks[i]);
    final result = await showDialog<String>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('ویرایش نام بانک', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
          content: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(labelText: 'نام بانک')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('انصراف', style: TextStyle(fontFamily: 'Vazirmatn'))),
            ElevatedButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('ذخیره', style: TextStyle(fontFamily: 'Vazirmatn'))),
          ],
        ),
      ),
    );
    if (result != null && result.isNotEmpty && result != _banks[i]) {
      setState(() => _banks[i] = result);
    }
  }
}
