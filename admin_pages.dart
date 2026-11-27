// ============================================================
// admin_pages.dart - هزینه‌یابی، گزارش، تقویم، اعلان فروشگاه، تنظیمات
// ============================================================
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:file_picker/file_picker.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../core/db.dart';
import '../core/helpers.dart';
import '../core/ledger_service.dart';  // v73: ترازنامه و یکپارچگی
import '../core/models.dart';
import '../core/backup_service.dart';
import '../core/app_lock_service.dart';  // v41: قفل ورود
import '../providers/store.dart';
import '../widgets/widgets.dart';
import 'invoice.dart';  // v60fix: برای پیش‌نمایش خام فاکتور در تنظیمات

// ===================== هزینه‌یابی =====================
class CostingPage extends StatefulWidget {
  const CostingPage({super.key});
  @override State<CostingPage> createState() => _CostingPageState();
}
class _CostingPageState extends State<CostingPage> {
  int? _recipeId;
  // هزینه به تفکیک ماده: جدیدترین قیمت و قدیمی‌ترین قیمت
  Map<String, double> _costsNew = {};
  Map<String, double> _costsOld = {};
  Map<String, double> _newPrice = {};  // قیمت واحد جدیدترین هر ماده
  Map<String, double> _oldPrice = {};  // قیمت واحد قدیمی‌ترین هر ماده
  double _totalNew = 0, _totalOld = 0;
  double _perServingNew = 0, _perServingOld = 0;
  // ---- محاسبه‌گر قیمت جزء ----
  final _totalCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  int? _calcUnitId;
  double _perUnit = 0;   // هر واحد انتخاب‌شده
  double _perBase = 0;   // هر واحد پایه
  String _unitName = '';
  String _baseName = '';

  @override void dispose() { _totalCtrl.dispose(); _qtyCtrl.dispose(); super.dispose(); }

  void _calcUnitPrice(Store s) {
    final total = H.parseDouble(_totalCtrl.text) ?? 0;
    final qty = H.parseDouble(_qtyCtrl.text) ?? 0;
    final u = s.units.where((x) => x.id == _calcUnitId).firstOrNull;
    if (u == null || qty <= 0) { setState(() { _perUnit = 0; _perBase = 0; }); return; }
    _perUnit = total / qty;
    // واحد پایه هم‌نوع (برای تبدیل: کیلو→گرم، جین→عدد و ...)
    final base = s.units.firstWhere((x) => x.type == u.type && x.isBase, orElse: () => u);
    final factor = u.factor > 0 ? u.factor : 1.0;
    _perBase = total / (qty * factor);
    _unitName = u.name;
    _baseName = base.name;
    setState(() {});
  }

  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    final recipe = s.recipeById(_recipeId);
    return Scaffold(
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('محاسبه قیمت تمام‌شده', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700)),
          const Text('بر اساس جدیدترین و قدیمی‌ترین قیمت موجود در انبار', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(value: _recipeId, decoration: const InputDecoration(labelText: 'انتخاب فرمول'), items: s.recipes.map((r) => DropdownMenuItem(value: r.id, child: Text(r.name))).toList(), onChanged: (v) async {
            setState(() => _recipeId = v);
            await _compute(s);
          }),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: _recipeId == null ? null : () => _compute(s), icon: const Icon(Icons.calculate_rounded), label: const Text('محاسبه قیمت تمام‌شده'))),
        ]))),
        const SizedBox(height: 16),
        if (_recipeId != null && recipe != null) ...[
          SectionTitle(title: 'تفکیک هزینه‌ها'),
          ..._costsNew.keys.map((k) {
            final mat = s.materialById(H.parseInt(k));
            final cn = _costsNew[k] ?? 0;
            final co = _costsOld[k] ?? 0;
            final pn = _newPrice[k] ?? 0;
            final po = _oldPrice[k] ?? 0;
            return TileCard(
              leading: CircleAvatar(backgroundColor: AppColors.moduleColors['costing']!.withOpacity(0.12), child: Icon(Icons.scale_rounded, color: AppColors.moduleColors['costing'])),
              title: mat?.name ?? 'ماده',
              subtitle: 'جدید ${H.money(pn)} • قدیم ${H.money(po)}',
              trailing: '${H.money(cn)} / ${H.money(co)}', accent: AppColors.moduleColors['costing'],
            );
          }),
          const SizedBox(height: 16),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
            InfoRow(label: 'تعداد نفرات', value: H.num(recipe.servings)),
            const Divider(),
            InfoRow(label: 'هزینه کل (جدیدترین قیمت)', value: H.money(_totalNew), valueColor: AppColors.success),
            InfoRow(label: 'هزینه هر نفر (جدیدترین)', value: H.money(_perServingNew), valueColor: AppColors.success),
            InfoRow(label: 'پیشنهاد فروش (جدید + ۳۰٪)', value: H.money(_perServingNew * 1.3), valueColor: AppColors.primary),
            const Divider(),
            InfoRow(label: 'هزینه کل (قدیمی‌ترین قیمت)', value: H.money(_totalOld), valueColor: AppColors.danger),
            InfoRow(label: 'هزینه هر نفر (قدیمی‌ترین)', value: H.money(_perServingOld), valueColor: AppColors.danger),
            InfoRow(label: 'پیشنهاد فروش (قدیم + ۳۰٪)', value: H.money(_perServingOld * 1.3), valueColor: AppColors.primary),
          ]))),
        ],
        const SizedBox(height: 24),
        // ===================== محاسبه‌گر قیمت جزء خرید =====================
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.sell_rounded, color: AppColors.moduleColors['costing'], size: 20),
            const SizedBox(width: 6),
            const Text('محاسبه‌گر قیمت جزء خرید', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700)),
          ]),
          const Text('مثال: تخم‌مرغ ۳۰تایی ۶۸۰٬۰۰۰ تومان → هر عدد؛ خامه ۵کیلویی ۲٬۱۰۰٬۰۰۰ → هر گرم', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextFormField(controller: _totalCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مبلغ کل خرید', isDense: true))),
            const SizedBox(width: 8),
            Expanded(child: TextFormField(controller: _qtyCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مقدار', isDense: true))),
          ]),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(value: _calcUnitId, decoration: const InputDecoration(labelText: 'واحد خرید', isDense: true), items: s.units.map((u) => DropdownMenuItem(value: u.id, child: Text('${u.name} (${u.type})'))).toList(), onChanged: (v) { setState(() => _calcUnitId = v); _calcUnitPrice(s); }),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: () => _calcUnitPrice(s), icon: const Icon(Icons.calculate_rounded), label: const Text('محاسبه'))),
          if (_perUnit > 0) ...[
            const SizedBox(height: 12),
            Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: AppColors.success.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.success.withOpacity(0.25))),
              child: Column(children: [
                Row(children: [const Spacer(), Text('هر $_unitName: ${H.money(_perUnit)} تومان', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.success))]),
                if (_baseName != _unitName) Row(children: [const Spacer(), Text('هر $_baseName: ${H.money(_perBase)} تومان', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, color: AppColors.primary))]),
              ]),
            ),
          ],
        ]))),
      ]),
    );
  }
  Future<void> _compute(Store s) async {
    if (_recipeId == null) return;
    final items = await s.recipeItems(_recipeId!);
    final recipe = s.recipeById(_recipeId)!;
    _costsNew = {}; _costsOld = {}; _newPrice = {}; _oldPrice = {};
    _totalNew = 0; _totalOld = 0;
    for (final it in items) {
      final mat = s.materialById(it.materialId);
      if (mat == null) continue;
      final w = 1 + it.wastePercent / 100;
      // جدیدترین قیمت (قیمت روز) و قدیمی‌ترین قیمت موجود در انبار
      final newPrice = await s.latestUnitPrice(it.materialId!);
      final oldPrice = await s.oldestUnitPrice(it.materialId!);
      final cn = it.quantity * newPrice * w;
      final co = it.quantity * oldPrice * w;
      _newPrice[it.materialId.toString()] = newPrice;
      _oldPrice[it.materialId.toString()] = oldPrice;
      _costsNew[it.materialId.toString()] = cn;
      _costsOld[it.materialId.toString()] = co;
      _totalNew += cn;
      _totalOld += co;
    }
    _perServingNew = recipe.servings > 0 ? _totalNew / recipe.servings : _totalNew;
    _perServingOld = recipe.servings > 0 ? _totalOld / recipe.servings : _totalOld;
    setState(() {});
  }
}

// ===================== گزارش‌گیری =====================
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});
  @override State<ReportsPage> createState() => _ReportsPageState();
}
class _ReportsPageState extends State<ReportsPage> {
  int _tab = 0;
  String _fromDate = '';
  String _toDate = '';
  static const _printChannel = MethodChannel('com.cakemanager.cakemanager/print');
  // ---- v33: افزودن تب «هزینه‌ها» به گزارش‌ها (دسته‌بندی‌شده) ----
  // v73: افزودن تب «ترازنامه + یکپارچگی»
  static const _tabTitles = ['گزارش فروش', 'گزارش موجودی', 'گزارش سود و زیان', 'گزارش تولید', 'گزارش هزینه‌های جاری', 'ترازنامه و یکپارچگی', 'تراز آزمایشی', 'گردش صندوق/بانک', 'گردش اشخاص'];
  static const _tabColors = [AppColors.success, AppColors.warning, AppColors.primary, AppColors.info, Color(0xFFAD1457), Color(0xFF00897B)];

  @override void initState() {
    super.initState();
    // پیش‌فرض: جاری ماه شمسی
    final now = DateTime.now();
    final j = Jalali.fromDateTime(now);
    _fromDate = '${j.year}/${j.month.toString().padLeft(2, '0')}/01';
    _toDate = H.today();
  }

  String get _storeName => context.read<Store>().storeInfo?.name ?? AppStrings.appName;

  // ---- شرط فیلتر تاریخ روی فیلد date (شمسی رشته‌ای YYYY/MM/DD) ----
  // v68fix: حذف padLeft(10) — تاریخ شمسی 9 کاراکتری است و padLeft با صفر باعث می‌شد
  // در مقایسه <= هیچ رکوردی برنمی‌گشت. طرف خالی نادیده گرفته می‌شود.
  String _dateWhereFor(String alias) {
    final parts = <String>[];
    if (_fromDate.isNotEmpty) parts.add("$alias.date >= '$_fromDate'");
    if (_toDate.isNotEmpty) parts.add("$alias.date <= '$_toDate'");
    return parts.isEmpty ? '' : ' AND ${parts.join(' AND ')}';
  }
  String get _dateWhere => _dateWhereFor('s');
  // شرط فیلتر برای جدولی که alias ندارد (مثل expenses, productions)
  String _dateCond(String column) {
    final parts = <String>[];
    if (_fromDate.isNotEmpty) parts.add("$column >= '$_fromDate'");
    if (_toDate.isNotEmpty) parts.add("$column <= '$_toDate'");
    return parts.isEmpty ? '1=1' : parts.join(' AND ');
  }

  String _rangeLabel() {
    if (_fromDate.isEmpty && _toDate.isEmpty) return 'تمام فروش‌ها';
    final f = _fromDate.isEmpty ? 'ابتدا' : H.faDigits(_fromDate);
    final t = _toDate.isEmpty ? 'اکنون' : H.faDigits(_toDate);
    return 'از $f تا $t';
  }

  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    return Scaffold(
      appBar: AppBar(title: const Text('گزارش‌گیری'), actions: [
        IconButton(icon: const Icon(Icons.print_rounded), tooltip: 'چاپ / ذخیره PDF', onPressed: () => _printReport(s)),
      ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 4), child: SlidingTabSelector(
          index: _tab, labels: const ['فروش', 'موجودی', 'سود/زیان', 'تولید', 'هزینه‌ها'], colors: _tabColors,
          onChanged: (i) => setState(() => _tab = i),
        )),
        // ---- فیلتر از تاریخ تا تاریخ ----
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), child: Card(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: Row(children: [
          const Icon(Icons.date_range_rounded, size: 18, color: AppColors.primary),
          const SizedBox(width: 6),
          Expanded(child: InkWell(onTap: () async => _pickDate(isFrom: true), child: InputDecorator(decoration: const InputDecoration(isCollapsed: true, border: InputBorder.none), child: Text(_fromDate.isEmpty ? 'از تاریخ' : 'از: ${H.faDigits(_fromDate)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12))))),
          const Icon(Icons.arrow_left_rounded, size: 16, color: Color(0xFF8B7E6A)),
          Expanded(child: InkWell(onTap: () async => _pickDate(isFrom: false), child: InputDecorator(decoration: const InputDecoration(isCollapsed: true, border: InputBorder.none), child: Text(_toDate.isEmpty ? 'تا تاریخ' : 'تا: ${H.faDigits(_toDate)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12))))),
          if (_fromDate.isNotEmpty || _toDate.isNotEmpty) IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 16), onPressed: () => setState(() { _fromDate = ''; _toDate = ''; })),
        ])))),
        // v62: حذف KeyedSubtree — چون context.watch<Store>() با هر notify rebuild می‌کند،
        // FutureBuilder در هر rebuild یک Future جدید می‌سازد و درصد‌ها از DB به‌روز می‌شوند.
        // مشکل قبلی: KeyedSubtree با key ثابت (tab+date) زیرشاخه را نگه می‌داشت و FutureBuilder
        // re-init نمی‌شد، پس بعد از ثبت/ویرایش/حذف نمودارها stale می‌ماندند.
        Expanded(child: switch (_tab) {
          0 => _salesReport(s), 1 => _inventoryReport(s), 2 => _profitReport(s),
          3 => _productionReport(s), 4 => _expensesReport(s), 5 => _balanceSheetReport(s),
          6 => _trialBalanceReport(s), 7 => _accountFlowReport(s), _ => _partyFlowReport(s),
        }),
      ]),
    );
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final cur = isFrom ? _fromDate : _toDate;
    // باز شدن مستقیم تقویم شمسی (بدون لایه‌ی میانی فیلد تاریخ)
    final picked = await JalaliDatePicker.pick(context, initial: cur.isEmpty ? H.today() : cur);
    if (picked != null) setState(() { if (isFrom) _fromDate = picked; else _toDate = picked; });
  }

