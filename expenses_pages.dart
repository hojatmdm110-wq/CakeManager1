// ============================================================
// expenses_pages.dart - هزینه‌های جاری (دسته‌بندی‌شده) و طراحی فاکتور (v13)
// ============================================================
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../core/constants.dart';
import '../core/db.dart';
import '../core/helpers.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../providers/store.dart';
import '../widgets/widgets.dart';

// ===================== ۱) هزینه‌های جاری =====================
class ExpensesPage extends StatefulWidget {
  const ExpensesPage({super.key});
  @override State<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends State<ExpensesPage> {
  String _filter = 'all';
  String _q = '';
  // محدوده تاریخ به‌صورت رشته جلالی (yyyy/MM/dd)
  String _fromDate = '';
  String _toDate = '';
  bool _loading = false;
  List<Map<String, dynamic>> _list = [];
  double _total = 0;
  Map<String, double> _byCat = {};

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    final s = context.read<Store>();
    try {
      _list = await s.expenses(
        category: _filter,
        fromDate: _fromDate.isEmpty ? null : _fromDate,
        toDate: _toDate.isEmpty ? null : _toDate,
      );
      _total = await s.totalExpenses(
        fromDate: _fromDate.isEmpty ? null : _fromDate,
        toDate: _toDate.isEmpty ? null : _toDate,
      );
      _byCat = await s.expensesByCategory(
        fromDate: _fromDate.isEmpty ? null : _fromDate,
        toDate: _toDate.isEmpty ? null : _toDate,
      );
    } catch (_) {}
    _loading = false;
    if (mounted) setState(() {});
  }

  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    final list = _list.where((r) {
      if (_q.isEmpty) return true;
      final name = (r['title'] as String?) ?? '';
      final code = (r['code'] as String?) ?? '';
      return name.contains(_q) || code.contains(_q);
    }).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('هزینه‌های جاری')),
      body: Column(children: [
        // ---- باکس اطلاعات کلی ----
        Container(margin: const EdgeInsets.fromLTRB(12, 12, 12, 4), padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.moduleColors['expenses']!.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['expenses']!.withOpacity(0.25))),
          child: Row(children: [
            Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: AppColors.moduleColors['expenses']!.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
              child: Icon(Icons.receipt_long_rounded, color: AppColors.moduleColors['expenses'], size: 22)),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('مجموع هزینه‌های جاری', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(H.money(_total), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.moduleColors['expenses'])),
            ])),
            TextButton.icon(onPressed: () => _showByCategory(context), icon: const Icon(Icons.donut_small_rounded, size: 16), label: const Text('تفکیک', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11))),
          ]),
        ),
        // ---- فیلتر دسته‌بندی (اسکرول افقی) ----
        SizedBox(height: 46, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6), children: [
          _catChip('all', 'همه', _list.length),
          ...expenseCategories.map((c) => Padding(padding: const EdgeInsets.only(right: 6), child: _catChip(c.id, c.title, _byCat[c.id] != null ? _byCat[c.id]!.toInt() : 0))),
        ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: SearchField(hint: 'جستجوی هزینه…', onChanged: (v) => setState(() => _q = v))),
        Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 4), child: Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: () => _pickDate(true), icon: const Icon(Icons.calendar_today_rounded, size: 14), label: Text(_fromDate.isEmpty ? 'از تاریخ' : 'از: ${H.faDigits(_fromDate)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)))),
          const SizedBox(width: 6),
          Expanded(child: OutlinedButton.icon(onPressed: () => _pickDate(false), icon: const Icon(Icons.date_range_rounded, size: 14), label: Text(_toDate.isEmpty ? 'تا تاریخ' : 'تا: ${H.faDigits(_toDate)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)))),
          const SizedBox(width: 6),
          IconButton(onPressed: () { setState(() { _fromDate = ''; _toDate = ''; }); _load(); }, icon: const Icon(Icons.clear_rounded), tooltip: 'پاک کردن فیلتر تاریخ'),
        ])),
        Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : list.isEmpty
            ? EmptyState(message: 'هیچ هزینه‌ای ثبت نشده. با دکمه «+» اولین هزینه را اضافه کنید.')
            : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 4, 12, 80), itemCount: list.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (_, i) => _ExpenseCard(row: list[i], onTap: () => _edit(context, list[i]), onDelete: () => _delete(context, list[i])))),
      ]),
      floatingActionButton: LabeledFAB(label: 'هزینه جدید', icon: Icons.add, onPressed: () => _edit(context, null)),
    );
  }

  Widget _catChip(String id, String title, int count) {
    final active = _filter == id;
    final def = expenseCategories.where((c) => c.id == id).firstOrNull;
    final color = def?.color ?? AppColors.moduleColors['expenses']!;
    return GestureDetector(onTap: () { setState(() => _filter = id); _load(); },
      child: Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), decoration: BoxDecoration(
        color: active ? color : color.withOpacity(0.08), borderRadius: BorderRadius.circular(20),
        border: Border.all(color: active ? color : color.withOpacity(0.3)),
      ), child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (def != null) Icon(def.icon, size: 13, color: active ? Colors.white : color),
        if (def != null) const SizedBox(width: 4),
        Text(title, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: active ? Colors.white : color)),
        if (count > 0) ...[
          const SizedBox(width: 4),
          Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), decoration: BoxDecoration(color: active ? Colors.white.withOpacity(0.25) : color.withOpacity(0.12), borderRadius: BorderRadius.circular(8)), child: Text(H.num(count), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, fontWeight: FontWeight.w700, color: active ? Colors.white : color))),
        ],
      ])),
    );
  }

  Future<void> _pickDate(bool isFrom) async {
    final cur = isFrom ? _fromDate : _toDate;
    final initial = cur.isEmpty ? H.today() : cur;
    final picked = await JalaliDatePicker.pick(context, initial: initial);
    if (picked != null) {
      setState(() {
        if (isFrom) _fromDate = picked; else _toDate = picked;
      });
      _load();
    }
  }

  Future<void> _showByCategory(BuildContext context) async {
    final s = context.read<Store>();
    final cats = await s.expensesByCategory();
    if (!mounted) return;
    showModalBottomSheet(context: context, builder: (ctx) {
      final total = cats.values.fold<double>(0, (a, b) => a + b);
      return Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('تفکیک هزینه‌ها بر اساس دسته', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        ...cats.entries.map((e) {
          final cat = expenseCategoryById(e.key);
          final pct = total > 0 ? (e.value / total * 100) : 0.0;
          return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(cat.icon, size: 16, color: cat.color),
              const SizedBox(width: 6),
              Expanded(child: Text(cat.title, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600))),
              Text(H.money(e.value), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 4),
            ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: pct / 100, minHeight: 6, backgroundColor: cat.color.withOpacity(0.12), valueColor: AlwaysStoppedAnimation<Color>(cat.color))),
          ]));
        }),
      ]));
    });
  }

  Future<void> _edit(BuildContext context, Map<String, dynamic>? existing) async {
    final s = context.read<Store>();
    final isEdit = existing != null;
    final code = TextEditingController(text: existing?['code'] as String? ?? await DB.nextCode('expenses', 'EXP'));
    final title = TextEditingController(text: existing?['title'] as String?);
    final amount = TextEditingController(text: existing != null ? H.num(existing['amount']) : '');
    final notes = TextEditingController(text: existing?['notes'] as String?);
    String category = existing?['category'] as String? ?? 'other';
    // v48fix7: حسابی که هزینه از آن کسر می‌شود
    int? accountId = existing?['account_id'] as int? ?? (s.accounts.isNotEmpty ? s.accounts.first['id'] as int : null);
    // تاریخ جلالی به‌صورت رشته
    String dateStr = existing?['date'] as String? ?? H.today();
    final dateCtrl = TextEditingController(text: H.faDigits(dateStr));
    final formKey = GlobalKey<FormState>();
    await showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(isEdit ? 'ویرایش هزینه' : 'ثبت هزینه جدید'),
      content: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        formField('عنوان هزینه', title, validator: H.required),
        formRow([formField('کد', code, readOnly: true), formField('مبلغ (تومان)', amount, validator: H.requiredNum, kb: TextInputType.number)]),
        // ---- انتخابگر دسته به‌صورت چیپ‌ها ----
        const Padding(padding: EdgeInsets.only(top: 4, bottom: 4), child: Align(alignment: Alignment.centerRight, child: Text('دسته‌بندی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w600)))),
        Wrap(spacing: 6, runSpacing: 6, children: expenseCategories.map((c) {
          final active = category == c.id;
          return GestureDetector(onTap: () => ss(() => category = c.id),
            child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(
              color: active ? c.color : c.color.withOpacity(0.08), borderRadius: BorderRadius.circular(20),
              border: Border.all(color: active ? c.color : c.color.withOpacity(0.3)),
            ), child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(c.icon, size: 14, color: active ? Colors.white : c.color),
              const SizedBox(width: 4),
              Text(c.title, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: active ? Colors.white : c.color)),
            ])));
        }).toList()),
        const SizedBox(height: 16),
        // ---- انتخاب تاریخ ----
        InkWell(onTap: () async {
          final picked = await JalaliDatePicker.pick(context, initial: dateStr);
          if (picked != null) { ss(() { dateStr = picked; dateCtrl.text = H.faDigits(picked); }); }
        }, child: InputDecorator(decoration: const InputDecoration(labelText: 'تاریخ', border: OutlineInputBorder()), child: Text(dateCtrl.text, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)))),
        // v48fix7: انتخاب حساب/صندوق — مبلغ از این حساب کسر می‌شود
        if (s.accounts.isNotEmpty) Padding(
          padding: const EdgeInsets.only(top: AppSizes.fieldSpacing),
          child: DropdownButtonFormField<int>(
            value: accountId,
            decoration: const InputDecoration(labelText: 'حساب/صندوق پرداخت'),
            items: s.accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['name']} (${H.money((a['balance'] as num?)?.toDouble() ?? 0)})', style: const TextStyle(fontFamily: 'Vazirmatn')))).toList(),
            onChanged: (v) => ss(() => accountId = v),
          ),
        ),
        formField('توضیحات (اختیاری)', notes, maxLines: 2),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final amt = H.parseDouble(amount.text) ?? 0;
          if (amt <= 0) { showError(context, 'مبلغ باید بزرگتر از صفر باشد'); return; }
          final row = {
            'code': code.text, 'category': category, 'title': title.text,
            'amount': amt, 'date': dateStr, 'notes': notes.text.isEmpty ? null : notes.text,
            'account_id': accountId,
            'created_at': DateTime.now().toIso8601String(),
          };
          if (isEdit) {
            await s.updateExpense(row, existing!['id'] as int);
          } else {
            await s.addExpense(row);
          }
          if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'ذخیره شد'); await _load(); }
        }, child: const Text('ذخیره')),
      ],
    )));
  }

  Future<void> _delete(BuildContext context, Map<String, dynamic> row) async {
    final ok = await ConfirmDialog.show(context, title: 'حذف هزینه', message: 'حذف «${row['title']}»؟ این عمل قابل بازگشت نیست.', confirmText: 'حذف', confirmColor: AppColors.danger);
    if (ok != true) return;
    await context.read<Store>().deleteExpense(row['id'] as int);
    if (context.mounted) { showSuccess(context, 'حذف شد'); await _load(); }
  }
}