  FutureBuilder _salesReport(Store s) {
    // v63: «دریافتی» فقط شامل نقدی (account_transactions با ref_type='sale' و payments غیر چک)
    //      + چک‌های وصول‌شده (cleared) است. چک‌های pending/bounced جزء دریافتی حساب نمی‌شوند
    //      تا وقتی نقد نشده‌اند. (مشکل قبلی: sales.paid شامل چک pending بود و دریافتی را
    //      بیشتر از واقعی نشان می‌داد.)
    return FutureBuilder(future: Future.wait([
      DB.rawQuery("""
        SELECT s.date, s.total, s.paid, c.name customer_name,
          COALESCE((
            SELECT SUM(amount) FROM account_transactions
            WHERE ref_type = 'sale' AND ref_id = s.id
          ), 0) AS cash_in,
          COALESCE((
            SELECT SUM(amount) FROM cheques
            WHERE sale_id = s.id AND status = 'cleared'
          ), 0) AS cheque_cleared
        FROM sales s LEFT JOIN customers c ON c.id = s.customer_id
        WHERE 1=1$_dateWhere ORDER BY s.id DESC LIMIT 100
      """),
      s.monthlySales(),
    ]),
      builder: (_, snap) {
        final rows = (snap.data?.elementAt(0) as List<Map<String, dynamic>>?) ?? [];
        final monthly = (snap.data?.elementAt(1) as Map<String, double>?) ?? {};
        final total = rows.fold<double>(0, (sum, r) => sum + (r['total'] as num?)!.toDouble());
        // v63: دریافتی واقعی = نقدی + چک‌های وصول‌شده (نه sales.paid که شامل چک pending است)
        final paid = rows.fold<double>(0, (sum, r) {
          final cash = (r['cash_in'] as num?)?.toDouble() ?? 0;
          final cleared = (r['cheque_cleared'] as num?)?.toDouble() ?? 0;
          return sum + cash + cleared;
        });
        return ListView(padding: const EdgeInsets.all(16), children: [
          ReportHeader(title: 'گزارش فروش', storeName: _storeName, date: H.today(), subtitle: _rangeLabel()),
          GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 2.6,
            children: [StatCard(title: 'فروش کل', value: H.moneyShort(total), icon: Icons.sell, color: AppColors.success), StatCard(title: 'دریافتی', value: H.moneyShort(paid), icon: Icons.payments, color: AppColors.info)]),
          const SizedBox(height: 16),
          if (monthly.isNotEmpty) ...[
            SectionTitle(title: 'روند فروش ماهانه'),
            Card(child: Padding(padding: const EdgeInsets.all(12), child: SizedBox(height: 160, child: _ReportBarChart(data: monthly)))),
            const SizedBox(height: 8),
            // v45: نمودار نقطه‌ای روند فروش
            SectionTitle(title: 'نمودار نقطه‌ای روند'),
            Card(child: Padding(padding: const EdgeInsets.all(12), child: SizedBox(height: 160, child: _ReportLineChart(data: monthly)))),
            const SizedBox(height: 16),
          ],
          SectionTitle(title: 'فاکتورهای اخیر'),
          ...rows.map((r) => TileCard(leading: const CircleAvatar(child: Icon(Icons.receipt)), title: r['customer_name'] as String? ?? '-', subtitle: H.toJalali(r['date'] as String?), trailing: H.money(r['total']), accent: AppColors.success)),
        ]);
      });
  }
  FutureBuilder<List<Map<String, dynamic>>> _inventoryReport(Store s) {
    // v41: گزارش موجودی تعمیر شد — کوئری ساده‌تر و ایمن، با استفاده از store.materials
    // که همیشه به‌روز است (به‌جای کوئری مستقیم SQL که ممکن است staleness داشته باشد).
    // v51: اگر فیلتر تاریخ set شده، به‌جای snapshot فعلی، حرکت‌های ورودی/خروجی
    // هر ماده در بازه انتخاب‌شده را نشان می‌دهد (گزارش گردش انبار).
    final hasDateFilter = _fromDate.isNotEmpty || _toDate.isNotEmpty;
    return FutureBuilder(future: () async {
      if (hasDateFilter) {
        // ---- گزارش گردش انبار در بازه تاریخ ----
        // برای هر ماده فعال: مجموع ورودی (in) و خروجی (out) در بازه
        final cond = _dateCond('date');
        final rows = await DB.rawQuery(
          "SELECT m.id, m.name, m.code, m.type, m.unit_id, "
          "COALESCE((SELECT SUM(quantity) FROM stock_movements sm WHERE sm.material_id = m.id AND sm.type='in' AND $cond), 0) AS qty_in, "
          "COALESCE((SELECT SUM(quantity) FROM stock_movements sm WHERE sm.material_id = m.id AND sm.type='out' AND $cond), 0) AS qty_out, "
          "m.cost, m.sell_price "
          "FROM materials m WHERE m.is_active = 1 "
          "ORDER BY (m.type='finished') DESC, m.name ASC");
        final out = <Map<String, dynamic>>[];
        for (final r in rows) {
          final qIn = (r['qty_in'] as num?)?.toDouble() ?? 0;
          final qOut = (r['qty_out'] as num?)?.toDouble() ?? 0;
          final net = qIn - qOut;
          out.add({
            'id': r['id'], 'name': r['name'] as String, 'code': r['code'] as String,
            'type': r['type'] as String, 'symbol': s.unitName(r['unit_id'] as int?) ?? '-',
            'qty_in': qIn, 'qty_out': qOut, 'net': net,
            'cost': (r['cost'] as num?)?.toDouble() ?? 0,
            'sell_price': (r['sell_price'] as num?)?.toDouble() ?? 0,
            'has_move': qIn.abs() > 0.0001 || qOut.abs() > 0.0001,
          });
        }
        return out;
      }
      // ---- از store.materials استفاده می‌کنیم (همگام با Cache) ----
      // این ریشه‌ای‌تر از کوئری SQL است چون بعد از هر تغییر به‌روز می‌شود.
      final rows = <Map<String, dynamic>>[];
      for (final m in s.materials.where((m) => m.isActive)) {
        rows.add({
          'id': m.id,
          'name': m.name,
          'code': m.code,
          'stock': m.stock,
          'min_stock': m.minStock,
          'cost': m.cost,
          'sell_price': m.sellPrice,
          'type': m.type,
          'symbol': s.unitName(m.unitId) ?? '-',
        });
      }
      // مرتب: اول کیک‌های تولیدی، بعد مواد اولیه (حروف الفبا)
      rows.sort((a, b) {
        final aF = a['type'] == 'finished' ? 1 : 0;
        final bF = b['type'] == 'finished' ? 1 : 0;
        if (aF != bF) return bF - aF;  // finished اول
        return (a['name'] as String).compareTo(b['name'] as String);
      });
      return rows;
    }(),
      builder: (_, snap) {
        // ---- حالت loading ----
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(strokeWidth: 2)));
        }
        // ---- حالت خطا ----
        if (snap.hasError) {
          return Center(child: Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, size: 40, color: AppColors.danger),
            const SizedBox(height: 12),
            Text('خطا در بارگذاری موجودی: ${snap.error}', textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: AppColors.danger)),
          ])));
        }
        final rows = snap.data ?? [];
        // ---- v51: حالت فیلتر تاریخ → گزارش گردش انبار (ورودی/خروجی/خالص) ----
        if (hasDateFilter) {
          final withMoves = rows.where((r) => r['has_move'] == true).toList();
          final finishedRowsM = withMoves.where((r) => r['type'] == 'finished').toList();
          final rawRowsM = withMoves.where((r) => r['type'] != 'finished').toList();
          double totalIn = 0, totalOut = 0;
          for (final r in withMoves) {
            totalIn += (r['qty_in'] as num?)?.toDouble() ?? 0;
            totalOut += (r['qty_out'] as num?)?.toDouble() ?? 0;
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            ReportHeader(title: 'گزارش گردش انبار', storeName: _storeName, date: H.today(), subtitle: _rangeLabel()),
            GridView.count(crossAxisCount: 3, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 1.4,
              children: [
                StatCard(title: 'جمع ورودی', value: H.num(totalIn), icon: Icons.south_west, color: AppColors.success),
                StatCard(title: 'جمع خروجی', value: H.num(totalOut), icon: Icons.north_east, color: AppColors.danger),
                StatCard(title: 'خالص گردش', value: H.num(totalIn - totalOut), icon: Icons.sync_alt, color: AppColors.primary),
              ]),
            const SizedBox(height: 16),
            if (withMoves.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: Text('هیچ حرکت انباری در این بازه ثبت نشده.',
              style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Color(0xFF8B7E6A)))))
            else ...[
              if (finishedRowsM.isNotEmpty) ...[
                SectionTitle(title: 'کیک‌های تولیدی (${H.num(finishedRowsM.length)})'),
                ...finishedRowsM.map((r) {
                  final qIn = (r['qty_in'] as num?)?.toDouble() ?? 0;
                  final qOut = (r['qty_out'] as num?)?.toDouble() ?? 0;
                  final net = (r['net'] as num?)?.toDouble() ?? 0;
                  return TileCard(leading: CircleAvatar(backgroundColor: AppColors.moduleColors['finished_products']!.withOpacity(0.12), child: Icon(Icons.bakery_dining_rounded, color: AppColors.moduleColors['finished_products']!)),
                    title: r['name'] as String, subtitle: 'کد: ${r['code']} • ورودی: ${H.qty(qIn, r['symbol'] as String?)} • خروجی: ${H.qty(qOut, r['symbol'] as String?)}',
                    trailing: 'خالص: ${H.qty(net, r['symbol'] as String?)}', accent: net >= 0 ? AppColors.success : AppColors.danger);
                }),
                const SizedBox(height: 16),
              ],
              SectionTitle(title: 'مواد اولیه (${H.num(rawRowsM.length)})'),
              ...rawRowsM.map((r) {
                final qIn = (r['qty_in'] as num?)?.toDouble() ?? 0;
                final qOut = (r['qty_out'] as num?)?.toDouble() ?? 0;
                final net = (r['net'] as num?)?.toDouble() ?? 0;
                return TileCard(leading: CircleAvatar(backgroundColor: AppColors.info.withOpacity(0.12), child: Icon(Icons.inventory_2, color: AppColors.info)),
                  title: r['name'] as String, subtitle: 'کد: ${r['code']} • ورودی: ${H.qty(qIn, r['symbol'] as String?)} • خروجی: ${H.qty(qOut, r['symbol'] as String?)}',
                  trailing: 'خالص: ${H.qty(net, r['symbol'] as String?)}', accent: net >= 0 ? AppColors.success : AppColors.danger);
              }),
            ],
          ]);
        }
        // ---- ارزش کل انبار = ارزش مواد + ارزش کیک‌ها (با بهای تمام‌شده) ----
        double rawValue = 0, finishedValue = 0;
        for (final r in rows) {
          final stock = (r['stock'] as num?)?.toDouble() ?? 0;
          final cost = (r['cost'] as num?)?.toDouble() ?? 0;
          final v = stock * cost;
          if (r['type'] == 'finished') finishedValue += v; else rawValue += v;
        }
        final rawRows = rows.where((r) => r['type'] != 'finished').toList();
        final finishedRows = rows.where((r) => r['type'] == 'finished').toList();
        // ---- حالت خالی — هیچ ماده/محصول فعالی در سیستم نیست ----
        if (rows.isEmpty) {
          return ListView(padding: const EdgeInsets.all(16), children: [
            ReportHeader(title: 'گزارش موجودی انبار', storeName: _storeName, date: H.today(), subtitle: 'هنوز هیچ ماده یا محصولی ثبت نشده'),
            Center(child: Padding(padding: const EdgeInsets.symmetric(vertical: 60), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.inventory_2_outlined, size: 56, color: AppColors.warning.withOpacity(0.6)),
              const SizedBox(height: 12),
              const Text('هنوز هیچ ماده/محصول فعالی ثبت نشده است.',
                style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, color: Color(0xFF8B7E6A))),
              const SizedBox(height: 6),
              const Text('برای دیدن این گزارش، ابتدا در بخش «مواد اولیه» کالاها را اضافه کنید یا در بخش «تولید» محصول تولیدی بسازید.',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFFA89880))),
            ]))),
          ]);
        }
        return ListView(padding: const EdgeInsets.all(16), children: [
          ReportHeader(title: 'گزارش موجودی انبار', storeName: _storeName, date: H.today(), subtitle: 'ارزش کل و وضعیت مواد و محصولات'),
          GridView.count(crossAxisCount: 3, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 1.4,
            children: [
              StatCard(title: 'ارزش کل انبار', value: H.moneyShort(rawValue + finishedValue), icon: Icons.warehouse, color: AppColors.warning),
              StatCard(title: 'ارزش مواد اولیه', value: H.moneyShort(rawValue), icon: Icons.inventory_2, color: AppColors.moduleColors['materials']!),
              StatCard(title: 'ارزش کیک تولیدی', value: H.moneyShort(finishedValue), icon: Icons.bakery_dining_rounded, color: AppColors.moduleColors['finished_products']!),
            ]),
          const SizedBox(height: 16),
          if (finishedRows.isNotEmpty) ...[
            SectionTitle(title: 'کیک‌های تولیدی (${H.num(finishedRows.length)})'),
            ...finishedRows.map((r) {
              final stock = (r['stock'] as num?)?.toDouble() ?? 0;
              final minStock = (r['min_stock'] as num?)?.toDouble() ?? 0;
              final cost = (r['cost'] as num?)?.toDouble() ?? 0;
              final low = stock <= minStock;
              return TileCard(leading: CircleAvatar(backgroundColor: (low ? AppColors.danger : AppColors.moduleColors['finished_products']!).withOpacity(0.12), child: Icon(low ? Icons.warning : Icons.bakery_dining_rounded, color: low ? AppColors.danger : AppColors.moduleColors['finished_products']!)),
                title: r['name'] as String, subtitle: 'کد: ${r['code']} • موجودی: ${H.qty(stock, r['symbol'] as String?)} • بهای تمام‌شده: ${H.money(cost)}',
                trailing: H.money(stock * cost), accent: low ? AppColors.danger : AppColors.moduleColors['finished_products']!);
            }),
            const SizedBox(height: 16),
          ],
          SectionTitle(title: 'مواد اولیه (${H.num(rawRows.length)})'),
          if (rawRows.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('هیچ ماده اولیه‌ای ثبت نشده.',
            style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A)))),
          ...rawRows.map((r) {
            final stock = (r['stock'] as num?)?.toDouble() ?? 0;
            final minStock = (r['min_stock'] as num?)?.toDouble() ?? 0;
            final cost = (r['cost'] as num?)?.toDouble() ?? 0;
            final low = stock <= minStock;
            return TileCard(leading: CircleAvatar(backgroundColor: (low ? AppColors.danger : AppColors.info).withOpacity(0.12), child: Icon(low ? Icons.warning : Icons.inventory_2, color: low ? AppColors.danger : AppColors.info)),
              title: r['name'] as String, subtitle: 'کد: ${r['code']} • موجودی: ${H.qty(stock, r['symbol'] as String?)}',
              trailing: H.money(stock * cost), accent: low ? AppColors.danger : AppColors.info);
          }),
        ]);
      });
  }
  Widget _profitReport(Store s) {
    // باگ: گزارش سود/زیان فقط بر اساس stock_consumptions محاسبه می‌شد که فقط برای فروش‌هایی که
    // material_id داشتند کار می‌کرد. فروش اقلام بدون material_id (مثل اقلام دستی) در بهای تمام‌شده لحاظ نمی‌شد.
    // حل: محاسبه بهای تمام‌شده از جدول sale_items (cost_price) که برای همه اقلام ثبت می‌شود.
    // v13: هزینه‌های جاری (دسته‌بندی‌شده) به سود خالص اضافه شد.
    // v48fix3: استفاده از _dateCond برای هزینه‌ها (طرف خالی نادیده گرفته می‌شود).
    final expWhere = _dateCond('date');
    return FutureBuilder(future: Future.wait([
      // v71fix: درآمد فروش = SUM(sales.total) - SUM(sale_returns.total)
      // تا فاکتور برگشت‌خورده به‌عنوان فروش کامل شمرده نشود.
      DB.rawFirst("""
        SELECT (COALESCE((SELECT SUM(total) FROM sales WHERE 1=1$_dateWhere), 0)
              - COALESCE((SELECT SUM(sr.total) FROM sale_returns sr
                          INNER JOIN sales s ON s.id = sr.sale_id
                          WHERE 1=1$_dateWhere), 0)) AS s
      """),
      // ---- بهای تمام‌شده واقعی فروش = (مقدار × بهای تمام‌شده) از sale_items
      //      v71fix: منهای بهای تمام‌شده اقلام برگشتی (sale_return_items × cost_price از sale_items متناظر) ----
      DB.rawFirst("""
        SELECT (COALESCE((SELECT SUM(si.quantity * si.cost_price) FROM sale_items si
                          INNER JOIN sales s ON s.id = si.sale_id
                          WHERE 1=1$_dateWhere), 0)
              - COALESCE((SELECT SUM(sri.quantity * si.cost_price) FROM sale_return_items sri
                          INNER JOIN sale_items si ON si.id = sri.sale_item_id
                          INNER JOIN sale_returns sr ON sr.id = sri.sale_return_id
                          INNER JOIN sales s ON s.id = sr.sale_id
                          WHERE 1=1$_dateWhere), 0)) AS c
      """),
      // ---- جمع تخفیف‌ها ----
      DB.rawFirst("SELECT COALESCE(SUM(discount),0) d FROM sales WHERE 1=1$_dateWhere"),
      // ---- جمع مالیات ----
      DB.rawFirst("SELECT COALESCE(SUM(tax),0) t FROM sales WHERE 1=1$_dateWhere"),
      // ---- جمع هزینه‌های اضافی فاکتور ----
      DB.rawFirst("""
        SELECT COALESCE(SUM(sc.amount),0) c
        FROM sale_charges sc
        INNER JOIN sales s ON s.id = sc.sale_id
        WHERE 1=1$_dateWhere
      """),
      // ---- جمع پرداختی‌ها (v63: فقط نقدی + چک‌های وصول‌شده، نه چک pending) ----
      // نقدی = SUM(account_transactions با ref_type='sale' که sale در بازه باشد)
      // چک cleared = SUM(cheques با sale_id و status='cleared' که sale در بازه باشد)
      // $_dateWhere از alias s استفاده می‌کند، پس در JOIN از alias s استفاده می‌کنیم.
      DB.rawFirst("""
        SELECT (
          COALESCE((SELECT SUM(at.amount) FROM account_transactions at
                    INNER JOIN sales s ON s.id = at.ref_id
                    WHERE at.ref_type = 'sale' $_dateWhere), 0)
          +
          COALESCE((SELECT SUM(cq.amount) FROM cheques cq
                    INNER JOIN sales s ON s.id = cq.sale_id
                    WHERE cq.status = 'cleared' $_dateWhere), 0)
        ) AS p
      """),
      // ---- تعداد فاکتورها ----
      DB.rawFirst("SELECT COUNT(*) n FROM sales WHERE 1=1$_dateWhere"),
      // ---- جمع هزینه‌های جاری (v13) ----
      DB.rawFirst("SELECT COALESCE(SUM(amount),0) e FROM expenses WHERE $expWhere"),
      // ---- تفکیک هزینه‌های جاری بر اساس دسته (v13) ----
      DB.rawQuery("SELECT category, COALESCE(SUM(amount),0) e FROM expenses WHERE $expWhere GROUP BY category ORDER BY e DESC"),
    ]),
      builder: (_, snap) {
        // نکته: $_dateWhere از alias s استفاده می‌کند، پس در JOINها از همان alias استفاده می‌کنیم.
        // v34: cast صریح به Map<String, dynamic>? برای رفع خطای type در Dart 3.5+
        final d = snap.data;
        Map<String, dynamic>? row(int i) => d == null || i >= d.length ? null : (d[i] as Map<String, dynamic>?);
        final revenue = (row(0)?['s'] as num?)?.toDouble() ?? 0;
        final salesCogs = (row(1)?['c'] as num?)?.toDouble() ?? 0;
        final discount = (row(2)?['d'] as num?)?.toDouble() ?? 0;
        final tax = (row(3)?['t'] as num?)?.toDouble() ?? 0;
        final charges = (row(4)?['c'] as num?)?.toDouble() ?? 0;
        final paid = (row(5)?['p'] as num?)?.toDouble() ?? 0;
        final count = (row(6)?['n'] as num?)?.toInt() ?? 0;
        final expenses = (row(7)?['e'] as num?)?.toDouble() ?? 0;
        final expByCat = (d != null && d.length > 8 ? (d[8] as List?) : null)?.map((r) => <String, dynamic>{
          'category': (r as Map<String, dynamic>)['category'] as String? ?? 'other',
          'amount': ((r)['e'] as num?)?.toDouble() ?? 0,
        }).toList() ?? [];
        // ---- سود ناخالص = درآمد - بهای تمام‌شده ----
        // (تخفیف، مالیات و هزینه‌های اضافی روی سود خالص تأثیر دارند)
        final grossProfit = revenue - salesCogs;
        // ---- سود عملیاتی = سود ناخالص - کسورات فاکتور ----
        final operatingProfit = grossProfit - discount - charges;
        // ---- سود خالص نهایی = سود عملیاتی - هزینه‌های جاری کسب‌وکار ----
        final netProfit = operatingProfit - expenses;
        return ListView(padding: const EdgeInsets.all(16), children: [
          ReportHeader(title: 'گزارش سود و زیان', storeName: _storeName, date: H.today(), subtitle: '${_rangeLabel()} • محاسبه بر اساس بهای تمام‌شده اقلام و هزینه‌های جاری'),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
            Text(netProfit >= 0 ? 'سود خالص نهایی' : 'زیان خالص نهایی', style: const TextStyle(fontSize: 14, color: Color(0xFF8B7E6A))),
            const SizedBox(height: 6),
            Text(H.money(netProfit.abs()), style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: netProfit >= 0 ? AppColors.success : AppColors.danger)),
            const SizedBox(height: 4),
            Text('($count فاکتور • پس از کسر هزینه‌های جاری)', style: const TextStyle(fontSize: 11, color: Color(0xFF8B7E6A))),
          ]))),
          const SizedBox(height: 16),
          GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 2.5,
            children: [
              StatCard(title: 'درآمد فروش', value: H.moneyShort(revenue), icon: Icons.trending_up, color: AppColors.success),
              StatCard(title: 'بهای تمام‌شده فروش', value: H.moneyShort(salesCogs), icon: Icons.trending_down, color: AppColors.danger),
              StatCard(title: 'سود ناخالص', value: H.moneyShort(grossProfit), icon: Icons.savings, color: grossProfit >= 0 ? AppColors.success : AppColors.danger),
              StatCard(title: 'سود عملیاتی', value: H.moneyShort(operatingProfit), icon: Icons.account_balance_wallet, color: operatingProfit >= 0 ? AppColors.success : AppColors.danger),
              StatCard(title: 'هزینه‌های جاری', value: H.moneyShort(expenses), icon: Icons.receipt_long_rounded, color: AppColors.moduleColors['expenses'] ?? AppColors.warning),
              StatCard(title: 'سود خالص نهایی', value: H.moneyShort(netProfit), icon: Icons.verified_rounded, color: netProfit >= 0 ? AppColors.success : AppColors.danger),
            ]),
          const SizedBox(height: 16),
          Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
            _plRow('درآمد فروش ناخالص', H.money(revenue), AppColors.success),
            _plRow('بهای تمام‌شده فروش', H.money(salesCogs), AppColors.danger),
            const Divider(height: 16),
            _plRow('سود ناخالص', H.money(grossProfit), grossProfit >= 0 ? AppColors.success : AppColors.danger, bold: true),
            if (discount > 0) _plRow('تخفیف', H.money(discount), AppColors.warning),
            if (charges > 0) _plRow('هزینه‌های اضافی فاکتور', H.money(charges), AppColors.warning),
            if (tax > 0) _plRow('مالیات (دریافتی از مشتری)', H.money(tax), AppColors.info),
            const Divider(height: 16),
            _plRow('سود عملیاتی', H.money(operatingProfit), operatingProfit >= 0 ? AppColors.success : AppColors.danger, bold: true),
            const Divider(height: 16),
            // ---- تفکیک هزینه‌های جاری بر اساس دسته (v13) ----
            _plRow('هزینه‌های جاری (مجموع)', H.money(expenses), AppColors.danger),
            if (expByCat.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 12, top: 4), child: Column(children: [
              for (final e in expByCat)
                _plRow('  • ${expenseCategoryById(e['category'] as String).title}', H.money((e['amount'] as num).toDouble()), AppColors.warning),
            ])),
            const Divider(height: 16),
            _plRow('سود/زیان خالص نهایی', H.money(netProfit), netProfit >= 0 ? AppColors.success : AppColors.danger, bold: true),
            const Divider(height: 16),
            _plRow('دریافتی از مشتری', H.money(paid), AppColors.info),
            // v71fix: مطالبات معوق = max(0, revenue - paid). در فاکتور برگشت‌کامل
            // revenue=0 و paid>0 است (پول نزد ما)، پس مطالبات منفی نشود.
            _plRow('مطالبات معوق', H.money((revenue - paid).clamp(0.0, double.infinity)), AppColors.danger),
          ]))),
        ]);
      });
  }
  Widget _plRow(String label, String value, Color color, {bool bold = false}) {
    return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
      Expanded(child: Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, color: const Color(0xFF6B5D4F)))),
      Text(value, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: bold ? FontWeight.w700 : FontWeight.w600, color: color)),
    ]));
  }
  FutureBuilder _productionReport(Store s) {
    // v48fix3: فیلتر تاریخ بر اساس planned_date (یا created_at) به تولید اضافه شد.
    // اگر planned_date خالی است (تولیدات قدیمی)، از created_at استفاده می‌کنیم.
    final prodWhereWithFallback = _dateCond("COALESCE(NULLIF(planned_date,''), created_at)");
    return FutureBuilder(future: Future.wait([
      DB.rawQuery("SELECT p.status, COUNT(*) c FROM productions p WHERE $prodWhereWithFallback GROUP BY p.status"),
      DB.rawQuery("SELECT COUNT(*) c FROM productions p WHERE $prodWhereWithFallback"),
      DB.rawQuery("SELECT COALESCE(SUM(produced_qty),0) q FROM productions p WHERE status='done' AND $prodWhereWithFallback"),
    ]),
      builder: (_, snap) {
        final d = snap.data;
        final rows = (d != null && d.isNotEmpty ? (d[0] as List?) : null)?.map((r) => r as Map<String, dynamic>).toList() ?? <Map<String, dynamic>>[];
        int total = 0;
        double totalProduced = 0.0;
        if (d != null && d.length > 1) {
          final lst1 = d[1] as List?;
          if (lst1 != null && lst1.isNotEmpty) {
            final m = lst1[0] as Map?;
            total = (m?['c'] as num?)?.toInt() ?? 0;
          }
        }
        if (d != null && d.length > 2) {
          final lst2 = d[2] as List?;
          if (lst2 != null && lst2.isNotEmpty) {
            final m = lst2[0] as Map?;
            totalProduced = (m?['q'] as num?)?.toDouble() ?? 0.0;
          }
        }
        return ListView(padding: const EdgeInsets.all(16), children: [
          ReportHeader(title: 'گزارش تولید', storeName: _storeName, date: H.today(), subtitle: '${_rangeLabel()} • توزیع تولیدات بر اساس وضعیت'),
          GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 2.6,
            children: [StatCard(title: 'تعداد تولید', value: H.num(total), icon: Icons.precision_manufacturing, color: AppColors.info), StatCard(title: 'کیک تولیدشده', value: H.num(totalProduced), icon: Icons.bakery_dining_rounded, color: AppColors.success)]),
          const SizedBox(height: 16),
          if (rows.isNotEmpty) Card(child: Padding(padding: const EdgeInsets.all(12), child: SizedBox(height: 150, child: _ReportPieChart(rows: rows, total: total)))),
          const SizedBox(height: 16),
          SectionTitle(title: 'وضعیت تولید'),
          ...rows.map((r) {
            final st = r['status'] as String;
            final label = switch (st) { 'planned' => 'برنامه‌ریزی', 'in_progress' => 'در حال اجرا', 'done' => 'تکمیل', 'canceled' => 'لغو', _ => st };
            return TileCard(leading: const CircleAvatar(child: Icon(Icons.precision_manufacturing)), title: label, subtitle: 'وضعیت', trailing: H.num(r['c']), accent: AppColors.success);
          }),
        ]);
      });
  }

  // ---- v33: گزارش هزینه‌های جاری (دسته‌بندی‌شده) ----
  // کاربر درخواست کرد: «هزینه‌های جاری (بخش جدید + در گزارش‌ها) دسته‌بندی بشه»
  // این گزارش تفکیک هزینه‌ها را بر اساس دسته‌بندی نشان می‌دهد + لیست ریز هزینه‌ها در بازه تاریخ.
  Widget _expensesReport(Store s) {
    final expWhere = _dateCond('date');
    return FutureBuilder(future: Future.wait([
      DB.rawFirst("SELECT COALESCE(SUM(amount),0) e FROM expenses WHERE $expWhere"),
      DB.rawQuery("SELECT category, COALESCE(SUM(amount),0) e FROM expenses WHERE $expWhere GROUP BY category ORDER BY e DESC"),
      DB.rawQuery("SELECT code, title, category, amount, date FROM expenses WHERE $expWhere ORDER BY date DESC, id DESC LIMIT 100"),
    ]),
      builder: (_, snap) {
        // v34: cast صریح به Map<String, dynamic>? برای رفع خطای type در Dart 3.5+
        final d = snap.data;
        Map<String, dynamic>? row(int i) => d == null || i >= d.length ? null : (d[i] as Map<String, dynamic>?);
        final total = (row(0)?['e'] as num?)?.toDouble() ?? 0;
        final byCat = (d != null && d.length > 1 ? (d[1] as List?) : null)?.map((r) => <String, dynamic>{
          'category': (r as Map<String, dynamic>)['category'] as String? ?? 'other',
          'amount': ((r)['e'] as num?)?.toDouble() ?? 0,
        }).toList() ?? [];
        final rows = (d != null && d.length > 2 ? (d[2] as List?) : null)?.map((r) => r as Map<String, dynamic>).toList() ?? [];
        return ListView(padding: const EdgeInsets.all(16), children: [
          ReportHeader(title: 'گزارش هزینه‌های جاری', storeName: _storeName, date: H.today(), subtitle: '${_rangeLabel()} • تفکیک بر اساس دسته‌بندی'),
          // ---- باکس مجموع کل ----
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
            const Text('مجموع هزینه‌های جاری', style: TextStyle(fontSize: 14, color: Color(0xFF8B7E6A))),
            const SizedBox(height: 6),
            Text(H.money(total), style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: AppColors.moduleColors['expenses']!)),
            const SizedBox(height: 4),
            Text('(${H.num(rows.length)} سند • ${H.num(byCat.length)} دسته)', style: const TextStyle(fontSize: 11, color: Color(0xFF8B7E6A))),
          ]))),
          const SizedBox(height: 16),
          // ---- تفکیک دسته‌بندی با نوار پیشرفت ----
          if (byCat.isNotEmpty) ...[
            SectionTitle(title: 'تفکیک بر اساس دسته (${H.num(byCat.length)})'),
            ...byCat.map((e) {
              final cat = expenseCategoryById(e['category'] as String);
              final amt = (e['amount'] as num).toDouble();
              final pct = total > 0 ? (amt / total * 100) : 0.0;
              return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(child: Row(children: [
                      Icon(cat.icon, size: 16, color: cat.color),
                      const SizedBox(width: 6),
                      Expanded(child: Text(cat.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600))),
                    ])),
                    const SizedBox(width: 8),
                    Text(H.money(amt), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 6),
                    Text('${H.num(pct.toStringAsFixed(1))}٪', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: cat.color, fontWeight: FontWeight.w700)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: pct / 100, minHeight: 6, backgroundColor: cat.color.withOpacity(0.12), valueColor: AlwaysStoppedAnimation<Color>(cat.color))),
              ]));
            }),
            const SizedBox(height: 16),
          ],
          // ---- لیست ریز هزینه‌ها ----
          SectionTitle(title: 'ریز هزینه‌ها (${H.num(rows.length)})'),
          if (rows.isEmpty)
            const Card(child: ListTile(leading: Icon(Icons.receipt_long_rounded, color: Color(0xFF8B7E6A)), title: Text('هیچ هزینه‌ای در این بازه ثبت نشده')))
          else
            ...rows.map((r) {
              final cat = expenseCategoryById(r['category'] as String? ?? 'other');
              final amt = (r['amount'] as num?)?.toDouble() ?? 0;
              return TileCard(
                leading: CircleAvatar(backgroundColor: cat.color.withOpacity(0.12), child: Icon(cat.icon, color: cat.color, size: 18)),
                title: r['title'] as String? ?? '',
                subtitle: '${H.toJalali(r['date'] as String?)} • ${cat.title} • کد: ${r['code'] ?? '-'}',
                trailing: H.money(amt),
                accent: AppColors.danger,
              );
            }),
        ]);
      });
  }

  // ---- v73: تب ترازنامه و یکپارچگی (Balance Sheet + Integrity Check) ----
  Widget _balanceSheetReport(Store s) {
    return FutureBuilder(future: Future.wait<dynamic>([
      LedgerService.balanceSheet(),
      LedgerService.integrityCheck(),
    ]),
      builder: (_, snap) {
        final d = snap.data;
        final Map<String, double>? bs = d != null && d.length > 0 ? (d[0] as Map<String, double>) : null;
        final List<String>? issues = d != null && d.length > 1 ? (d[1] as List<String>) : null;
        if (bs == null || issues == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(padding: const EdgeInsets.all(16), children: [
          ReportHeader(title: 'ترازنامه و یکپارچگی', storeName: _storeName, date: H.today(),
            subtitle: 'دارایی‌ها، بدهی‌ها و سرمایه — بر اساس اصول حسابداری'),
          // ---- باکس دارایی‌ها ----
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.account_balance_wallet_rounded, color: AppColors.success, size: 20),
              const SizedBox(width: 8),
              const Text('دارایی‌ها', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 12),
            _bsRow('صندوق و بانک', bs['cash'] ?? 0, AppColors.success),
            _bsRow('مطالبات از مشتریان', bs['receivables'] ?? 0, AppColors.success),
            _bsRow('ارزش انبار', bs['inventory'] ?? 0, AppColors.success),
            _bsRow('چک‌های دریافتی (در جریان)', bs['cheques_pending'] ?? 0, AppColors.success),
            const Divider(height: 20),
            _bsRow('مجموع دارایی‌ها', bs['assets'] ?? 0, AppColors.success, bold: true),
          ]))),
          const SizedBox(height: 16),
          // ---- باکس بدهی‌ها ----
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.account_balance_rounded, color: AppColors.danger, size: 20),
              const SizedBox(width: 8),
              const Text('بدهی‌ها', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 12),
            _bsRow('بدهی به تأمین‌کنندگان', bs['payables'] ?? 0, AppColors.danger),
            _bsRow('چک‌های پرداختی (در جریان)', bs['cheques_payable'] ?? 0, AppColors.danger),
            const Divider(height: 20),
            _bsRow('مجموع بدهی‌ها', bs['liabilities'] ?? 0, AppColors.danger, bold: true),
          ]))),
          const SizedBox(height: 16),
          // ---- باکس سرمایه ----
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.savings_rounded, color: AppColors.primary, size: 20),
              const SizedBox(width: 8),
              const Text('سرمایه (دارایی − بدهی)', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 12),
            _bsRow('سرمایه خالص', bs['equity'] ?? 0, AppColors.primary, bold: true),
          ]))),
          const SizedBox(height: 16),
          // ---- بخش یکپارچگی ----
          SectionTitle(title: 'بررسی یکپارچگی حسابداری (${issues.isEmpty ? "سالم" : "${issues.length} اختلاف"})'),
          if (issues.isEmpty)
            Card(child: ListTile(leading: Icon(Icons.verified_rounded, color: AppColors.success, size: 32),
              title: const Text('همه اعداد موجودی با فرمول‌های اصولی همخوان هستند',
                style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600)),
              subtitle: const Text('sale.paid = نقدی + چک cleared • accounts.balance = SUM(txn) • purchase.paid = نقدی + چک cleared',
                style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11))))
          else
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.warning_amber_rounded, color: AppColors.danger, size: 20),
                const SizedBox(width: 8),
                Text('${issues.length} اختلاف در یکپارچگی یافت شد', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.danger)),
              ]),
              const SizedBox(height: 8),
              ...issues.map((issue) => Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('• ', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.danger)),
                Expanded(child: Text(issue, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11))),
              ]))),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),
              ElevatedButton.icon(onPressed: () async {
                await LedgerService.rebuildBalances();
                await s.refreshAll();
                setState(() {});
                if (context.mounted) showSuccess(context, 'اعداد موجودی بازسازی شد');
              }, icon: const Icon(Icons.auto_fix_high_rounded), label: const Text('بازسازی اعداد موجودی')),
            ]))),
          const SizedBox(height: 16),
        ]);
      });
  }

  Widget _bsRow(String label, double value, Color color, {bool bold = false}) {
    return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: bold ? 14 : 12, fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
        Text(H.money(value), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: bold ? 14 : 12, fontWeight: bold ? FontWeight.w700 : FontWeight.w600, color: color)),
      ],
    ));
  }

  // ---- چاپ / ذخیره PDF گزارش جاری ----
  Future<void> _printReport(Store s) async {
    try {
      final si = s.storeInfo;
      final title = _tabTitles[_tab];
      pw.Font? fontReg, fontBold;
      try {
        fontReg = pw.Font.ttf(await rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf'));
        fontBold = pw.Font.ttf(await rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf'));
      } catch (_) {}
      final theme = (fontReg != null && fontBold != null) ? pw.ThemeData.withFont(base: fontReg, bold: fontBold) : pw.ThemeData();
      final List<pw.Widget> body = [];
      if (_tab == 0) {
        final rows = await DB.rawQuery("SELECT s.date, s.total, c.name customer_name FROM sales s LEFT JOIN customers c ON c.id = s.customer_id WHERE 1=1$_dateWhere ORDER BY s.id DESC LIMIT 50");
        final total = rows.fold<double>(0, (sum, r) => sum + (r['total'] as num?)!.toDouble());
        body.addAll([pw.Text('فروش کل: ${H.money(total)}', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)), pw.SizedBox(height: 8),
          pw.Table.fromTextArray(cellAlignment: pw.Alignment.centerRight, headerAlignment: pw.Alignment.centerRight,
            headers: ['تاریخ', 'مشتری', 'مبلغ'],
            data: rows.map((r) => [H.toJalali(r['date'] as String?), r['customer_name'] ?? '-', H.money((r['total'] as num?)?.toDouble() ?? 0)]).toList())]);
      } else if (_tab == 1) {
        // v51: اگر فیلتر تاریخ set شده → گردش انبار (ورودی/خروجی) چاپ شود
        final hasDateFilter = _fromDate.isNotEmpty || _toDate.isNotEmpty;
        if (hasDateFilter) {
          final cond = _dateCond('date');
          final rows = await DB.rawQuery(
            "SELECT m.name, m.code, m.type, m.unit_id, "
            "COALESCE((SELECT SUM(quantity) FROM stock_movements sm WHERE sm.material_id = m.id AND sm.type='in' AND $cond), 0) AS qty_in, "
            "COALESCE((SELECT SUM(quantity) FROM stock_movements sm WHERE sm.material_id = m.id AND sm.type='out' AND $cond), 0) AS qty_out "
            "FROM materials m WHERE m.is_active = 1 ORDER BY CASE WHEN type='finished' THEN 0 ELSE 1 END, m.name");
          final withMoves = rows.where((r) {
            final qIn = (r['qty_in'] as num?)?.toDouble() ?? 0;
            final qOut = (r['qty_out'] as num?)?.toDouble() ?? 0;
            return qIn.abs() > 0.0001 || qOut.abs() > 0.0001;
          }).toList();
          body.addAll([
            pw.Text('گزارش گردش انبار — ${_rangeLabel()}', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            pw.Table.fromTextArray(cellAlignment: pw.Alignment.centerRight, headerAlignment: pw.Alignment.centerRight,
              headers: ['کالا', 'کد', 'ورودی', 'خروجی', 'خالص'],
              data: withMoves.map((r) {
                final qIn = (r['qty_in'] as num?)?.toDouble() ?? 0;
                final qOut = (r['qty_out'] as num?)?.toDouble() ?? 0;
                final net = qIn - qOut;
                return [r['name'] ?? '', r['code'] ?? '', H.num(qIn), H.num(qOut), H.num(net)];
              }).toList()),
          ]);
        } else {
          final rows = await DB.rawQuery("SELECT name, code, stock, cost, sell_price, type, symbol FROM materials m LEFT JOIN units u ON u.id = m.unit_id WHERE m.is_active = 1 ORDER BY CASE WHEN type = 'finished' THEN 0 ELSE 1 END, m.name");
          double rawValue = 0, finishedValue = 0;
          for (final r in rows) {
            final stock = (r['stock'] as num?)?.toDouble() ?? 0;
            final cost = (r['cost'] as num?)?.toDouble() ?? 0;
            final v = stock * cost;
            if (r['type'] == 'finished') finishedValue += v; else rawValue += v;
          }
          body.addAll([
            pw.Text('ارزش کل انبار: ${H.money(rawValue + finishedValue)}', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
            pw.Text('ارزش مواد اولیه: ${H.money(rawValue)}  •  ارزش کیک تولیدی: ${H.money(finishedValue)}', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
            pw.SizedBox(height: 8),
            pw.Table.fromTextArray(cellAlignment: pw.Alignment.centerRight, headerAlignment: pw.Alignment.centerRight,
              headers: ['نوع', 'کالا', 'کد', 'موجودی', 'بهای تمام‌شده', 'ارزش'],
              data: rows.map((r) {
                final type = r['type'] as String? ?? 'raw';
                final typeLabel = type == 'finished' ? 'کیک' : (type == 'packaging' ? 'بسته‌بندی' : (type == 'raw' ? 'خام' : 'سایر'));
                final stock = (r['stock'] as num?)?.toDouble() ?? 0;
                final cost = (r['cost'] as num?)?.toDouble() ?? 0;
                return [typeLabel, r['name'] ?? '', r['code'] ?? '', H.qty(stock, r['symbol'] as String?), H.money(cost), H.money(stock * cost)];
              }).toList()),
          ]);
        }
      } else if (_tab == 2) {
        final rev = (await DB.rawFirst("SELECT COALESCE(SUM(total),0) s FROM sales WHERE 1=1$_dateWhere"))?['s'];
        final cogsRow = await DB.rawFirst("""
          SELECT COALESCE(SUM(si.quantity * si.cost_price),0) c
          FROM sale_items si INNER JOIN sales s ON s.id = si.sale_id WHERE 1=1$_dateWhere
        """);
        final discRow = await DB.rawFirst("SELECT COALESCE(SUM(discount),0) d FROM sales WHERE 1=1$_dateWhere");
        final chargesRow = await DB.rawFirst("SELECT COALESCE(SUM(sc.amount),0) c FROM sale_charges sc INNER JOIN sales s ON s.id = sc.sale_id WHERE 1=1$_dateWhere");
        final revenue = (rev as num?)?.toDouble() ?? 0;
        final c = (cogsRow?['c'] as num?)?.toDouble() ?? 0;
        final disc = (discRow?['d'] as num?)?.toDouble() ?? 0;
        final charges = (chargesRow?['c'] as num?)?.toDouble() ?? 0;
        final gross = revenue - c;
        final net = gross - disc - charges;
        body.addAll([
          pw.Text('درآمد فروش: ${H.money(revenue)}', style: const pw.TextStyle(fontSize: 11)),
          pw.SizedBox(height: 4),
          pw.Text('بهای تمام‌شده فروش: ${H.money(c)}', style: const pw.TextStyle(fontSize: 11)),
          pw.SizedBox(height: 4),
          pw.Text('سود ناخالص: ${H.money(gross)}', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: gross >= 0 ? PdfColors.green700 : PdfColors.red700)),
          if (disc > 0) pw.Text('تخفیف: ${H.money(disc)}', style: const pw.TextStyle(fontSize: 11)),
          if (charges > 0) pw.Text('هزینه‌های اضافی: ${H.money(charges)}', style: const pw.TextStyle(fontSize: 11)),
          pw.Divider(),
          pw.Text('سود/زیان خالص: ${H.money(net)}', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: net >= 0 ? PdfColors.green700 : PdfColors.red700)),
        ]);
      } else if (_tab == 3) {
        final rows = await DB.rawQuery("SELECT status, COUNT(*) c FROM productions GROUP BY status");
        body.add(pw.Table.fromTextArray(cellAlignment: pw.Alignment.centerRight, headerAlignment: pw.Alignment.centerRight,
          headers: ['وضعیت', 'تعداد'],
          data: rows.map((r) {
            final st = r['status'] as String;
            final label = switch (st) { 'planned' => 'برنامه‌ریزی', 'in_progress' => 'در حال اجرا', 'done' => 'تکمیل', 'canceled' => 'لغو', _ => st };
            return [label, H.num(r['c'])];
          }).toList()));
      } else {
        // ---- v33: گزارش هزینه‌های جاری (PDF) ----
        final expFrom = _fromDate.padLeft(10, '0');
        final expTo = _toDate.padLeft(10, '0');
        final expWhere = (_fromDate.isNotEmpty || _toDate.isNotEmpty)
          ? "date >= '$expFrom' AND date <= '$expTo'"
          : "1=1";
        final totalRow = await DB.rawFirst("SELECT COALESCE(SUM(amount),0) e FROM expenses WHERE $expWhere");
        final total = (totalRow?['e'] as num?)?.toDouble() ?? 0;
        final catRows = await DB.rawQuery("SELECT category, COALESCE(SUM(amount),0) e FROM expenses WHERE $expWhere GROUP BY category ORDER BY e DESC");
        body.add(pw.Text('مجموع هزینه‌های جاری: ${H.money(total)}', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.brown700)));
        body.add(pw.SizedBox(height: 8));
        if (catRows.isNotEmpty) {
          body.add(pw.SizedBox(height: 6));
          body.add(pw.Text('تفکیک بر اساس دسته:', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)));
          body.add(pw.SizedBox(height: 4));
          body.add(pw.Table.fromTextArray(
            cellAlignment: pw.Alignment.centerRight,
            headerAlignment: pw.Alignment.centerRight,
            headers: ['دسته', 'مبلغ', 'درصد'],
            data: catRows.map((r) {
              final cat = expenseCategoryById(r['category'] as String? ?? 'other');
              final amt = (r['e'] as num?)?.toDouble() ?? 0;
              final pct = total > 0 ? (amt / total * 100) : 0.0;
              return [cat.title, H.money(amt), '${H.num(pct.toStringAsFixed(1))}٪'];
            }).toList()));
        }
        final rows = await DB.rawQuery("SELECT code, title, category, amount, date FROM expenses WHERE $expWhere ORDER BY date DESC, id DESC LIMIT 100");
        if (rows.isNotEmpty) {
          body.add(pw.SizedBox(height: 10));
          body.add(pw.Text('ریز هزینه‌ها:', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)));
          body.add(pw.SizedBox(height: 4));
          body.add(pw.Table.fromTextArray(
            cellAlignment: pw.Alignment.centerRight,
            headerAlignment: pw.Alignment.centerRight,
            headers: ['تاریخ', 'عنوان', 'دسته', 'کد', 'مبلغ'],
            data: rows.map((r) {
              final cat = expenseCategoryById(r['category'] as String? ?? 'other');
              return [
                H.toJalali(r['date'] as String?),
                r['title'] as String? ?? '',
                cat.title,
                r['code'] as String? ?? '',
                H.money((r['amount'] as num?)?.toDouble() ?? 0),
              ];
            }).toList()));
        }
      }
      final doc = pw.Document();
      doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4, theme: theme, margin: const pw.EdgeInsets.all(28), build: (ctx) => pw.Directionality(textDirection: pw.TextDirection.rtl, child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Center(child: pw.Text(si?.name ?? AppStrings.appName, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))),
        pw.Center(child: pw.Text(title, style: const pw.TextStyle(fontSize: 13, color: PdfColors.grey700))),
        pw.Center(child: pw.Text('تاریخ: ${H.today()}', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600))),
        pw.Divider(),
        pw.SizedBox(height: 10),
        ...body,
      ]))));
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/report_${_tab}.pdf';
      await File(path).writeAsBytes(await doc.save());
      await _printChannel.invokeMethod('printPdf', {'path': path, 'name': title});
      if (mounted) showSuccess(context, 'گزارش آماده چاپ است؛ پرینتر را انتخاب کنید');
    } catch (e) {
      if (mounted) showError(context, '$e');
    }
  }

  // ============================================================
  // v75-dev بخش ۸: تراز آزمایشی (از journal_lines / دفتر کل)
  // ============================================================
  Widget _trialBalanceReport(Store s) {
    return FutureBuilder<List<Map<String, dynamic>>>(future: LedgerService.trialBalance(
      fromDate: _fromDate.isEmpty ? null : _fromDate,
      toDate: _toDate.isEmpty ? null : _toDate,
    ), builder: (ctx, snap) {
      if (!snap.hasData) return const Center(child: CircularProgressIndicator());
      final rows = snap.data!;
      final totalD = rows.fold<double>(0, (sum, r) => sum + ((r['debit'] as num?)?.toDouble() ?? 0));
      final totalC = rows.fold<double>(0, (sum, r) => sum + ((r['credit'] as num?)?.toDouble() ?? 0));
      final balanced = (totalD - totalC).abs() < 0.01;
      return Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: (balanced ? AppColors.success : AppColors.danger).withOpacity(0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: (balanced ? AppColors.success : AppColors.danger).withOpacity(0.3)),
          ),
          child: Row(children: [
            Icon(balanced ? Icons.check_circle_rounded : Icons.error_outline_rounded, color: balanced ? AppColors.success : AppColors.danger, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(balanced
              ? 'دفتر کل متوازن: بدهکار = بستانکار = ${H.money(totalD)}'
              : 'دفتر کل نامتوازن: بدهکار ${H.money(totalD)}، بستانکار ${H.money(totalC)} (اختلاف ${H.money((totalD-totalC).abs())})',
              style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: balanced ? AppColors.success : AppColors.danger))),
          ]),
        )),
        // سرستون
        Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 4), child: Row(children: const [
          Expanded(flex: 2, child: Text('کد', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
          Expanded(flex: 4, child: Text('نام حساب', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
          Expanded(flex: 3, child: Text('بدهکار', textAlign: TextAlign.left, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
          Expanded(flex: 3, child: Text('بستانکار', textAlign: TextAlign.left, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
        ])),
        const Divider(height: 1),
        Expanded(child: rows.isEmpty
          ? const EmptyState(message: 'هنوز سند حسابداری ثبت نشده')
          : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 4, 12, 80), itemCount: rows.length, separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final r = rows[i];
                final debit = (r['debit'] as num?)?.toDouble() ?? 0;
                final credit = (r['credit'] as num?)?.toDouble() ?? 0;
                return Padding(padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4), child: Row(children: [
                  Expanded(flex: 2, child: Text('${r['account_code']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primary))),
                  Expanded(flex: 4, child: Text(r['account_name'] as String? ?? '-', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11))),
                  Expanded(flex: 3, child: Text(debit > 0 ? H.money(debit) : '-', textAlign: TextAlign.left, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.danger))),
                  Expanded(flex: 3, child: Text(credit > 0 ? H.money(credit) : '-', textAlign: TextAlign.left, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.success))),
                ]));
              })),
      ]);
    });
  }

  // ============================================================
  // v75-dev بخش ۴: گردش صندوق/بانک با مانده ابتدا/انتهای دوره
  // ============================================================
  int? _selectedAccountId;
  Widget _accountFlowReport(Store s) {
    return FutureBuilder<List<Map<String, dynamic>>>(future: DB.query('accounts', where: 'is_active = 1', orderBy: 'id ASC'), builder: (ctx, snap) {
      if (!snap.hasData) return const Center(child: CircularProgressIndicator());
      final accounts = snap.data!;
      return Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: DropdownButtonFormField<int>(
          value: _selectedAccountId,
          decoration: const InputDecoration(labelText: 'حساب/صندوق', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
          items: accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int,
            child: Text('${a['name']} (${a['type']})', style: const TextStyle(fontFamily: 'Vazirmatn')))).toList(),
          onChanged: (v) => setState(() => _selectedAccountId = v),
        )),
        Expanded(child: _selectedAccountId == null
          ? const EmptyState(message: 'یک حساب/صندوق انتخاب کنید')
          : FutureBuilder<Map<String, dynamic>>(future: _accountFlow(_selectedAccountId!), builder: (ctx, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final data = snap.data!;
              final txns = data['transactions'] as List<Map<String, dynamic>>;
              final opening = data['opening'] as double;
              final closing = data['closing'] as double;
              return Column(children: [
                Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: Row(children: [
                  Expanded(child: _flowCard('مانده ابتدای دوره', opening, AppColors.info)),
                  const SizedBox(width: 8),
                  Expanded(child: _flowCard('مانده انتهای دوره', closing, AppColors.success)),
                ])),
                // سرستون
                Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 4), child: Row(children: const [
                  Expanded(flex: 2, child: Text('تاریخ', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
                  Expanded(flex: 4, child: Text('شرح', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
                  Expanded(flex: 3, child: Text('دریافت', textAlign: TextAlign.left, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
                  Expanded(flex: 3, child: Text('پرداخت', textAlign: TextAlign.left, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
                ])),
                const Divider(height: 1),
                Expanded(child: txns.isEmpty
                  ? const EmptyState(message: 'تراکنشی در این دوره نیست')
                  : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 4, 12, 80), itemCount: txns.length, separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final t = txns[i];
                        final is_in = t['type'] == 'in';
                        final amt = (t['amount'] as num?)?.toDouble() ?? 0;
                        return Padding(padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4), child: Row(children: [
                          Expanded(flex: 2, child: Text(H.toJalali(t['date'] as String?), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A)))),
                          Expanded(flex: 4, child: Text(t['notes'] as String? ?? '-', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11))),
                          Expanded(flex: 3, child: Text(is_in ? H.money(amt) : '-', textAlign: TextAlign.left, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.success))),
                          Expanded(flex: 3, child: Text(!is_in ? H.money(amt) : '-', textAlign: TextAlign.left, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.danger))),
                        ]));
                      })),
              ]);
            })),
      ]);
    });
  }
  Future<Map<String, dynamic>> _accountFlow(int accountId) async {
    double opening = 0;
    if (_fromDate.isNotEmpty) {
      final opRow = await DB.rawFirst(
        "SELECT COALESCE(SUM(CASE WHEN type='in' THEN amount ELSE -amount END), 0) AS s "
        "FROM account_transactions WHERE account_id = ? AND date < ?",
        [accountId, _fromDate]);
      opening = (opRow?['s'] as num?)?.toDouble() ?? 0;
    } else {
      final opRow = await DB.rawFirst(
        "SELECT COALESCE(SUM(CASE WHEN type='in' THEN amount ELSE -amount END), 0) AS s "
        "FROM account_transactions WHERE account_id = ?",
        [accountId]);
      opening = (opRow?['s'] as num?)?.toDouble() ?? 0;
    }
    final where = <String>['account_id = ?'];
    final args = <dynamic>[accountId];
    if (_fromDate.isNotEmpty) { where.add('date >= ?'); args.add(_fromDate); }
    if (_toDate.isNotEmpty) { where.add('date <= ?'); args.add(_toDate); }
    final txns = await DB.query('account_transactions', where: where.join(' AND '), whereArgs: args, orderBy: 'date ASC, id ASC');
    final inSum = txns.fold<double>(0, (s, t) => s + (t['type'] == 'in' ? (t['amount'] as num?)?.toDouble() ?? 0 : 0));
    final outSum = txns.fold<double>(0, (s, t) => s + (t['type'] != 'in' ? (t['amount'] as num?)?.toDouble() ?? 0 : 0));
    final closing = opening + inSum - outSum;
    return {'opening': opening, 'closing': closing, 'transactions': txns};
  }
  Widget _flowCard(String label, double value, Color color) {
    return Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(
      color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withOpacity(0.3)),
    ), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: color)),
      const SizedBox(height: 4),
      Text(H.money(value), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w800, color: color)),
    ]));
  }

  // ============================================================
  // v75-dev بخش ۶: گردش اشخاص (مشتریان/تأمین‌کنندگان) با مانده تجمعی
  // ============================================================
  Widget _partyFlowReport(Store s) {
    return DefaultTabController(length: 2, child: Column(children: [
      const TabBar(tabs: [Tab(text: 'مشتریان'), Tab(text: 'تأمین‌کنندگان')]),
      Expanded(child: TabBarView(children: [
        _partyList(s, isCustomer: true),
        _partyList(s, isCustomer: false),
      ])),
    ]));
  }
  Widget _partyList(Store s, {required bool isCustomer}) {
    final customers = isCustomer ? s.customers : <Customer>[];
    final suppliers = !isCustomer ? s.suppliers : <Supplier>[];
    final itemCount = isCustomer ? customers.length : suppliers.length;
    return ListView.separated(padding: const EdgeInsets.fromLTRB(12, 8, 12, 80), itemCount: itemCount, separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        late final String pname;
        late final double balance;
        late final int pid;
        if (isCustomer) {
          final p = customers[i];
          pname = p.name; balance = p.balance; pid = p.id!;
        } else {
          final p = suppliers[i];
          pname = p.name; balance = p.balance; pid = p.id!;
        }
        return ExpansionTile(
          title: Text(pname, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600)),
          subtitle: Text(balance.abs() > 0.01
            ? (isCustomer
                ? (balance > 0 ? 'بدهی مشتری: ${H.money(balance)}' : 'طلب مشتری (بدهی ما): ${H.money(balance.abs())}')
                : (balance > 0 ? 'بدهی ما: ${H.money(balance)}' : 'طلب ما: ${H.money(balance.abs())}'))
            : 'تسویه',
            style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: balance.abs() > 0.01 ? AppColors.warning : AppColors.success)),
          children: [
            FutureBuilder<List<Map<String, dynamic>>>(future: _partyTransactions(pid, isCustomer: isCustomer), builder: (ctx, snap) {
              if (!snap.hasData) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
              final txns = snap.data!;
              if (txns.isEmpty) return const Padding(padding: EdgeInsets.all(12), child: Text('تراکنشی نیست', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))));
              double running = 0;
              return Column(children: [
                Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 4), child: Row(children: const [
                  Expanded(flex: 2, child: Text('تاریخ', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
                  Expanded(flex: 4, child: Text('شرح', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
                  Expanded(flex: 3, child: Text('بدهکار', textAlign: TextAlign.left, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
                  Expanded(flex: 3, child: Text('بستانکار', textAlign: TextAlign.left, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
                  Expanded(flex: 3, child: Text('مانده', textAlign: TextAlign.left, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A)))),
                ])),
                const Divider(height: 1),
                ...txns.map((t) {
                  final isDebit = t['debit'] as bool? ?? false;
                  final amt = (t['amount'] as num?)?.toDouble() ?? 0;
                  running += isDebit ? amt : -amt;
                  return Padding(padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 16), child: Row(children: [
                    Expanded(flex: 2, child: Text(H.toJalali(t['date'] as String?), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A)))),
                    Expanded(flex: 4, child: Text(t['description'] as String? ?? '-', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11))),
                    Expanded(flex: 3, child: Text(isDebit ? H.money(amt) : '-', textAlign: TextAlign.left, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.danger))),
                    Expanded(flex: 3, child: Text(!isDebit ? H.money(amt) : '-', textAlign: TextAlign.left, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.success))),
                    Expanded(flex: 3, child: Text(H.money(running), textAlign: TextAlign.left, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: running >= 0 ? AppColors.danger : AppColors.success))),
                  ]));
                }),
              ]);
            }),
          ],
        );
      });
  }
  Future<List<Map<String, dynamic>>> _partyTransactions(int pid, {required bool isCustomer}) async {
    final partyType = isCustomer ? 'customer' : 'supplier';
    final txns = <Map<String, dynamic>>[];
    if (isCustomer) {
      final sales = await DB.query('sales', where: 'customer_id = ?', whereArgs: [pid], orderBy: 'date ASC, id ASC');
      for (final s in sales) {
        txns.add({'date': s['date'], 'description': 'فاکتور فروش ${s['code']}', 'debit': true, 'amount': (s['total'] as num?)?.toDouble() ?? 0});
      }
      final srRows = await DB.rawQuery(
        "SELECT sr.date, sr.total, sr.code FROM sale_returns sr JOIN sales s ON s.id = sr.sale_id WHERE s.customer_id = ?",
        [pid]);
      for (final sr in srRows) {
        txns.add({'date': sr['date'], 'description': 'برگشت فروش ${sr['code']}', 'debit': false, 'amount': (sr['total'] as num?)?.toDouble() ?? 0});
      }
    } else {
      final purchases = await DB.query('purchases', where: 'supplier_id = ?', whereArgs: [pid], orderBy: 'date ASC, id ASC');
      for (final p in purchases) {
        txns.add({'date': p['date'], 'description': 'رسید خرید ${p['code']}', 'debit': false, 'amount': (p['total'] as num?)?.toDouble() ?? 0});
      }
      final prRows = await DB.rawQuery(
        "SELECT pr.date, pr.total, pr.code FROM purchase_returns pr JOIN purchases p ON p.id = pr.purchase_id WHERE p.supplier_id = ?",
        [pid]);
      for (final pr in prRows) {
        txns.add({'date': pr['date'], 'description': 'برگشت خرید ${pr['code']}', 'debit': true, 'amount': (pr['total'] as num?)?.toDouble() ?? 0});
      }
    }
    final payments = await DB.query('payments', where: 'party_type = ? AND party_id = ?', whereArgs: [partyType, pid], orderBy: 'date ASC, id ASC');
    for (final pay in payments) {
      final type = pay['type'] as String? ?? 'receipt';
      final amt = (pay['amount'] as num?)?.toDouble() ?? 0;
      // receipt (دریافتی از مشتری) → مشتری بستانکار؛ payment (پرداخت به تأمین‌کننده) → تأمین‌کننده بدهکار
      txns.add({'date': pay['date'], 'description': '${pay['code']} (${pay['method']}) ${pay['notes'] ?? ''}', 'debit': !isCustomer, 'amount': amt});
    }
    txns.sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
    return txns;
  }
}

// ---- نمودار میله‌ای گزارش ----
class _ReportBarChart extends StatelessWidget {
  final Map<String, double> data;
  const _ReportBarChart({required this.data});
  @override Widget build(BuildContext context) {
    final entries = data.entries.toList();
    final maxV = entries.fold<double>(0, (m, e) => e.value > m ? e.value : m);
    if (maxV == 0) return const Center(child: Text('داده‌ای نیست'));
    // v45: gradient رنگ برای میله‌ها
    final color = AppColors.primary;
    return BarChart(BarChartData(
      barTouchData: BarTouchData(enabled: true, touchTooltipData: BarTouchTooltipData(
        getTooltipColor: (_) => color.withOpacity(0.95),
        tooltipRoundedRadius: 6,
        getTooltipItem: (g, _, rod, __) => BarTooltipItem('${entries[g.x].key}\n${H.money(rod.toY)}', const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Colors.white, fontWeight: FontWeight.w700)),
      )),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 24, getTitlesWidget: (v, _) {
          final i = v.toInt();
          if (i < 0 || i >= entries.length) return const SizedBox();
          return Padding(padding: const EdgeInsets.only(top: 6), child: Text(entries[i].key.length > 7 ? entries[i].key.substring(0, 7) : entries[i].key, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, color: Color(0xFF7A6B58), fontWeight: FontWeight.w600)));
        })),
      ),
      borderData: FlBorderData(show: false),
      barGroups: [for (int i = 0; i < entries.length; i++) BarChartGroupData(x: i, barRods: [
        BarChartRodData(
          toY: entries[i].value, width: 16,
          gradient: LinearGradient(colors: [color.withOpacity(0.5), color], begin: Alignment.bottomCenter, end: Alignment.topCenter),
          backDrawRodData: BackgroundBarChartRodData(show: true, toY: maxV * 1.15, color: Colors.grey.withOpacity(0.08)),
          borderRadius: const BorderRadius.only(topLeft: Radius.circular(5), topRight: Radius.circular(5)),
        ),
      ])],
      gridData: const FlGridData(show: false),
      maxY: maxV * 1.15,
    ));
  }
}