// ---- کارت هزینه ----
class _ExpenseCard extends StatelessWidget {
  final Map<String, dynamic> row;
  final VoidCallback onTap, onDelete;
  const _ExpenseCard({required this.row, required this.onTap, required this.onDelete});
  @override Widget build(BuildContext context) {
    final cat = expenseCategoryById(row['category'] as String? ?? 'other');
    final amt = (row['amount'] as num?)?.toDouble() ?? 0;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(AppSizes.radius),
      child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [
        Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: cat.color.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
          child: Icon(cat.icon, color: cat.color, size: 20)),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(row['title'] as String? ?? '', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          Wrap(spacing: 8, runSpacing: 2, children: [
            Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1), decoration: BoxDecoration(color: cat.color.withOpacity(0.12), borderRadius: BorderRadius.circular(6)), child: Text(cat.title, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w600, color: cat.color))),
            Text('کد: ${row['code']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
            Text(H.toJalali(row['date'] as String? ?? ''), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
          ]),
        ])),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(H.money(amt), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.danger)),
          IconButton(onPressed: onDelete, icon: Icon(Icons.delete_outline, size: 18, color: isDark ? Colors.red.shade300 : Colors.red.shade400)),
        ]),
      ])),
    ));
  }
}

// ===================== ۲) طراحی فاکتور (ویرایشگر گرافیکی) =====================
// ---- v34: صفحه «طراحی فاکتور» حذف شد ----
// تنظیمات رنگ، اندازه لوگو و فونت فاکتور به صفحه «تنظیمات» (SettingsPage) منتقل شدند.
// نمایش/عدم نمایش بخش‌های فاکتور و متن فوتر نیز در همان‌جا قابل تنظیم هستند.