// ---- v45: نمودار نقطه‌ای (LineChart) روند فروش ----
class _ReportLineChart extends StatelessWidget {
  final Map<String, double> data;
  const _ReportLineChart({required this.data});
  @override Widget build(BuildContext context) {
    final entries = data.entries.toList();
    final maxV = entries.fold<double>(0, (m, e) => e.value > m ? e.value : m);
    if (maxV == 0) return const Center(child: Text('داده‌ای نیست'));
    final color = AppColors.success;
    final spots = <FlSpot>[];
    for (int i = 0; i < entries.length; i++) {
      spots.add(FlSpot(i.toDouble(), entries[i].value));
    }
    return LineChart(LineChartData(
      lineTouchData: LineTouchData(touchTooltipData: LineTouchTooltipData(
        getTooltipColor: (_) => color.withOpacity(0.95),
        tooltipRoundedRadius: 6,
        getTooltipItems: (touchedSpots) => touchedSpots.map((s) => LineTooltipItem(
          '${entries[s.spotIndex].key}\n${H.money(s.y)}',
          const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Colors.white, fontWeight: FontWeight.w700),
        )).toList(),
      )),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 24, getTitlesWidget: (v, _) {
          final i = v.toInt();
          if (i < 0 || i >= entries.length) return const SizedBox();
          return Padding(padding: const EdgeInsets.only(top: 6), child: Text(entries[i].key.length > 7 ? entries[i].key.substring(0, 7) : entries[i].key, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, color: Color(0xFF7A6B58), fontWeight: FontWeight.w600)));
        })),
      ),
      borderData: FlBorderData(show: false),
      gridData: FlGridData(show: true, drawVerticalLine: false, horizontalInterval: maxV / 4, getDrawingHorizontalLine: (v) => FlLine(color: Colors.grey.withOpacity(0.15), strokeWidth: 1, dashArray: [4, 4])),
      lineBarsData: [
        LineChartBarData(
          spots: spots,
          isCurved: true,
          color: color,
          barWidth: 3,
          dotData: FlDotData(show: true, getDotPainter: (spot, _, __, ___) => FlDotCirclePainter(radius: 4, color: color, strokeWidth: 2, strokeColor: Colors.white)),
          belowBarData: BarAreaData(show: true, color: color.withOpacity(0.12)),
          isStrokeCapRound: true,
        ),
      ],
      minY: 0,
      maxY: maxV * 1.15,
    ));
  }
}

// ---- نمودار دایره‌ای گزارش تولید ----
class _ReportPieChart extends StatelessWidget {
  final List<Map<String, dynamic>> rows; final int total;
  const _ReportPieChart({required this.rows, required this.total});
  static const _colors = [AppColors.info, AppColors.warning, AppColors.success, AppColors.danger];
  static const _labels = {'planned': 'برنامه‌ریزی', 'in_progress': 'در حال اجرا', 'done': 'تکمیل', 'canceled': 'لغو'};
  @override Widget build(BuildContext context) {
    final sections = <PieChartSectionData>[];
    for (int i = 0; i < rows.length; i++) {
      final st = rows[i]['status'] as String;
      final v = (rows[i]['c'] as num).toDouble();
      final pct = total > 0 ? v / total * 100 : 0;
      sections.add(PieChartSectionData(value: v, color: _colors[i % _colors.length], radius: 42,
        title: '${H.num(pct.toStringAsFixed(0))}٪', titleStyle: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)));
    }
    return Row(children: [
      Expanded(flex: 3, child: PieChart(PieChartData(sections: sections, centerSpaceRadius: 28, sectionsSpace: 2))),
      Expanded(flex: 2, child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (int i = 0; i < rows.length; i++) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: _colors[i % _colors.length], borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 6),
          Text('${_labels[rows[i]['status'] as String] ?? rows[i]['status']} (${H.num(rows[i]['c'])})', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)),
        ])),
      ])),
    ]);
  }
}

// ===================== تقویم کاری (شمسی) =====================
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});
  @override State<CalendarPage> createState() => _CalendarPageState();
}
class _CalendarPageState extends State<CalendarPage> {
  late Jalali _current;
  String? _selectedDate;
  bool _showHelp = true;  // v48fix6: نمایش/مخفی راهنمای تقویم
  static const _monthNames = ['فروردین','اردیبهشت','خرداد','تیر','مرداد','شهریور','مهر','آبان','آذر','دی','بهمن','اسفند'];
  static const _weekDays = ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج'];

  @override void initState() {
    super.initState();
    _current = Jalali.now();
    _selectedDate = '${_current.year}/${_current.month.toString().padLeft(2, '0')}/${_current.day.toString().padLeft(2, '0')}';
    // v51: بارگذاری وضعیت راهنما از DB — اگر کاربر قبلاً بسته، دیگر باز نشود
    _loadHelpState();
  }

  // v51: وضعیت راهنما را از DB بخوان
  Future<void> _loadHelpState() async {
    final hidden = await DB.setting('cal_help_hidden');
    if (mounted) {
      setState(() => _showHelp = hidden != '1');
    }
  }

  // v51: ذخیره وضعیت راهنما در DB
  Future<void> _saveHelpState(bool show) async {
    await DB.setSetting('cal_help_hidden', show ? '0' : '1');
  }

  int get _firstWeekday => Jalali(_current.year, _current.month, 1).weekDay - 1;
  int get _monthLength => _current.monthLength;

  String _fmt(Jalali j) => '${j.year}/${j.month.toString().padLeft(2, '0')}/${j.day.toString().padLeft(2, '0')}';

  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    final today = Jalali.now();
    final dayEvents = s.eventsOnWithCheques(_selectedDate ?? _fmt(today));
    final upcoming = s.upcomingEventsWithCheques(14);