// ===================== ۳) آیکون دسترسی سریع داشبورد (انتخابگر ماژول) =====================
class DashboardShortcutsEditor extends StatefulWidget {
  const DashboardShortcutsEditor({super.key});
  @override State<DashboardShortcutsEditor> createState() => _DashboardShortcutsEditorState();
}

class _DashboardShortcutsEditorState extends State<DashboardShortcutsEditor> {
  bool _showPicker = false;

  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    // v47: «تنظیمات» هم اکنون قابل افزودن به دسترسی سریع است (تنها داشبورد خودش مستثنی است).
    final available = allModules.where((m) => m.id != 'dashboard').toList();
    // ماژول‌های انتخاب‌شده (به ترتیب ذخیره‌شده)
    final selected = s.dashboardShortcuts.map((id) => allModules.firstWhere((m) => m.id == id, orElse: () => allModules.first)).toList();
    // ماژول‌های موجود برای افزودن (هنوز انتخاب نشده)
    final remaining = available.where((m) => !s.dashboardShortcuts.contains(m.id)).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('چیدمان دسترسی سریع')),
      body: Column(children: [
        // راهنما
        Container(margin: const EdgeInsets.all(12), padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.moduleColors['dashboard']!.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['dashboard']!.withOpacity(0.25))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.info_outline_rounded, color: Colors.amber, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(
              'دکمه «+ افزودن» را بزنید تا یک بخش به دسترسی سریع اضافه شود. برای تغییر ترتیب، آیتم را با دست بکشید. برای حذف، آیکن ضربدر را بزنید. تعداد آیکون‌ها نامحدود است.',
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11),
            )),
          ])),
        // لیست آیکون‌های فعلی (با قابلیت drag برای مرتب‌سازی)
        Expanded(child: selected.isEmpty && !_showPicker
          ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.star_border_rounded, size: 64, color: AppColors.moduleColors['dashboard']!.withOpacity(0.4)),
              const SizedBox(height: 12),
              const Text('هنوز آیکونی اضافه نشده', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, color: Color(0xFF8B7E6A))),
              const SizedBox(height: 4),
              const Text('دکمه «+ افزودن» را بزنید', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Color(0xFFA89880))),
            ]))
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 80),
              itemCount: selected.length,
              itemBuilder: (ctx, i) {
                final m = selected[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: Container(width: 44, height: 44, decoration: BoxDecoration(color: m.color.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
                      child: Icon(m.icon, color: m.color, size: 24)),
                    title: Text(m.title, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      // دکمه حذف
                      IconButton(icon: const Icon(Icons.close_rounded, color: Colors.red), tooltip: 'حذف از دسترسی سریع',
                        onPressed: () async {
                          await s.removeDashboardShortcut(m.id);
                        }),
                      // دستگیره drag
                      ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.drag_indicator_rounded, color: Color(0xFFA89880)))),
                    ]),
                  ),
                );
              },
            ),
        ),
        // پنل افزودن (در صورت فعال بودن)
        if (_showPicker && remaining.isNotEmpty) ...[
          const Divider(height: 1),
          Container(color: AppColors.moduleColors['dashboard']!.withOpacity(0.04),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Text('افزودن بخش به دسترسی سریع', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700)),
                const Spacer(),
                TextButton(onPressed: () => setState(() => _showPicker = false), child: const Text('بستن')),
              ]),
              const SizedBox(height: 8),
              GridView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 0.85),
                itemCount: remaining.length,
                itemBuilder: (_, i) {
                  final m = remaining[i];
                  return ModuleTile(
                    title: m.title,
                    icon: m.icon,
                    color: m.color,
                    onTap: () async {
                      await s.addDashboardShortcut(m.id);
                      setState(() => _showPicker = false);
                    },
                  );
                },
              ),
            ]),
          ),
        ],
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: remaining.isEmpty ? null : () => setState(() => _showPicker = !_showPicker),
        icon: const Icon(Icons.add_rounded),
        label: const Text('افزودن', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
        backgroundColor: AppColors.moduleColors['dashboard'],
        foregroundColor: Colors.white,
      ),
    );
  }
}