    return Scaffold(
      appBar: AppBar(title: const Text('تقویم کاری'), actions: [
        // v48fix6: دکمه «امروز» — برگشت سریع به تاریخ امروز
        IconButton(icon: const Icon(Icons.today_rounded), tooltip: 'برگشت به امروز', onPressed: () => setState(() {
          _current = Jalali.now();
          _selectedDate = _fmt(Jalali.now());
        })),
        // v48fix6: نمایش/مخفی راهنمای تقویم
        IconButton(icon: Icon(_showHelp ? Icons.help_rounded : Icons.help_outline_rounded), tooltip: 'نمایش/مخفی راهنما', onPressed: () {
          final next = !_showHelp;
          setState(() => _showHelp = next);
          _saveHelpState(next);
        }),
        // v48fix3: دکمه تنظیم مناسبت‌های قمری (و شمسی)
        IconButton(icon: const Icon(Icons.event_busy_rounded), tooltip: 'تنظیم مناسبت‌ها', onPressed: () => _manageHolidays(context, s)),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
          Row(children: [
            IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => setState(() {
              if (_current.month == 1) _current = Jalali(_current.year - 1, 12, 1);
              else _current = Jalali(_current.year, _current.month - 1, 1);
            })),
            Expanded(child: Text('${_monthNames[_current.month - 1]} ${H.faDigits(_current.year.toString())}', textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 18, fontWeight: FontWeight.w700))),
            IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() {
              if (_current.month == 12) _current = Jalali(_current.year + 1, 1, 1);
              else _current = Jalali(_current.year, _current.month + 1, 1);
            })),
          ]),
          const SizedBox(height: 8),
          Row(children: _weekDays.map((d) => Expanded(child: Center(child: Text(d, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: d == 'ج' ? AppColors.danger : const Color(0xFF8B7E6A)))))).toList()),
          const SizedBox(height: 6),
          GridView.count(crossAxisCount: 7, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), childAspectRatio: 1.0, mainAxisSpacing: 3, crossAxisSpacing: 3,
            children: _buildDays(today, s),
          ),
        ]))),
        const SizedBox(height: 16),
        // ---- v48fix4: مناسبت‌های روز انتخاب‌شده (شمسی + قمری) با نام ----
        Builder(builder: (_) {
          final selDate = _selectedDate ?? _fmt(today);
          final shamsiHolidays = s.holidaysOn(selDate);
          // مناسبت‌های قمری: نمایش لیست (بدون تطبیق دقیق با شمسی)
          final lunarHolidays = s.lunarHolidays;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (shamsiHolidays.isNotEmpty) ...[
              SectionTitle(title: 'مناسبت‌های این روز'),
              ...shamsiHolidays.map((h) => Container(margin: const EdgeInsets.only(bottom: 6), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.danger, width: 1.2)),
                child: Row(children: [
                  Icon(Icons.event_rounded, color: AppColors.danger, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(h['title'] as String? ?? '', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.danger)),
                    if ((h['note'] as String?)?.isNotEmpty == true)
                      Text(h['note'] as String, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
                  ])),
                  Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: AppColors.danger.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
                    child: Text(h['cal_type'] == 'lunar' ? 'قمری' : 'شمسی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.danger))),
                ]),
              )),
            ],
            // ---- v48fix4: راهنمای تقویم کاری (قابل مخفی/ظاهر شدن) ----
            if (_showHelp)
            Container(margin: const EdgeInsets.only(top: 4, bottom: 8), padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.info.withOpacity(0.06), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.info.withOpacity(0.25))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.help_outline_rounded, size: 18, color: AppColors.info),
                  const SizedBox(width: 6),
                  Text('راهنمای تقویم کاری', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.info)),
                  const Spacer(),
                  // v48fix6: دکمه مخفی‌کردن راهنما
                  InkWell(onTap: () {
                    setState(() => _showHelp = false);
                    _saveHelpState(false);
                  }, child: const Padding(padding: EdgeInsets.all(2), child: Icon(Icons.close_rounded, size: 16, color: AppColors.info))),
                ]),
                const SizedBox(height: 8),
                const Text('• روزهای جمعه و مناسبت‌های رسمی با کادر قرمز و متن قرمز نمایش داده می‌شوند (تعطیل).',
                  style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F), height: 1.6)),
                const Text('• نقطه‌ی نارنجی روی روز یعنی مناسبت دارد؛ نقطه‌ی آبی یعنی رویداد کاربری ثبت کرده‌اید.',
                  style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F), height: 1.6)),
                const Text('• با دکمه «تنظیم مناسبت‌ها» (بالای صفحه) می‌توانید مناسبت‌های شمسی و قمری را اضافه/ویرایش/حذف کنید.',
                  style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F), height: 1.6)),
                const Text('• مناسبت‌های قمری در صورت به‌هم‌خوردن در همان بخش قابل تنظیم‌اند.',
                  style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F), height: 1.6)),
                if (lunarHolidays.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('مناسبت‌های قمری ثبت‌شده (${H.num(lunarHolidays.length)}):', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.moduleColors['returns']!)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 6, runSpacing: 4, children: lunarHolidays.map((h) =>
                    Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: AppColors.moduleColors['returns']!.withOpacity(0.10), borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.moduleColors['returns']!.withOpacity(0.4), width: 0.8)),
                      child: Text('${h['date']} • ${h['title']}', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.moduleColors['returns']!)))
                  ).toList()),
                ],
              ]),
            ),
          ]);
        }),
        // ---- رویدادهای روز انتخاب‌شده ----
        SectionTitle(title: 'رویدادهای ${H.faDigits(_selectedDate ?? '')}', action: AddCircleButton(tooltip: 'رویداد', onPressed: () => _addEvent(context))),
        if (dayEvents.isEmpty) const Card(child: ListTile(leading: Icon(Icons.event_available, color: AppColors.info), title: Text('رویدادی برای این روز ثبت نشده'))),
        ...dayEvents.map((e) {
          // v51: چک‌ها در تقویم read-only هستند — ویرایش/حذف نمی‌شوند
          final isCheque = e.type == 'cheque';
          return TileCard(
          leading: CircleAvatar(backgroundColor: _eventColor(e.type).withOpacity(0.12), child: Icon(_eventIcon(e.type), color: _eventColor(e.type))),
          title: e.title, subtitle: '${e.time != null ? "${e.time} • " : ""}${_typeLabel(e.type)} • ${e.status}',
          trailing: e.status == 'done' ? 'انجام' : 'در انتظار', accent: _eventColor(e.type),
          onTap: isCheque ? null : () => _editEvent(context, e),
          actions: isCheque ? null : [IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () async {
            if (await ConfirmDialog.show(context, message: 'حذف رویداد؟') == true) { await s.deleteEvent(e.id!); }
          })],
        );
        }),
        const SizedBox(height: 16),
        // ---- رویدادهای پیش‌رو ----
        if (upcoming.isNotEmpty) ...[
          SectionTitle(title: 'رویدادهای پیش‌رو (۱۴ روز)'),
          ...upcoming.map((e) {
            // v51: چک‌ها در تقویم read-only هستند
            final isCheque = e.type == 'cheque';
            return TileCard(
            leading: CircleAvatar(backgroundColor: _eventColor(e.type).withOpacity(0.12), child: Icon(_eventIcon(e.type), color: _eventColor(e.type))),
            title: e.title, subtitle: '${H.faDigits(e.date)}${e.time != null ? " • ${e.time}" : ""}',
            trailing: _typeLabel(e.type), accent: _eventColor(e.type),
            onTap: isCheque ? null : () => _editEvent(context, e),
          );
          }),
        ],
      ]),
    );
  }

  List<Widget> _buildDays(Jalali today, Store s) {
    final cells = <Widget>[];
    for (int i = 0; i < _firstWeekday; i++) cells.add(const SizedBox());
    for (int d = 1; d <= _monthLength; d++) {
      final date = Jalali(_current.year, _current.month, d);
      final dateStr = _fmt(date);
      final isToday = date == today;
      final isSelected = dateStr == _selectedDate;
      final hasEvent = s.eventsOnWithCheques(dateStr).isNotEmpty;
      // v48fix4: جمعه = تعطیل → قرمز با گوشه کم‌گرد، زمین سفید، بوردر+متن قرمز
      final isFriday = date.weekDay == 7;  // 7 = جمعه در Jalali
      // v48fix3: مناسبت‌های شمسی این روز
      final holidays = s.holidaysOn(dateStr);
      final hasHoliday = holidays.isNotEmpty;
      final isOff = isFriday || hasHoliday;  // تعطیل
      // v48fix4: نام مناسبت (اگر دارد) برای tooltip
      final holidayNames = holidays.map((h) => h['title'] as String? ?? '').where((t) => t.isNotEmpty).join('، ');
      cells.add(Tooltip(
        message: holidayNames.isNotEmpty ? 'مناسبت: $holidayNames' : (isFriday ? 'جمعه (تعطیل)' : ''),
        child: InkWell(
          onTap: () => setState(() => _selectedDate = dateStr),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            decoration: BoxDecoration(
              // v48fix4/v63/v64: تعطیلی → زمین سفید (یا تم)، فقط بوردر+متن قرمز با گوشه کم‌گرد
              // v64: روز انتخابی هم از primary (قهوه‌ای پررنگ) به primaryLight (کمرنگ‌تر پالت) تغییر یافت
              // تا با رنگ امروز هماهنگ باشد. متن انتخابی روی زمین کمرنگ، primary (تیره) برای خوانایی.
              color: isSelected
                ? AppColors.primaryLight.withOpacity(0.35)
                : (isOff ? (Theme.of(context).brightness == Brightness.dark ? const Color(0xFF2A211A) : Colors.white) : (isToday ? AppColors.primaryLight.withOpacity(0.35) : Colors.transparent)),
              // v48fix4: گوشه کم‌گرد (6)
              borderRadius: BorderRadius.circular(6),
              border: isOff && !isSelected
                ? Border.all(color: AppColors.danger, width: 1.2)
                : ((isToday || isSelected)
                    ? Border.all(color: AppColors.primaryLight, width: 1.2)
                    // v63: روزهای عادی → بوردر خاکستری بسیار کم‌رنگ (با opacity پایین)
                    : Border.all(color: Colors.grey.shade300.withOpacity(0.6), width: 0.6)),
            ),
            child: Stack(children: [
              Center(child: Text(H.faDigits(d.toString()),
                style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: isOff ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected
                    // v64: متن انتخابی روی زمین کمرنگ → primary (تیره) برای خوانایی
                    ? AppColors.primary
                    // v63: امروز از primary به primaryLight (کمرنگ‌تر) تغییر یافت
                    : (isOff ? AppColors.danger : (isToday ? AppColors.primaryLight : Theme.of(context).textTheme.bodyMedium?.color))))),
              // v48fix4: نقطه مناسبت (اگر مناسبت غیر از جمعه باشد)
              if (hasHoliday)
                Positioned(top: 4, left: 4, child: Container(width: 6, height: 6, decoration: BoxDecoration(color: isSelected ? AppColors.primary : AppColors.danger, shape: BoxShape.circle))),
              // v48fix4: نقطه رویداد کاربر
              if (hasEvent)
                Positioned(bottom: 4, right: 4, child: Container(width: 6, height: 6, decoration: BoxDecoration(color: isSelected ? AppColors.primary : AppColors.info, shape: BoxShape.circle))),
            ]),
          ),
        ),
      ));
    }
    return cells;
  }

  // v48fix3/v48fix4: مدیریت مناسبت‌ها (شمسی + قمری) + تنظیم جابجایی روز اول قمری
  Future<void> _manageHolidays(BuildContext context, Store s) async {
    int hTab = 0; // 0=شمسی، 1=قمری
    // v48fix4: offset جابجایی روز اول قمری (در صورت به‌هم‌خوردن)
    int lunarOffset = int.tryParse(await DB.setting('lunar_offset_days') ?? '0') ?? 0;
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => Dialog(
      child: SizedBox(width: double.maxFinite, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.all(12), child: Row(children: [
          Icon(Icons.event_busy_rounded, color: AppColors.danger),
          const SizedBox(width: 8),
          Expanded(child: Text('تنظیم مناسبت‌ها', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700))),
          IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
        ])),
        // v48fix3: سوییچ شمسی/قمری (به‌جای TabBar که نیاز به TickerProvider داشت)
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
          Expanded(child: _holidayTabBtn('شمسی (ثابت)', hTab == 0, AppColors.primary, () => ss(() => hTab = 0))),
          const SizedBox(width: 6),
          Expanded(child: _holidayTabBtn('قمری (قابل تنظیم)', hTab == 1, AppColors.moduleColors['returns']!, () => ss(() => hTab = 1))),
        ])),
        const SizedBox(height: 6),
        // v48fix4: بخش تنظیم جابجایی روز اول قمری (فقط در تب قمری)
        if (hTab == 1) Container(margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.moduleColors['returns']!.withOpacity(0.06), borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.moduleColors['returns']!.withOpacity(0.25))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.tune_rounded, size: 16, color: AppColors.moduleColors['returns']),
              const SizedBox(width: 6),
              Expanded(child: Text('تنظیم جابجایی روز اول قمری (در صورت به‌هم‌خوردن)', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.moduleColors['returns']))),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              IconButton(icon: const Icon(Icons.remove_circle_rounded, color: AppColors.danger), onPressed: () async {
                lunarOffset -= 1;
                await DB.setSetting('lunar_offset_days', lunarOffset.toString());
                ss(() {});
              }),
              Expanded(child: Center(child: Text('${lunarOffset >= 0 ? '+' : ''}${H.num(lunarOffset)} روز', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w800, color: lunarOffset == 0 ? AppColors.info : AppColors.moduleColors['returns'])))),
              IconButton(icon: const Icon(Icons.add_circle_rounded, color: AppColors.success), onPressed: () async {
                lunarOffset += 1;
                await DB.setSetting('lunar_offset_days', lunarOffset.toString());
                ss(() {});
              }),
              TextButton(onPressed: () async {
                lunarOffset = 0;
                await DB.setSetting('lunar_offset_days', '0');
                ss(() {});
              }, child: const Text('صفر')),
            ]),
            const Text('این مقدار، تاریخ مناسبت‌های قمری را جابجا می‌کند. اگر تقویم قمری با واقعیت هم‌خوان نبود، آن‌قدر +/– بزنید تا درست شود. (تنها بر روی نمایش مناسبت‌های قمری اثر دارد.)',
              style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A), height: 1.5)),
          ]),
        ),
        const SizedBox(height: 4),
        SizedBox(height: 360, child: hTab == 0 ? _holidayList(context, s, 'shamsi', ss) : _holidayList(context, s, 'lunar', ss)),
      ]),
    ))),
    );
  }
  Widget _holidayTabBtn(String label, bool active, Color color, VoidCallback onTap) {
    return GestureDetector(onTap: onTap, child: Container(padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(color: active ? color : color.withOpacity(0.08), borderRadius: BorderRadius.circular(8),
        border: Border.all(color: active ? color : color.withOpacity(0.3), width: 1)),
      child: Center(child: Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: active ? Colors.white : color))),
    ));
  }

  Widget _holidayList(BuildContext context, Store s, String calType, void Function(void Function()) ss) {
    final list = calType == 'shamsi' ? s.shamsiHolidays : s.lunarHolidays;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(padding: const EdgeInsets.all(8), child: Row(children: [
        Expanded(child: Text(calType == 'shamsi'
          ? 'مناسبت‌های شمسی ثابت (هر سال تکرار می‌شوند)'
          : 'مناسبت‌های قمری (در صورت به‌هم‌خوردن، اینجا ویرایش کنید)',
          style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A)))),
        IconButton(icon: Icon(Icons.add_circle_rounded, color: AppColors.primary), tooltip: 'افزودن مناسبت', onPressed: () async {
          await _editHoliday(context, s, calType: calType);
          ss(() {});
        }),
      ])),
      Expanded(child: list.isEmpty
        ? const Center(child: Text('هیچ مناسبتی ثبت نشده', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Color(0xFF8B7E6A))))
        : ListView.separated(padding: const EdgeInsets.fromLTRB(8, 0, 8, 8), itemCount: list.length, separatorBuilder: (_, __) => const SizedBox(height: 4),
            itemBuilder: (_, i) {
              final h = list[i];
              return ListTile(dense: true,
                leading: Icon(Icons.event_rounded, color: (h['is_official'] == 1 ? AppColors.danger : AppColors.info), size: 20),
                title: Text(h['title'] as String? ?? '', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text('${h['date']} • ${(h['note'] as String?)?.isNotEmpty == true ? h['note'] : '—'}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () async {
                    await _editHoliday(context, s, existing: h, calType: calType);
                    ss(() {});
                  }),
                  IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger, size: 18), onPressed: () async {
                    if (await ConfirmDialog.show(context, message: 'حذف این مناسبت؟') == true) {
                      await s.deleteHoliday(h['id'] as int);
                      ss(() {});
                    }
                  }),
                ]),
              );
            },
          ),
      ),
    ]);
  }

  Future<void> _editHoliday(BuildContext context, Store s, {Map<String, dynamic>? existing, required String calType}) async {
    final title = TextEditingController(text: existing?['title'] as String? ?? '');
    final date = TextEditingController(text: existing?['date'] as String? ?? '1/1');
    final note = TextEditingController(text: existing?['note'] as String? ?? '');
    bool isOfficial = (existing?['is_official'] as num?)?.toInt() == 1;
    final formKey = GlobalKey<FormState>();
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(existing == null ? 'افزودن مناسبت' : 'ویرایش مناسبت'),
      content: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        formField('عنوان مناسبت', title, validator: H.required),
        formField('تاریخ (ماه/روز)', date, hint: calType == 'shamsi' ? 'مثال: 1/1 (نوروز)' : 'مثال: 1/1 (مبعث)', validator: H.required),
        formField('توضیحات (اختیاری)', note, maxLines: 1),
        SwitchListTile(value: isOfficial, onChanged: (v) => ss(() => isOfficial = v),
          title: const Text('تعطیل رسمی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13))),
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(calType == 'shamsi'
          ? 'مناسبت شمسی هر سال در همین روز تکرار می‌شود. فرمت: ماه/روز'
          : 'مناسبت قمری در صورت به‌هم‌خوردن قابل ویرایش است. فرمت: ماه/روز قمری',
          style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A)))),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          if (existing == null) {
            await s.addHoliday({'title': title.text, 'date': date.text, 'cal_type': calType, 'is_official': isOfficial ? 1 : 0, 'note': note.text.isEmpty ? null : note.text});
          } else {
            await s.updateHoliday({...existing, 'title': title.text, 'date': date.text, 'cal_type': calType, 'is_official': isOfficial ? 1 : 0, 'note': note.text.isEmpty ? null : note.text});
          }
          if (ctx.mounted) Navigator.pop(ctx);
        }, child: const Text('ذخیره')),
      ],
    )));
  }

  Color _eventColor(String type) => switch (type) {
    'order' => AppColors.moduleColors['sales']!,
    'production' => AppColors.moduleColors['production']!,
    'delivery' => AppColors.success,
    'reminder' => AppColors.warning,
    'meeting' => AppColors.info,
    'cheque' => AppColors.moduleColors['cheques'] ?? AppColors.success,  // v51: چک در تقویم
    _ => AppColors.primary,
  };
  IconData _eventIcon(String type) => switch (type) {
    'order' => Icons.shopping_bag_rounded,
    'production' => Icons.precision_manufacturing_rounded,
    'delivery' => Icons.local_shipping_rounded,
    'reminder' => Icons.alarm_rounded,
    'meeting' => Icons.group_rounded,
    'cheque' => Icons.account_balance_wallet_rounded,  // v51: آیکون چک
    _ => Icons.event_rounded,
  };
  String _typeLabel(String t) => switch (t) {
    'order' => 'سفارش', 'production' => 'تولید', 'delivery' => 'تحویل',
    'reminder' => 'یادآوری', 'meeting' => 'جلسه', 'cheque' => 'چک', _ => 'سایر',
  };

  Future<void> _addEvent(BuildContext context, {CalendarEvent? existing}) async {
    final s = context.read<Store>();
    final title = TextEditingController(text: existing?.title ?? '');
    final desc = TextEditingController(text: existing?.description ?? '');
    final time = TextEditingController(text: existing?.time ?? '');
    String date = existing?.date ?? (_selectedDate ?? H.today());
    String type = existing?.type ?? 'reminder';
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(existing == null ? 'رویداد جدید' : 'ویرایش رویداد'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        formField('عنوان', title, validator: H.required),
        formField('توضیحات', desc, maxLines: 2),
        formRow([
          DropdownButtonFormField<String>(value: type, decoration: const InputDecoration(labelText: 'نوع'), items: [
            for (final t in ['reminder','order','production','delivery','meeting']) DropdownMenuItem(value: t, child: Text(_typeLabel(t))),
          ], onChanged: (v) => ss(() => type = v ?? 'reminder')),
          formField('ساعت (HH:MM)', time),
        ]),
        const SizedBox(height: 8),
        JalaliDatePicker(initialDate: date, onChanged: (v) => date = v),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (title.text.isEmpty) return;
          final e = CalendarEvent(id: existing?.id, title: title.text, description: desc.text.isEmpty ? null : desc.text,
            date: date, time: time.text.isEmpty ? null : time.text, type: type,
            status: existing?.status ?? 'pending');
          if (existing == null) await s.addEvent(e); else await s.updateEvent(e);
          if (ctx.mounted) { Navigator.pop(ctx); setState(() {}); showSuccess(context, 'ذخیره شد'); }
        }, child: const Text('ذخیره')),
      ],
    )));
  }
  void _editEvent(BuildContext context, CalendarEvent e) => _addEvent(context, existing: e);
}

// ===================== اعلانات =====================
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});
  @override State<NotificationsPage> createState() => _NotificationsPageState();
}
class _NotificationsPageState extends State<NotificationsPage> {
  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    return Scaffold(
      body: Column(children: [
        if (s.unreadCount > 0)
          Padding(padding: const EdgeInsets.all(12), child: Row(children: [
            Expanded(child: Text('${H.num(s.unreadCount)} اعلان خوانده‌نشده', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600))),
            TextButton(onPressed: () async {
              for (final n in s.notifications.where((n) => !n.isRead)) {
                await s.markNotificationRead(n.id!);
              }
            }, child: const Text('علامت‌گذاری همه')),
          ])),
        Expanded(child: s.notifications.isEmpty
          ? EmptyState(message: 'اعلانی وجود ندارد', icon: Icons.notifications_off_rounded)
          : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 0, 12, 80), itemCount: s.notifications.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, i) {
                final n = s.notifications[i];
                final color = switch (n.type) { 'warning' => AppColors.warning, 'danger' => AppColors.danger, 'success' => AppColors.success, _ => AppColors.info };
                return TileCard(
                  leading: CircleAvatar(backgroundColor: color.withOpacity(0.12), child: Stack(alignment: Alignment.topLeft, children: [
                    Icon(switch (n.type) { 'warning' => Icons.warning_amber_rounded, 'danger' => Icons.error_outline, 'success' => Icons.check_circle, _ => Icons.info_outline }, color: color),
                    if (!n.isRead) Positioned(top: -2, left: -2, child: Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppColors.danger, shape: BoxShape.circle))),
                  ])),
                  title: n.title, subtitle: '${n.body ?? ''}\n${H.faDigits(n.date)}',
                  accent: color,
                  onTap: () { if (!n.isRead) s.markNotificationRead(n.id!); },
                  actions: [IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () => s.deleteNotification(n.id!))],
                );
              }),
        ),
      ]),
    );
  }
}

class StorePage extends StatefulWidget {
  const StorePage({super.key});
  @override State<StorePage> createState() => _StorePageState();
}
class _StorePageState extends State<StorePage> {
  final _name = TextEditingController();
  final _owner = TextEditingController();
  final _econ = TextEditingController();
  final _postal = TextEditingController();
  final _nid = TextEditingController();
  final _phone = TextEditingController();
  final _mobile = TextEditingController();
  final _address = TextEditingController();
  final _tax = TextEditingController();
  final _logo = TextEditingController();
  final _sig = TextEditingController();
  final _stamp = TextEditingController();
  bool _active = true;
  bool _showLogo = true;
  bool _showSignature = true;
  bool _showStamp = true;

  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final s = context.read<Store>();
    final si = s.storeInfo;
    if (si != null) {
      _name.text = si.name;
      _owner.text = si.owner ?? '';
      _econ.text = si.economicCode ?? '';
      _postal.text = si.postalCode ?? '';
      _nid.text = si.nationalId ?? '';
      _phone.text = si.phone ?? '';
      _mobile.text = si.mobile ?? '';
      _address.text = si.address ?? '';
      _tax.text = (si.taxRate * 100).toStringAsFixed(0);
      _logo.text = si.logoPath ?? '';
      _sig.text = si.signaturePath ?? '';
      _stamp.text = si.stampPath ?? '';
      _active = si.isActive;
    }
    _showLogo = s.showLogo;
    _showSignature = s.showSignature;
    _showStamp = s.showStamp;
    if (mounted) setState(() {});
  }

  static const _fileChannel = MethodChannel('com.cakemanager.cakemanager/file');

  // v46: ذخیره فوری مسیر تصویر در دیتابیس — رفع مشکل «انتخاب تصویر بعد از خروج منو ریست می‌شود».
  // مشکل v45: مسیر فقط در TextEditingController ذخیره می‌شد و اگر Activity از gallery
  // بازمی‌گشت و StorePage دوباره ساخته می‌شد، _load() مقدار قدیمی از DB را می‌خواند.
  Future<void> _pickImage(TextEditingController ctrl, String kind) async {
    try {
      final path = await _fileChannel.invokeMethod<String>('pickImage');
      if (path == null || path.isEmpty) return;
      // کپی به مسیر دائمی در documents
      final dir = await getApplicationDocumentsDirectory();
      final destPath = '${dir.path}/${kind}_${DateTime.now().millisecondsSinceEpoch}.png';
      await File(path).copy(destPath);
      // v46: ذخیره فوری در DB
      final s = context.read<Store>();
      final si = s.storeInfo ?? StoreInfo(id: 1, name: '', taxRate: 0.09, isActive: true);
      final updated = StoreInfo(
        id: si.id, name: si.name, owner: si.owner, economicCode: si.economicCode,
        nationalId: si.nationalId, postalCode: si.postalCode, phone: si.phone,
        mobile: si.mobile, address: si.address,
        logoPath: kind == 'logo' ? destPath : si.logoPath,
        signaturePath: kind == 'signature' ? destPath : si.signaturePath,
        stampPath: kind == 'stamp' ? destPath : si.stampPath,
        taxRate: si.taxRate, isActive: si.isActive,
      );
      await s.saveStoreInfo(updated);
      // v46: به‌روزرسانی controller هم (برای نمایش فوری در همین session)
      if (mounted) setState(() => ctrl.text = destPath);
      if (mounted) showSuccess(context, 'تصویر انتخاب و ذخیره شد');
    } catch (e) {
      if (mounted) showError(context, 'خطا در انتخاب فایل: $e');
    }
  }

  @override Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SectionTitle(title: 'اطلاعات فروشگاه تولیدی'),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
          formField('نام فروشگاه', _name, validator: H.required),
          formRow([formField('مالک', _owner), formField('کد اقتصادی', _econ)]),
          formRow([formField('کد پستی', _postal), formField('کد ملی', _nid)]),
          formRow([formField('نرخ مالیات (٪)', _tax, kb: TextInputType.number)]),
          formRow([formField('تلفن', _phone), formField('موبایل', _mobile, kb: TextInputType.phone)]),
          formField('آدرس', _address, maxLines: 2),
        ]))),
        const SizedBox(height: 16),
        SectionTitle(title: 'لوگو، امضا و مهر (انتخاب از گالری)'),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
          _imageField('لوگو فروشگاه', _logo, Icons.image_outlined, 'logo', _showLogo, (v) => setState(() => _showLogo = v)),
          _imageField('تصویر امضا', _sig, Icons.draw_outlined, 'signature', _showSignature, (v) => setState(() => _showSignature = v)),
          _imageField('تصویر مهر', _stamp, Icons.approval_outlined, 'stamp', _showStamp, (v) => setState(() => _showStamp = v)),
        ]))),
        const SizedBox(height: 16),
        SectionTitle(title: 'وضعیت'),
        Card(child: Column(children: [
          SwitchListTile(title: const Text('فروشگاه فعال'), subtitle: const Text('فعال‌سازی فروشگاه برای استفاده در فاکتورها'), value: _active, onChanged: (v) => setState(() => _active = v), activeColor: AppTheme.primaryColor),
        ])),
        const SizedBox(height: 16),
        SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: () async {
          final s = context.read<Store>();
          final si = StoreInfo(
            id: 1, name: _name.text, owner: _owner.text.isEmpty ? null : _owner.text,
            economicCode: _econ.text.isEmpty ? null : _econ.text, nationalId: _nid.text.isEmpty ? null : _nid.text,
            postalCode: _postal.text.isEmpty ? null : _postal.text,
            phone: _phone.text.isEmpty ? null : _phone.text, mobile: _mobile.text.isEmpty ? null : _mobile.text,
            address: _address.text.isEmpty ? null : _address.text,
            logoPath: _logo.text.isEmpty ? null : _logo.text, signaturePath: _sig.text.isEmpty ? null : _sig.text,
            stampPath: _stamp.text.isEmpty ? null : _stamp.text,
            taxRate: (H.parseDouble(_tax.text) ?? 9) / 100, isActive: _active,
          );
          await s.saveStoreInfo(si);
          await DB.setSetting('bakery_name', _name.text);
          await DB.setSetting('tax_rate', _tax.text);
          await s.saveSetting('show_logo', _showLogo ? '1' : '0');
          await s.saveSetting('show_signature', _showSignature ? '1' : '0');
          await s.saveSetting('show_stamp', _showStamp ? '1' : '0');
          if (context.mounted) showSuccess(context, 'اطلاعات فروشگاه ذخیره شد');
        }, icon: const Icon(Icons.save), label: const Text('ذخیره اطلاعات فروشگاه'))),
      ]),
    );
  }

  Widget _imageField(String label, TextEditingController ctrl, IconData icon, String kind, bool enabled, ValueChanged<bool> onToggle) {
    return Padding(padding: const EdgeInsets.only(bottom: AppSizes.fieldSpacing),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 20, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600))),
          Switch(value: enabled, onChanged: onToggle, activeColor: AppTheme.primaryColor, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10), decoration: BoxDecoration(color: Theme.of(context).inputDecorationTheme.fillColor, borderRadius: BorderRadius.circular(8), border: Border.all(color: Theme.of(context).inputDecorationTheme.enabledBorder?.borderSide.color ?? Colors.grey)),
            child: Text(ctrl.text.isEmpty ? 'هیچ فایلی انتخاب نشده' : ctrl.text, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: ctrl.text.isEmpty ? const Color(0xFF8B7E6A) : null), maxLines: 1, overflow: TextOverflow.ellipsis))),
          const SizedBox(width: 8),
          if (ctrl.text.isNotEmpty) ...[
            _previewThumb(ctrl.text),
            const SizedBox(width: 8),
            IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () => setState(() => ctrl.clear())),
          ],
          ElevatedButton.icon(onPressed: () => _pickImage(ctrl, kind), icon: const Icon(Icons.folder_open, size: 18), label: const Text('انتخاب')),
        ]),
      ]));
  }

  Widget _previewThumb(String path) {
    return ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.file(File(path), width: 40, height: 40, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(width: 40, height: 40, color: Colors.grey.shade300, child: const Icon(Icons.broken_image, size: 18))));
  }
}

// ===================== تنظیمات کامل =====================
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override State<SettingsPage> createState() => _SettingsPageState();
}
class _SettingsPageState extends State<SettingsPage> {
  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    return ListView(padding: const EdgeInsets.all(16), children: [
      // ---- پالت رنگ (v38: دایره‌ای + انتخاب دستی HSL) ----
      SettingsCard(title: 'پالت رنگ برنامه', icon: Icons.palette_rounded, children: [
        // ---- v39: پالت در یک سطر افقی، دایره‌های کوچک‌تر، آخرین دایره رنگین‌کمان ----
        SizedBox(
          height: 44,  // فقط یک سطر
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: colorPalettes.length + 1,  // +1 برای دایره رنگین‌کمان
            itemBuilder: (_, i) {
              // ---- آخرین دایره: رنگین‌کمان برای انتخاب دستی ----
              if (i == colorPalettes.length) {
                return _PaletteCircle(
                  color: null,  // null یعنی رنگین‌کمان
                  active: s.colorPaletteId.startsWith('custom:'),
                  onTap: () async {
                    final currentHex = s.colorPaletteId.startsWith('custom:')
                      ? s.colorPaletteId.substring(7)
                      : null;
                    final result = await showDialog<String>(
                      context: context,
                      builder: (ctx) => _CustomColorPickerDialog(initialHex: currentHex),
                    );
                    if (result != null && result.isNotEmpty) {
                      await s.saveSetting('color_palette', 'custom:$result');
                    }
                  },
                );
              }
              // ---- دایره‌های پالت‌های پیش‌فرض ----
              final p = colorPalettes[i];
              final active = s.colorPaletteId == p.id;
              return _PaletteCircle(
                color: p.primary,
                active: active,
                onTap: () => s.saveSetting('color_palette', p.id),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        // ---- نمایش رنگ فعلی ----
        if (s.colorPaletteId.startsWith('custom:'))
          Padding(padding: const EdgeInsets.only(top: 4), child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: AppTheme.primaryColor.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 16, height: 16, decoration: BoxDecoration(color: AppTheme.primaryColor, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1))),
              const SizedBox(width: 8),
              Text('پالت دستی: #${s.colorPaletteId.substring(7).toUpperCase()}', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.primaryColor)),
            ]),
          )),
      ]),
      // ---- v46: بخش «نمایش/تم» — انتقال به بعد از پالت (کنار تنظیمات رنگ) ----
      SettingsCard(title: 'نمایش', icon: Icons.brightness_6_rounded, children: [
        // ---- v44: حالت تم با SegmentedButton افقی + تیک فعال ----
        Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6), child: _ThemeModeSegmented(
          current: s.themeMode,
          onChanged: (mode) => s.saveSetting('theme_mode', mode),
        )),
      ]),
      // ---- تنظیمات فروش ----
      SettingsCard(title: 'تنظیمات فروش و مالیات', icon: Icons.sell_rounded, children: [
        SettingSwitch(title: 'مالیات بر ارزش افزوده', subtitle: 'محاسبه خودکار مالیات در فاکتورها', value: s.vatEnabled, icon: Icons.receipt_long_rounded, onChanged: (v) => s.saveSetting('vat_enabled', v ? '1' : '0')),
        SettingSwitch(title: 'اجازه فروش منفی', subtitle: 'اجازه خروج بیشتر از موجودی انبار', value: s.negativeSales, icon: Icons.remove_shopping_cart_rounded, onChanged: (v) => s.saveSetting('negative_sales', v ? '1' : '0')),
      ]),
      // ---- تنظیمات چاپ فاکتور (حرفه‌ای) ----
      SettingsCard(title: 'تنظیمات چاپ فاکتور', icon: Icons.print_rounded, children: [
        formRow([
          DropdownButtonFormField<String>(value: s.invoiceOrientation, decoration: const InputDecoration(labelText: 'جهت پیش‌فرض'),
            items: const [DropdownMenuItem(value: 'portrait', child: Text('عمودی')), DropdownMenuItem(value: 'landscape', child: Text('افقی'))],
            onChanged: (v) => v != null ? s.saveSetting('invoice_orientation', v) : null),
          DropdownButtonFormField<String>(value: s.invoiceSize, decoration: const InputDecoration(labelText: 'اندازه کاغذ'),
            items: const [DropdownMenuItem(value: 'A4', child: Text('A4')), DropdownMenuItem(value: 'A5', child: Text('A5'))],
            onChanged: (v) => v != null ? s.saveSetting('invoice_size', v) : null),
        ]),
        // v48fix5: فاصله‌بندی بهتر — نوع پیش‌فرض فاکتور پایین‌تر
        const SizedBox(height: 14),
        // v60fix: سوییچ دستی/رسمی برای نمایش پیش‌فرض فاکتور (به‌جای dropdown)
        // کاربر می‌تواند بین «دستی ساده» و «رسمی» جابجا شود
        Container(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4), decoration: BoxDecoration(
          color: AppTheme.primaryColor.withOpacity(0.06), borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.primaryColor.withOpacity(0.2))),
          child: Row(children: [
            Icon(Icons.receipt_long_rounded, size: 20, color: AppTheme.primaryColor),
            const SizedBox(width: 8),
            const Expanded(child: Text('نوع فاکتور پیش‌فرض', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600))),
            // سوییچ دوگانه: دستی ↔ رسمی
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'simple', label: Text('دستی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12))),
                ButtonSegment(value: 'official', label: Text('رسمی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12))),
              ],
              selected: {s.defaultInvoiceType},
              onSelectionChanged: (set) { if (set.isNotEmpty) s.saveSetting('default_invoice_type', set.first); },
              style: ButtonStyle(visualDensity: VisualDensity.compact, backgroundColor: MaterialStateProperty.resolveWith((states) =>
                states.contains(MaterialState.selected) ? AppTheme.primaryColor : null)),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        const Padding(padding: EdgeInsets.only(bottom: 4), child: Text('بخش‌های قابل نمایش در فاکتور:', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600))),
        ...invoiceSections.map((sec) => SwitchListTile(
          dense: true,
          title: Text(sec.label, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)),
          value: s.invoiceSections[sec.id] ?? true,
          onChanged: (v) => s.toggleInvoiceSection(sec.id, v),
          activeColor: AppTheme.primaryColor,
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        )),
        const Divider(height: 16),
        SettingSwitch(title: 'نمایش کادر مشخصات فروشنده', subtitle: 'کادر جداگانه مشخصات فروشنده در فاکتور', value: s.showSeller, icon: Icons.storefront_rounded, onChanged: (v) => s.saveSetting('show_seller', v ? '1' : '0')),
        Padding(padding: const EdgeInsets.only(top: 4), child: TextFormField(
          initialValue: s.invoiceFooterText,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'متن توضیحات پایین فاکتور', alignLabelWithHint: true, helperText: 'در پایین همه فاکتورها نمایش داده می‌شود'),
          onChanged: (v) => s.saveSetting('invoice_footer_text', v),
        )),
        // v60fix: دکمه «پیش‌نمایش خام فاکتور» — آخرین فاکتور را با تنظیمات فعلی چاپ نمایش می‌دهد
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: OutlinedButton.icon(
          onPressed: () async {
            // آخرین فاکتور را پیدا کن
            final lastSale = await DB.rawFirst('SELECT id FROM sales ORDER BY id DESC LIMIT 1');
            if (lastSale == null) {
              if (context.mounted) showError(context, 'هنوز فاکتوری ثبت نشده. ابتدا یک فاکتور بسازید.');
              return;
            }
            if (!context.mounted) return;
            Navigator.push(context, MaterialPageRoute(builder: (_) => InvoicePreviewPage(saleId: lastSale['id'] as int)));
          },
          icon: const Icon(Icons.preview_rounded),
          label: const Text('پیش‌نمایش خام فاکتور (با تنظیمات فعلی)', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w600)),
        )),
      ]),
      // ---- v34: بخش رنگ فاکتور (منتقل‌شده از صفحه «طراحی فاکتور» حذف‌شده) ----
      SettingsCard(title: 'رنگ فاکتور', icon: Icons.palette_rounded, children: [
        ListTile(
          leading: const Icon(Icons.format_color_fill_rounded),
          title: const Text('رنگ اصلی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)),
          subtitle: Text(s.invoicePrimaryColor.isEmpty ? 'پیش‌فرض پالت' : '#${s.invoicePrimaryColor}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)),
          trailing: _colorDot(s.invoicePrimaryColor.isEmpty ? null : _fromHex(s.invoicePrimaryColor)),
          onTap: () => _pickColor(context, 'invoice_primary_color', s.invoicePrimaryColor),
        ),
        ListTile(
          leading: const Icon(Icons.highlight_rounded),
          title: const Text('رنگ تأکیدی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)),
          subtitle: Text(s.invoiceAccentColor.isEmpty ? 'پیش‌فرض پالت' : '#${s.invoiceAccentColor}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)),
          trailing: _colorDot(s.invoiceAccentColor.isEmpty ? null : _fromHex(s.invoiceAccentColor)),
          onTap: () => _pickColor(context, 'invoice_accent_color', s.invoiceAccentColor),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Wrap(spacing: 8, runSpacing: 8, children: [
          _presetColor(s, '8B4513', 'کاراملی'),
          _presetColor(s, '4E342E', 'شکلاتی'),
          _presetColor(s, '1565C0', 'آبی'),
          _presetColor(s, '2E7D32', 'سبز'),
          _presetColor(s, 'C2185B', 'سرخابی'),
          _presetColor(s, '4527A0', 'بنفش'),
          _presetColor(s, 'E65100', 'نارنجی'),
          GestureDetector(onTap: () async {
            await s.saveSetting('invoice_primary_color', '');
            await s.saveSetting('invoice_accent_color', '');
          }, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade400), borderRadius: BorderRadius.circular(20)), child: const Text('پیش‌فرض', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)))),
        ])),
      ]),
      // ---- v34: بخش اندازه لوگو (منتقل‌شده) ----
      SettingsCard(title: 'اندازه لوگو فاکتور', icon: Icons.photo_size_select_large_rounded, children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: Row(children: [
          Expanded(child: Slider(min: 30, max: 120, divisions: 9, value: s.invoiceLogoSize.toDouble(),
            label: '${s.invoiceLogoSize}px',
            onChanged: (v) => setState(() {}),
            onChangeEnd: (v) => s.saveSetting('invoice_logo_size', v.toInt().toString()),
          )),
          Container(width: s.invoiceLogoSize.toDouble(), height: s.invoiceLogoSize.toDouble(),
            decoration: BoxDecoration(color: AppColors.moduleColors['invoice_design']!.withOpacity(0.15), borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.moduleColors['invoice_design']!)),
            child: Icon(Icons.cake_rounded, color: AppColors.moduleColors['invoice_design'], size: s.invoiceLogoSize.toDouble() * 0.6),
          ),
        ])),
      ]),
      // ---- v34: بخش فونت فاکتور (منتقل‌شده) ----
      SettingsCard(title: 'فونت فاکتور', icon: Icons.text_fields_rounded, children: [
        ListTile(
          leading: const Icon(Icons.format_size_rounded),
          title: const Text('اندازه فونت بدنه', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)),
          trailing: DropdownButton<int>(value: s.invoiceFontSizeBody, items: const [
            DropdownMenuItem(value: 8, child: Text('۸')),
            DropdownMenuItem(value: 9, child: Text('۹')),
            DropdownMenuItem(value: 10, child: Text('۱۰')),
            DropdownMenuItem(value: 11, child: Text('۱۱')),
            DropdownMenuItem(value: 12, child: Text('۱۲')),
          ], onChanged: (v) { if (v != null) s.saveSetting('invoice_font_size_body', v.toString()); }),
        ),
        ListTile(
          leading: const Icon(Icons.title_rounded),
          title: const Text('اندازه فونت عنوان', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)),
          trailing: DropdownButton<int>(value: s.invoiceFontSizeTitle, items: const [
            DropdownMenuItem(value: 13, child: Text('۱۳')),
            DropdownMenuItem(value: 15, child: Text('۱۵')),
            DropdownMenuItem(value: 16, child: Text('۱۶')),
            DropdownMenuItem(value: 18, child: Text('۱۸')),
            DropdownMenuItem(value: 20, child: Text('۲۰')),
          ], onChanged: (v) { if (v != null) s.saveSetting('invoice_font_size_title', v.toString()); }),
        ),
      ]),
      // ---- نمایش و پشتیبان ----
      // ---- v44: بخش «نمایش» جدا از پشتیبان‌گیری ----
      // ---- v39: بخش «مجوزها» — مدیریت مجوزهای Android ----
      SettingsCard(title: 'مجوزها', icon: Icons.security_rounded, children: [
        _PermissionsSection(),
      ]),
      // ---- v39: بخش «پشتیبان‌گیری» جدا (هم setter پشتیبان موقع خروج، هم دکمه‌های داده) ----
      SettingsCard(title: 'پشتیبان‌گیری', icon: Icons.backup_rounded, children: [
        SettingSwitch(title: 'پشتیبان موقع خروج', subtitle: 'تهیه نسخه پشتیبان هنگام خروج از برنامه', value: s.backupOnExit, icon: Icons.backup_rounded, onChanged: (v) => s.saveSetting('backup_on_exit', v ? '1' : '0')),
        // ---- v48: بکاپ خودکار ----
        SettingSwitch(title: 'بکاپ خودکار', subtitle: 'تهیه خودکار نسخه پشتیبان بر اساس دوره انتخابی (هنگام باز کردن برنامه)', value: s.autoBackupEnabled, icon: Icons.autorenew_rounded, onChanged: (v) => s.saveSetting('auto_backup_enabled', v ? '1' : '0')),
        if (s.autoBackupEnabled) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: Row(children: [
          const Icon(Icons.schedule_rounded, size: 18, color: AppColors.primary),
          const SizedBox(width: 8),
          const Text('د دوره بکاپ:', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(width: 12),
          Expanded(child: DropdownButtonFormField<String>(
            value: s.autoBackupInterval,
            decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8), border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'daily', child: Text('هر روز')),
              DropdownMenuItem(value: 'weekly', child: Text('هر هفته')),
              DropdownMenuItem(value: 'monthly', child: Text('هر ماه')),
            ],
            onChanged: (v) { if (v != null) s.saveSetting('auto_backup_interval', v); },
          )),
        ])),
        if (s.lastAutoBackup != null) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Text('آخرین بکاپ خودکار: ${H.toJalali(s.lastAutoBackup!, withTime: true)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F)))),
      ]),
      // ---- داده‌ها: پشتیبان واقعی + بازیابی + خروجی Excel ----
      SectionTitle(title: 'پشتیبان‌گیری و داده‌ها'),
      // v45: بنر راهنما برای پشتیبان‌گیری
      const HelpBanner(text: 'پشتیبان‌گیری یک کپی از دیتابیس برنامه می‌سازد. پیشنهاد می‌شود هر هفته یک نسخه پشتیبان در مسیر دلخواه (مثل حافظه گوشی یا کارت SD) تهیه کنید. برای بازیابی، فایل .db قبلی را انتخاب کنید — توجه: بازیابی همه داده‌های فعلی را جایگزین می‌کند.', color: Colors.green),
      Card(child: Column(children: [
        // v42: گزینه جدید «انتخاب مسیر دائمی + پشتیبان همزمان»
        FutureBuilder<String>(future: BackupService.currentBackupDir(), builder: (ctx, snap) {
          final currentDir = snap.data ?? 'مسیر پیش‌فرض (داخل برنامه)';
          return Column(children: [
            const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 4), child: Row(children: [
              Icon(Icons.info_outline_rounded, size: 18, color: AppColors.info),
              SizedBox(width: 8),
              Expanded(child: Text('مسیر پشتیبان فعلی: می‌توانید یک پوشه دائمی انتخاب کنید تا هر بار پشتیبان در همان‌جا ذخیره شود (بدون دیالوگ اضافی).', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F)))),
            ])),
            const Divider(height: 1),
            // ---- نمایش مسیر فعلی ----
            Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.08), borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                const Icon(Icons.folder_rounded, size: 16, color: AppColors.warning),
                const SizedBox(width: 6),
                Expanded(child: Text(currentDir, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F)), maxLines: 2, overflow: TextOverflow.ellipsis)),
              ]),
            )),
            // ---- v43: انتخاب مسیر + پشتیبان همزمان (با SAF — بدون خطا) ----
            ListTile(
              leading: const Icon(Icons.folder_open_rounded, color: AppColors.success),
              title: const Text('انتخاب مسیر و تهیه پشتیبان', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)),
              subtitle: const Text('پوشه‌ای انتخاب کنید — پشتیبان همزمان همان‌جا ذخیره می‌شود', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
              trailing: const Icon(Icons.chevron_left_rounded),
              onTap: () async {
                try {
                  // v43: استفاده از SAF (saveFileToUserDir) — بدون getDirectoryPath که خطا می‌داد
                  final msg = await BackupService.pickDirAndBackup();
                  if (!context.mounted) return;
                  if (msg == null) return; // کاربر انصراف داد
                  showSuccess(context, msg);
                  setState(() {});
                } catch (e) {
                  if (context.mounted) showError(context, '$e');
                }
              },
            ),
          ]);
        }),
        const Divider(height: 1),
        ListTile(leading: const Icon(Icons.restore_rounded, color: AppColors.info), title: const Text('بازیابی نسخه پشتیبان'), subtitle: const Text('انتخاب فایل پشتیبان (.db) و بازگرداندن دیتابیس'), onTap: () async {
          // v45: استفاده از SAF بومی (ACTION_OPEN_DOCUMENT) به‌جای FilePicker
          // FilePicker در Android 10+ برای فایل‌های content:// path را null برمی‌گرداند.
          if (await ConfirmDialog.show(context, title: 'بازیابی', message: 'دیتابیس فعلی با نسخه پشتیبان جایگزین می‌شود. ادامه؟', confirmText: 'بازیابی') != true) return;
          try {
            // v45: انتخاب فایل پشتیبان با SAF بومی
            final contentUri = await BackupService.pickBackupFile();
            if (contentUri == null) return; // کاربر انصراف داد
            // v45: بازیابی از content URI
            await BackupService.restoreFromUri(contentUri);
            await context.read<Store>().refreshAll();
            if (context.mounted) showSuccess(context, 'بازیابی شد. برنامه را مجدداً باز کنید.');
          } catch (e) {
            if (context.mounted) showError(context, 'خطا در بازیابی:\n$e');
          }
        }),
        ListTile(leading: const Icon(Icons.table_view_rounded, color: AppColors.secondary), title: const Text('خروجی Excel/CSV'), subtitle: const Text('صدور همه جداول به یک فایل ZIP — با انتخاب مسیر'), onTap: () async {
          try {
            // v34: استفاده از SAF کانال بومی برای ذخیره ZIP در مسیر کاربر
            final msg = await BackupService.exportAllCSVToUserDir();
            if (!context.mounted) return;
            if (msg == null) {
              // کاربر انصراف داد
              return;
            }
            showSuccess(context, msg);
          } catch (e) {
            if (context.mounted) showError(context, '$e');
          }
        }),
      ])),
      // v48fix4: بخش «مسیر خروجی فایل‌ها» (دائمی برای CSV/گزارش‌ها/دستور پخت)
      // کاربر پرسید: آیا مسیر خروجی برای فایل‌های نرم‌افزار در تنظیمات داریم و درست کار می‌کند؟
      // این بخش مسیر پیش‌فرض خروجی (CSV, گزارش‌ها) را نمایش و قابل تنظیم می‌کند.
      SectionTitle(title: 'مسیر خروجی فایل‌ها'),
      FutureBuilder<String>(future: BackupService.currentExportDir(), builder: (ctx, snap) {
        final currentDir = snap.data ?? 'مسیر پیش‌فرض (داخل برنامه)';
        return Card(child: Column(children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 4), child: Row(children: [
            Icon(Icons.folder_special_rounded, size: 18, color: AppColors.primary),
            SizedBox(width: 8),
            Expanded(child: Text('مسیر خروجی پیش‌فرض برای فایل‌های CSV، گزارش‌ها و دستور پخت. اگر تنظیم نکنید، از پوشه داخلی برنامه استفاده می‌شود.', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F)))),
          ])),
          const Divider(height: 1),
          Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: AppColors.primary.withOpacity(0.08), borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              const Icon(Icons.folder_rounded, size: 16, color: AppColors.primary),
              const SizedBox(width: 6),
              Expanded(child: Text(currentDir, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F)), maxLines: 2, overflow: TextOverflow.ellipsis)),
            ]),
          )),
          ListTile(leading: const Icon(Icons.folder_open_rounded, color: AppColors.success), title: const Text('انتخاب مسیر دائمی خروجی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)),
            subtitle: const Text('پوشه‌ای انتخاب کنید تا فایل‌های خروجی همیشه همان‌جا ذخیره شوند', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () async {
              final path = await _pickDirectory(context);
              if (path == null) return;
              await BackupService.setExportDir(path);
              if (!context.mounted) return;
              showSuccess(context, 'مسیر خروجی تنظیم شد:\n$path');
              setState(() {});
            },
          ),
          ListTile(leading: const Icon(Icons.table_view_rounded, color: AppColors.secondary), title: const Text('خروجی CSV به مسیر دائمی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)),
            subtitle: const Text('همه جداول به‌صورت CSV در مسیر بالا ذخیره می‌شوند', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () async {
              try {
                final paths = await BackupService.exportAllCSV();
                if (!context.mounted) return;
                showSuccess(context, '${paths.length} فایل CSV در مسیر خروجی ذخیره شد');
              } catch (e) {
                if (context.mounted) showError(context, '$e');
              }
            },
          ),
        ]));
      }),
      ListTile(leading: const Icon(Icons.cleaning_services, color: AppColors.warning), title: const Text('پاک‌سازی داده‌ها'), subtitle: const Text('حذف همه رکوردها (ساختار حفظ می‌شود)'), onTap: () async {
          if (await ConfirmDialog.show(context, title: 'هشدار جدی', message: 'همه داده‌ها حذف می‌شوند! ادامه می‌دهید؟', confirmText: 'حذف همه') == true) {
            await BackupService.wipeData();
            await context.read<Store>().refreshAll();
            if (context.mounted) showSuccess(context, 'داده‌ها پاک شد');
          }
        }),
      const SizedBox(height: 16),
      // ---- واحد پول ----
      SectionTitle(title: 'واحد پول'),
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
        Row(children: [
          Expanded(child: _currencyOption(context, 'تومان', 'ت', 'تومان')),
          const SizedBox(width: 8),
          Expanded(child: _currencyOption(context, 'ریال', 'ر', 'ریال')),
          const SizedBox(width: 8),
          Expanded(child: _currencyOption(context, 'دلار', '\$', 'دلار')),
        ]),
        const SizedBox(height: 8),
        TextFormField(decoration: const InputDecoration(labelText: 'نماد سفارشی واحد پول', helperText: 'در صورت خالی بودن، گزینه بالا اعمال می‌شود'),
          onChanged: (v) async { if (v.trim().isNotEmpty) { await context.read<Store>().saveSetting('currency_symbol', v.trim()); H.currencySymbol = v.trim(); } }),
      ]))),
      const SizedBox(height: 16),
      // ---- v41: بخش امنیت و قفل ورود ----
      _AppLockSettings(),
      const SizedBox(height: 16),
      // ---- v36: بازگرداندن همه تنظیمات به حالت پیش‌فرض ----
      SectionTitle(title: 'بازگردانی تنظیمات'),
      Card(child: Column(children: [
        const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 4), child: Row(children: [
          Icon(Icons.restart_alt_rounded, size: 18, color: AppColors.warning),
          SizedBox(width: 8),
          Expanded(child: Text('این عمل تمام تنظیمات نمایشی، رنگ، فاکتور، مالیات و آیکون‌های دسترسی سریع را به حالت پیش‌فرض برمی‌گرداند. همچنین قالب‌ها و واحدهای پیش‌فرض (اگر حذف شده‌اند) دوباره اضافه می‌شوند. داده‌های کسب‌وکار (فاکتورها، تولیدات، مشتریان، موجودی) پاک نمی‌شوند.',
            style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F)))),
        ])),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.restart_alt_rounded, color: AppColors.warning),
          title: const Text('بازگرداندن همه تنظیمات به حالت پیش‌فرض', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)),
          subtitle: const Text('تنها تنظیمات بازنشانی می‌شوند — داده‌های شما محفوظ می‌مانند', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
          trailing: const Icon(Icons.chevron_left_rounded, color: Color(0xFF6B5D4F)),
          onTap: () async {
            if (await ConfirmDialog.show(context,
              title: 'بازگرداندن تنظیمات',
              message: 'همه تنظیمات به حالت اولیه برمی‌گردند. داده‌های کسب‌وکار (فاکتورها، تولیدات، موجودی) پاک نمی‌شوند. ادامه؟',
              confirmText: 'بازگردانی',
              confirmColor: AppColors.warning,
            ) != true) return;
            try {
              await s.resetAllSettings();
              if (context.mounted) showSuccess(context, 'همه تنظیمات به حالت پیش‌فرض بازگردانده شدند');
            } catch (e) {
              if (context.mounted) showError(context, '$e');
            }
          },
        ),
      ])),
      const SizedBox(height: 16),
      // ---- درباره ----
      SectionTitle(title: 'درباره'),
      Card(child: Column(children: [
        ListTile(leading: const Icon(Icons.info, color: AppColors.primary), title: Text('نرم افزار ارکیده نسخه ${AppStrings.appVersion}'), subtitle: const Text('سیستم جامع مدیریت تولید قنادی - کاملاً آفلاین')),
        ListTile(leading: const Icon(Icons.business_center, color: AppColors.accent), title: const Text('سازنده نرم‌افزار'), subtitle: Text(AppStrings.developer)),
        ListTile(
          leading: const Icon(Icons.alternate_email_rounded, color: AppColors.primary),
          title: const Text('ایمیل تماس با سازنده'),
          subtitle: const Text(AppStrings.developerEmail),
          onTap: () async {
            await Clipboard.setData(const ClipboardData(text: AppStrings.developerEmail));
            if (context.mounted) showSuccess(context, 'ایمیل کپی شد: ${AppStrings.developerEmail}');
          },
        ),
      ])),
    ]);
  }

  Widget _currencyOption(BuildContext context, String name, String symbol, String key) {
    final store = context.watch<Store>();
    final active = H.currencyName == key;
    return GestureDetector(onTap: () async {
      await store.saveSetting('currency', key);
      await store.saveSetting('currency_symbol', symbol);
      H.currencyName = key;
      H.currencySymbol = symbol;
    }, child: Container(padding: const EdgeInsets.symmetric(vertical: 10), decoration: BoxDecoration(
      color: active ? AppColors.primary.withOpacity(0.12) : Colors.grey.withOpacity(0.06),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: active ? AppColors.primary : Colors.transparent, width: 1.5),
    ), child: Column(children: [
      Text(symbol, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 18, fontWeight: FontWeight.w700, color: active ? AppColors.primary : Colors.black54)),
      Text(name, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: active ? AppColors.primary : Colors.black54)),
    ])));
  }

  // ---- انتخاب مسیر ذخیره پشتیبان/خروجی با مرورگر فایل واقعی ----
  // باگ: قبلاً کاربر فقط می‌توانست مسیر را به‌صورت متنی تایپ کند.
  // حل: استفاده از پلاگین file_picker برای باز کردن مرورگر پوشه‌های گوشی.
  // کاربر پوشه مورد نظر را به‌صورت گرافیکی انتخاب می‌کند.
  Future<String?> _pickDirectory(BuildContext context) async {
    try {
      // ---- استفاده از FilePicker.platform.getDirectoryPath() ----
      // این متد یک مرورگر فایل واقعی باز می‌کند که کاربر می‌تواند پوشه‌ها را ببیند و انتخاب کند.
      final result = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'انتخاب پوشه ذخیره',
      );
      if (result == null) return null; // کاربر انصراف داد
      return result;
    } catch (e) {
      // اگر به هر دلیلی مرورگر فایل باز نشد (مثلاً در دستگاه‌های قدیمی)،
      // به دیالوگ متنی قدیمی برمی‌گردیم.
      return _pickDirectoryFallback(context);
    }
  }

  // ---- دیالوگ متنی جایگزین (در صورت در دسترس نبودن مرورگر فایل) ----
  Future<String?> _pickDirectoryFallback(BuildContext context) async {
    final suggested = await BackupService.defaultSuggestedDir();
    final ctrl = TextEditingController(text: suggested);
    return showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('تعیین مسیر ذخیره (دستی)'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('مرورگر فایل در دسترس نبود. مسیر کامل پوشه را وارد کنید:', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12)),
        const SizedBox(height: 8),
        TextField(controller: ctrl, decoration: const InputDecoration(labelText: 'مسیر', hintText: '/storage/emulated/0/Documents/mybackups', isDense: true)),
        const SizedBox(height: 8),
        const Text('نکته: اگر پوشه وجود نداشته باشد، خودکار ساخته می‌شود.', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () {
          final v = ctrl.text.trim();
          Navigator.pop(ctx, v.isEmpty ? null : v);
        }, child: const Text('تأیید')),
      ],
    ));
  }

  // ---- v34: متدهای کمکی برای انتخاب رنگ فاکتور (منتقل‌شده از InvoiceDesignPage) ----
  Widget _colorDot(Color? color) => Container(width: 24, height: 24, decoration: BoxDecoration(color: color ?? Colors.grey.shade300, shape: BoxShape.circle, border: Border.all(color: Colors.black.withOpacity(0.2))));

  Widget _presetColor(Store s, String hex, String label) {
    return GestureDetector(onTap: () async {
      await s.saveSetting('invoice_primary_color', hex);
      await s.saveSetting('invoice_accent_color', hex);
    }, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: _fromHex(hex), borderRadius: BorderRadius.circular(20)), child: Text(label, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white))));
  }

  Future<void> _pickColor(BuildContext context, String key, String current) async {
    final colors = ['8B4513','4E342E','3E2723','1565C0','0D47A1','1B5E20','2E7D32','33691E','BF360C','E65100','4A148C','6A1B9A','880E4F','C2185B','263238','37474F'];
    await showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text('انتخاب رنگ', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14)),
      content: Wrap(spacing: 8, runSpacing: 8, children: colors.map((hex) {
        return GestureDetector(onTap: () { context.read<Store>().saveSetting(key, hex); Navigator.pop(ctx); },
          child: Container(width: 36, height: 36, decoration: BoxDecoration(color: _fromHex(hex), shape: BoxShape.circle, border: Border.all(color: current.toUpperCase() == hex.toUpperCase() ? Colors.black : Colors.transparent, width: 2))));
      }).toList()),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('بستن'))],
    ));
  }
}

// ---- v34: تابع کمکی برای تبدیل hex به Color (استفاده‌شده در SettingsPage برای رنگ فاکتور) ----
Color _fromHex(String hex) {
  final h = hex.replaceAll('#', '');
  if (h.length == 6) return Color(int.parse('FF$h', radix: 16));
  return AppColors.primary;
}

// ---- v39: دایره پالت رنگ — کوچک‌تر (32)، بدون label ----
// اگر color == null، دایره رنگین‌کمان برای انتخاب دستی نمایش داده می‌شود.
class _PaletteCircle extends StatelessWidget {
  final Color? color;
  final bool active;
  final VoidCallback onTap;
  const _PaletteCircle({this.color, required this.active, required this.onTap});

  @override Widget build(BuildContext context) {
    final isRainbow = color == null;
    final circleColor = color ?? (active ? AppTheme.primaryColor : const Color(0xFF6B5D4F));
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        width: 32, height: 32,  // کوچک‌تر
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          // ---- رنگین‌کمان برای آخرین دایره ----
          gradient: isRainbow ? SweepGradient(colors: [
            const Color(0xFFFF0000), const Color(0xFFFFFF00), const Color(0xFF00FF00),
            const Color(0xFF00FFFF), const Color(0xFF0000FF), const Color(0xFFFF00FF),
            const Color(0xFFFF0000),
          ]) : null,
          color: isRainbow ? null : circleColor,
          border: Border.all(
            color: active ? (isRainbow ? AppTheme.primaryColor : circleColor) : const Color(0xFFD8CCB8),
            width: active ? 2.5 : 1,
          ),
          boxShadow: active
            ? [BoxShadow(color: (isRainbow ? AppTheme.primaryColor : circleColor).withOpacity(0.4), blurRadius: 6, offset: const Offset(0, 1))]
            : null,
        ),
        child: active
          ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
          : (isRainbow ? const Icon(Icons.color_lens_rounded, size: 16, color: Colors.white) : null),
      ),
    );
  }
}

// ---- v38: فرم انتخاب دستی رنگ با نوارهای Hue / Saturation / Lightness ----
// کاربر می‌تواند رنگ، اشباع و روشنایی را با اسلایدر کم و زیاد کند و ذخیره و اعمال کند.
class _CustomColorPickerDialog extends StatefulWidget {
  final String? initialHex;
  const _CustomColorPickerDialog({this.initialHex});

  @override State<_CustomColorPickerDialog> createState() => _CustomColorPickerDialogState();
}

class _CustomColorPickerDialogState extends State<_CustomColorPickerDialog> {
  late HSLColor _hsl;

  @override void initState() {
    super.initState();
    if (widget.initialHex != null && widget.initialHex!.isNotEmpty) {
      final c = _fromHexSafe(widget.initialHex!);
      _hsl = HSLColor.fromColor(c);
    } else {
      // پیش‌فرض: کاراملی (هماهنگ با تم قنادی)
      _hsl = HSLColor.fromColor(const Color(0xFF8B4513));
    }
  }

  Color _fromHexSafe(String hex) {
    final h = hex.replaceAll('#', '');
    if (h.length == 6) {
      try { return Color(int.parse('FF$h', radix: 16)); } catch (_) {}
    }
    return const Color(0xFF8B4513);
  }

  String _toHex(Color c) {
    final r = (c.red & 0xFF).toRadixString(16).padLeft(2, '0');
    final g = (c.green & 0xFF).toRadixString(16).padLeft(2, '0');
    final b = (c.blue & 0xFF).toRadixString(16).padLeft(2, '0');
    return '$r$g$b';
  }

  @override Widget build(BuildContext context) {
    final currentColor = _hsl.toColor();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AlertDialog(
      title: const Text('انتخاب دستی رنگ', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        // ---- پیش‌نمایش رنگ ----
        Container(
          width: 80, height: 80,
          decoration: BoxDecoration(
            color: currentColor,
            shape: BoxShape.circle,
            border: Border.all(color: isDark ? const Color(0xFF3D3329) : const Color(0xFFD8CCB8), width: 2),
            boxShadow: [BoxShadow(color: currentColor.withOpacity(0.4), blurRadius: 12, offset: const Offset(0, 4))],
          ),
        ),
        const SizedBox(height: 8),
        // ---- کد hex ----
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: currentColor.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
          child: Text('#${_toHex(currentColor).toUpperCase()}', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: currentColor)),
        ),
        const SizedBox(height: 16),
        // ---- نوار Hue (رنگ) ----
        _HslSlider(
          label: 'رنگ',
          value: _hsl.hue,
          min: 0, max: 360,
          activeColor: currentColor,
          gradientColors: List.generate(13, (i) => HSLColor.fromAHSL(1.0, (i * 30).toDouble(), _hsl.saturation, _hsl.lightness).toColor()),
          onChanged: (v) => setState(() => _hsl = _hsl.withHue(v)),
        ),
        const SizedBox(height: 12),
        // ---- نوار Saturation (اشباع) ----
        _HslSlider(
          label: 'اشباع',
          value: _hsl.saturation * 100,
          min: 0, max: 100,
          activeColor: currentColor,
          gradientColors: [
            HSLColor.fromAHSL(1.0, _hsl.hue, 0.0, _hsl.lightness).toColor(),
            HSLColor.fromAHSL(1.0, _hsl.hue, 1.0, _hsl.lightness).toColor(),
          ],
          onChanged: (v) => setState(() => _hsl = _hsl.withSaturation(v / 100)),
        ),
        const SizedBox(height: 12),
        // ---- نوار Lightness (روشنایی) ----
        _HslSlider(
          label: 'روشنایی',
          value: _hsl.lightness * 100,
          min: 0, max: 100,
          activeColor: currentColor,
          gradientColors: [
            HSLColor.fromAHSL(1.0, _hsl.hue, _hsl.saturation, 0.0).toColor(),
            HSLColor.fromAHSL(1.0, _hsl.hue, _hsl.saturation, 0.5).toColor(),
            HSLColor.fromAHSL(1.0, _hsl.hue, _hsl.saturation, 1.0).toColor(),
          ],
          onChanged: (v) => setState(() => _hsl = _hsl.withLightness(v / 100)),
        ),
        const SizedBox(height: 12),
        // ---- دکمه‌های میانبر رنگ‌های پرکاربرد ----
        Wrap(spacing: 8, runSpacing: 8, children: [
          _presetColor(const Color(0xFF8B4513)),
          _presetColor(const Color(0xFF4E342E)),
          _presetColor(const Color(0xFFD81B60)),
          _presetColor(const Color(0xFF1565C0)),
          _presetColor(const Color(0xFF2E7D32)),
          _presetColor(const Color(0xFF6A1B9A)),
          _presetColor(const Color(0xFFE65100)),
          _presetColor(const Color(0xFF00695C)),
        ]),
      ])),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف')),
        ElevatedButton.icon(
          onPressed: () => Navigator.pop(context, _toHex(currentColor)),
          icon: const Icon(Icons.check),
          label: const Text('ذخیره و اعمال'),
          style: ElevatedButton.styleFrom(backgroundColor: currentColor, foregroundColor: currentColor.computeLuminance() > 0.5 ? Colors.black87 : Colors.white),
        ),
      ],
    );
  }

  Widget _presetColor(Color c) {
    return GestureDetector(
      onTap: () => setState(() => _hsl = HSLColor.fromColor(c)),
      child: Container(width: 28, height: 28, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5))),
    );
  }
}

// ---- نوار اسلایدر HSL با گرادیان رنگ ----
class _HslSlider extends StatelessWidget {
  final String label;
  final double value;
  final double min, max;
  final Color activeColor;
  final List<Color> gradientColors;
  final ValueChanged<double> onChanged;
  const _HslSlider({required this.label, required this.value, required this.min, required this.max, required this.activeColor, required this.gradientColors, required this.onChanged});

  @override Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text(label, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w600)),
        const Spacer(),
        Text(value.round().toString(), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: activeColor)),
      ]),
      const SizedBox(height: 4),
      SliderTheme(data: SliderThemeData(
        activeTrackColor: activeColor,
        inactiveTrackColor: activeColor.withOpacity(0.2),
        thumbColor: Colors.white,
        overlayColor: activeColor.withOpacity(0.2),
        trackHeight: 8,
      ), child: Slider(
        value: value,
        min: min,
        max: max,
        divisions: ((max - min).round()),
        onChanged: onChanged,
      )),
    ]);
  }
}

// ---- v38: بیضی ۳ قسمتی برای حالت تم (روشن/تاریک/سیستم) با آیکون ----
// ---- v39: حالت تم باریک، فقط آیکون، حرکت نرم (AnimatedPositioned) ----
class _ThemeModeSegmented extends StatelessWidget {
  final String current;
  final ValueChanged<String> onChanged;
  const _ThemeModeSegmented({required this.current, required this.onChanged});

  @override Widget build(BuildContext context) {
    // v44: تبدیل رشته به ThemeMode
    final ThemeMode mode;
    switch (current) {
      case 'light': mode = ThemeMode.light; break;
      case 'dark': mode = ThemeMode.dark; break;
      default: mode = ThemeMode.system;
    }
    // v44: عرض کمتر — محدود به 280px (قبلاً کل عرض بود)
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: SegmentedButton<ThemeMode>(
        segments: [
          ButtonSegment<ThemeMode>(
            value: ThemeMode.light,
            icon: const Icon(Icons.light_mode_rounded, size: 16),
            label: const Text('روشن', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)),
          ),
          ButtonSegment<ThemeMode>(
            value: ThemeMode.dark,
            icon: const Icon(Icons.dark_mode_rounded, size: 16),
            label: const Text('تاریک', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)),
          ),
          ButtonSegment<ThemeMode>(
            value: ThemeMode.system,
            icon: const Icon(Icons.brightness_auto_rounded, size: 16),
            label: const Text('سیستم', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)),
          ),
        ],
        selected: {mode},
        // v44: تیک فعال ✓ کنار گزینه انتخاب‌شده
        showSelectedIcon: true,
        selectedIcon: const Icon(Icons.check_rounded, size: 16),
        onSelectionChanged: (Set<ThemeMode> selection) {
          final m = selection.first;
          String modeStr;
          switch (m) {
            case ThemeMode.light: modeStr = 'light'; break;
            case ThemeMode.dark: modeStr = 'dark'; break;
            default: modeStr = 'system';
          }
          onChanged(modeStr);
        },
      ),
    );
  }
}

// ---- v39: بخش مجوزها — مدیریت مجوزهای Android ----
// نمایش وضعیت هر مجوز (اعطا شده/رد شده/معلق) و دکمه درخواست مجوز + دکمه باز کردن تنظیمات برنامه
class _PermissionsSection extends StatefulWidget {
  @override State<_PermissionsSection> createState() => _PermissionsSectionState();
}

class _PermissionsSectionState extends State<_PermissionsSection> {
  Map<Permission, PermissionStatus> _statuses = {};
  bool _loading = true;

  @override void initState() {
    super.initState();
    _loadStatuses();
  }

  Future<void> _loadStatuses() async {
    setState(() => _loading = true);
    // v43: مجوزهای ویدیو/صدا و فایل حذف شدند — نرم‌افزار از SAF استفاده می‌کند (نیازی به این مجوزها نیست)
    // فقط نوتیفیکیشن باقی می‌ماند چون برای یادآوری فروش لازم است.
    final perms = <Permission>[
      Permission.notification,      // نوتیفیکیشن (اندروید 13+)
    ];
    final map = <Permission, PermissionStatus>{};
    for (final p in perms) {
      try {
        // v40: روی اندروید قدیمی، somePermission.status ممکن است permanentDenied برگرداند
        final status = await p.status;
        // روی اندروید <= 9، photos/videos/audio از API وجود ندارد → null/unsupported
        // اگر unsupported است، در map نگذاریم
        if (status == PermissionStatus.permanentlyDenied && p != Permission.storage && p != Permission.notification) {
          // احتمالاً unsupported — رها کنیم
          continue;
        }
        map[p] = status;
      } catch (_) {
        // v40: permission on unsupported Android — رها کنیم
        continue;
      }
    }
    if (mounted) setState(() { _statuses = map; _loading = false; });
  }

  Future<void> _request(Permission p) async {
    try {
      final result = await p.request();
      if (mounted) setState(() => _statuses[p] = result);
      if (result.isGranted) {
        showSuccess(context, 'مجوز ${_permName(p)} اعطا شد');
      } else if (result.isPermanentlyDenied) {
        // باز کردن تنظیمات برنامه
        if (mounted) {
          await showDialog<void>(context: context, builder: (c) => AlertDialog(
            title: const Text('مجوز رد شده', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
            content: Text('مجوز ${_permName(p)} به‌صورت دائمی رد شده است. برای فعال‌سازی، به تنظیمات برنامه بروید و مجوز را دستی اعطا کنید.',
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('بعداً')),
              ElevatedButton(onPressed: () async {
                Navigator.pop(c);
                await openAppSettings();
              }, child: const Text('باز کردن تنظیمات')),
            ],
          ));
        }
      } else {
        // v40: اگر مجوز رد شد ولی نه permanently — پیام راهنما نشان بده
        if (mounted) showError(context, 'مجوز داده نشد. می‌توانید دوباره تلاش کنید یا از تنظیمات برنامه فعال کنید.');
      }
    } catch (e) {
      if (mounted) showError(context, 'خطا در درخواست مجوز: $e');
    }
  }

  String _permName(Permission p) {
    if (p == Permission.notification) return 'نوتیفیکیشن';
    return p.toString();
  }

  IconData _permIcon(Permission p) {
    if (p == Permission.notification) return Icons.notifications_rounded;
    return Icons.security_rounded;
  }

  String _permDesc(Permission p) {
    if (p == Permission.notification) return 'برای نمایش اعلان‌های فروش و یادآوری (اندروید 13+)';
    return '';
  }

  @override Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    return Column(children: _statuses.entries.map((e) {
      final p = e.key;
      final status = e.value;
      final granted = status.isGranted;
      final denied = status.isDenied;
      final permanentlyDenied = status.isPermanentlyDenied;
      final statusColor = granted ? AppColors.success : (permanentlyDenied ? AppColors.danger : AppColors.warning);
      final statusLabel = granted ? 'اعطا شده' : (permanentlyDenied ? 'رد دائمی' : 'معلق');
      return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
        Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: statusColor.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
          child: Icon(_permIcon(p), color: statusColor, size: 20)),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_permName(p), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700)),
          Text(_permDesc(p), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
          const SizedBox(height: 2),
          Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: statusColor.withOpacity(0.12), borderRadius: BorderRadius.circular(4)),
            child: Text(statusLabel, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, fontWeight: FontWeight.w700, color: statusColor))),
        ])),
        const SizedBox(width: 8),
        if (!granted) ElevatedButton(
          onPressed: permanentlyDenied ? () => openAppSettings() : () => _request(p),
          style: ElevatedButton.styleFrom(backgroundColor: statusColor, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), minimumSize: const Size(0, 32)),
          child: Text(permanentlyDenied ? 'تنظیمات' : 'درخواست', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700)),
        ) else const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 24),
      ]));
    }).toList());
  }
}

// ============================================================
// v41: بخش تنظیمات قفل ورود (پین و اثر انگشت)
// ============================================================
class _AppLockSettings extends StatefulWidget {
  @override State<_AppLockSettings> createState() => _AppLockSettingsState();
}
class _AppLockSettingsState extends State<_AppLockSettings> {
  bool _lockEnabled = false;
  bool _biometricEnabled = false;
  bool _biometricAvailable = false;
  bool _loading = true;

  @override void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await AppLockService.isEnabled();
    final bio = await AppLockService.isBiometricEnabled();
    final canBio = await AppLockService.canCheckBiometrics();
    if (mounted) {
      setState(() {
        _lockEnabled = enabled;
        _biometricEnabled = bio;
        _biometricAvailable = canBio;
        _loading = false;
      });
    }
  }

  Future<void> _setPin() async {
    final pinCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => FormDialog(
      title: const Text('تنظیم پین ورود'),
      content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        formField('پین ۴ رقمی', pinCtrl, kb: TextInputType.number, pinMode: true, validator: (v) {
          if (v == null || v.isEmpty) return 'پین را وارد کنید';
          if (!RegExp(r'^\d{4}$').hasMatch(v)) return 'پین باید ۴ رقم باشد';
          return null;
        }),
        formField('تکرار پین', confirmCtrl, kb: TextInputType.number, pinMode: true, validator: (v) {
          if (v != pinCtrl.text) return 'پین و تکرارش یکسان نیستند';
          return null;
        }),
        const SizedBox(height: 8),
        Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
          child: const Text('پین ۴ رقمی برای ورود به نرم‌افزار تنظیم می‌شود. در هر بار اجرای برنامه باید پین را وارد کنید یا با اثر انگشت وارد شوید.',
            style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.warning))),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
        ElevatedButton(onPressed: () {
          if (!formKey.currentState!.validate()) return;
          Navigator.pop(ctx, true);
        }, child: const Text('ذخیره پین')),
      ],
    ));
    if (ok != true) return;
    try {
      await AppLockService.setPin(pinCtrl.text);
      await _load();
      if (mounted) showSuccess(context, 'پین تنظیم شد و قفل ورود فعال شد');
    } catch (e) {
      if (mounted) showError(context, '$e');
    }
  }

  Future<void> _changePin() async {
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => FormDialog(
      title: const Text('تغییر پین ورود'),
      content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        formField('پین فعلی', oldCtrl, kb: TextInputType.number, pinMode: true, validator: (v) {
          if (v == null || !RegExp(r'^\d{4}$').hasMatch(v)) return 'پین ۴ رقمی وارد کنید';
          return null;
        }),
        formField('پین جدید', newCtrl, kb: TextInputType.number, pinMode: true, validator: (v) {
          if (v == null || !RegExp(r'^\d{4}$').hasMatch(v)) return 'پین ۴ رقمی وارد کنید';
          return null;
        }),
        formField('تکرار پین جدید', confirmCtrl, kb: TextInputType.number, pinMode: true, validator: (v) {
          if (v != newCtrl.text) return 'پین جدید و تکرارش یکسان نیستند';
          return null;
        }),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
        ElevatedButton(onPressed: () {
          if (!formKey.currentState!.validate()) return;
          Navigator.pop(ctx, true);
        }, child: const Text('تغییر پین')),
      ],
    ));
    if (ok != true) return;
    final success = await AppLockService.changePin(oldCtrl.text, newCtrl.text);
    if (success) {
      if (mounted) showSuccess(context, 'پین تغییر کرد');
    } else {
      if (mounted) showError(context, 'پین فعلی اشتباه است');
    }
  }

  Future<void> _disableLock() async {
    final pinCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => FormDialog(
      title: const Text('غیرفعال‌کردن قفل ورود'),
      content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('برای غیرفعال‌کردن قفل ورود، پین فعلی را وارد کنید.',
          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)),
        const SizedBox(height: 12),
        formField('پین فعلی', pinCtrl, kb: TextInputType.number, pinMode: true, validator: (v) {
          if (v == null || !RegExp(r'^\d{4}$').hasMatch(v)) return 'پین ۴ رقمی وارد کنید';
          return null;
        }),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
        ElevatedButton(onPressed: () {
          if (!formKey.currentState!.validate()) return;
          Navigator.pop(ctx, true);
        }, child: const Text('غیرفعال‌کردن')),
      ],
    ));
    if (ok != true) return;
    final valid = await AppLockService.verifyPin(pinCtrl.text);
    if (!valid) {
      if (mounted) showError(context, 'پین اشتباه است');
      return;
    }
    await AppLockService.disableLock();
    await _load();
    if (mounted) showSuccess(context, 'قفل ورود غیرفعال شد');
  }

  @override Widget build(BuildContext context) {
    if (_loading) return const SizedBox();
    return SettingsCard(title: 'امنیت و قفل ورود', icon: Icons.lock_rounded, children: [
      if (!_lockEnabled) ...[
        // ---- پین تنظیم نشده — دکمه تنظیم پین ----
        ListTile(
          leading: const Icon(Icons.lock_outline, color: AppColors.warning),
          title: const Text('فعال‌سازی قفل ورود', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)),
          subtitle: const Text('برای ورود به نرم‌افزار، پین ۴ رقمی یا اثر انگشت لازم است', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
          trailing: const Icon(Icons.chevron_left_rounded),
          onTap: _setPin,
        ),
      ] else ...[
        // ---- پین تنظیم شده — اطلاع‌رسانی + گزینه‌ها ----
        Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: AppColors.success.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            const Icon(Icons.lock_rounded, color: AppColors.success, size: 20),
            const SizedBox(width: 8),
            const Expanded(child: Text('قفل ورود فعال است. در هر بار اجرای برنامه باید پین را وارد کنید یا با اثر انگشت وارد شوید.',
              style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.success, fontWeight: FontWeight.w600))),
          ]),
        ),
        const SizedBox(height: 8),
        ListTile(
          leading: Icon(Icons.password_rounded, color: AppTheme.primaryColor),
          title: const Text('تغییر پین', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)),
          trailing: const Icon(Icons.chevron_left_rounded),
          onTap: _changePin,
        ),
        if (_biometricAvailable) ...[
          SwitchListTile(
            secondary: Icon(Icons.fingerprint_rounded, color: AppTheme.primaryColor),
            title: const Text('ورود با اثر انگشت', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)),
            subtitle: Text(_biometricEnabled ? 'فعال — در صفحه قفل، با اثر انگشت باز می‌شود' : 'غیرفعال — فقط با پین وارد شوید', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
            value: _biometricEnabled,
            activeColor: AppTheme.primaryColor,
            onChanged: (v) async {
              // v45: هنگام فعال‌سازی، اثر انگشت واقعی خواسته می‌شود
              if (v) {
                try {
                  final ok = await AppLockService.authenticateWithBiometric();
                  if (!ok) {
                    if (mounted) showError(context, 'احراز هویت ناموفق بود — اثر انگشت فعال نشد. لطفاً مطمئن شو در تنظیمات گوشی اثر انگشت ثبت کرده‌اید.');
                    return;
                  }
                } catch (e) {
                  if (mounted) showError(context, 'خطا در فعال‌سازی اثر انگشت:\n$e\n\nراهنما: در تنظیمات گوشی → امنیت → اثر انگشت، حداقل یک اثر انگشت ثبت کنید.');
                  return;
                }
              }
              await AppLockService.setBiometric(v);
              setState(() => _biometricEnabled = v);
              if (mounted) showSuccess(context, v ? 'ورود با اثر انگشت فعال شد' : 'ورود با اثر انگشت غیرفعال شد');
            },
          ),
        ] else ...[
          ListTile(
            leading: Icon(Icons.fingerprint_rounded, color: Colors.grey.shade400),
            title: const Text('ورود با اثر انگشت', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFFA89880))),
            subtitle: Text('دستگاه شما از اثر انگشت پشتیبانی نمی‌کند یا تنظیم نشده است', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Colors.grey.shade500)),
            enabled: false,
          ),
        ],
        ListTile(
          leading: const Icon(Icons.lock_open_rounded, color: AppColors.danger),
          title: const Text('غیرفعال‌کردن قفل ورود', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.danger)),
          subtitle: const Text('پین و اثر انگشت حذف می‌شوند', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
          trailing: const Icon(Icons.chevron_left_rounded, color: AppColors.danger),
          onTap: _disableLock,
        ),
      ],
    ]);
  }
}
