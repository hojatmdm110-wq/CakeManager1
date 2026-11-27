// ============================================================
// invoice.dart - پیش‌نمایش، چاپ واقعی PDF و انتخاب پرینتر
// (افقی/عمودی، A4/A5، دو نوع دستی ساده و بازاری، toggle بخش‌ها)
// ============================================================
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import '../core/constants.dart';
import '../core/db.dart';
import '../core/helpers.dart';
import '../core/models.dart';
import '../providers/store.dart';
import '../widgets/widgets.dart';
import 'commerce_pages.dart'; // v64: برای SalesPage (دکمه ویرایش فاکتور در InvoicePreview)

class InvoicePreviewPage extends StatefulWidget {
  final int saleId;
  // v68fix: اگر true، بعد از بارگذاری، بلافاصله فرم پرداخت (_payFromInvoice) باز می‌شود.
  // استفاده: از تب «طلب ما» در settlements، کاربر روی فاکتور کلیک می‌کند → مستقیم فرم پرداخت.
  final bool autoOpenPay;
  const InvoicePreviewPage({super.key, required this.saleId, this.autoOpenPay = false});
  @override State<InvoicePreviewPage> createState() => _InvoicePreviewPageState();
}

class _InvoicePreviewPageState extends State<InvoicePreviewPage> {
  Map<String, dynamic>? _sale;
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _charges = [];
  bool _loading = true;
  bool _autoOpened = false;  // v68fix: جلوگیری از باز شدن چندباره فرم پرداخت
  late String _orientation;
  late String _paperSize;
  late String _invoiceType;
  // ---- v36: زوم پیش‌نمایش فاکتور (با دکمه‌های +/- یا اسلایدر قابل تنظیم) ----
  double _zoom = 1.0;
  // ---- v47: کنترلر زوم برای همگام‌سازی دکمه‌ها و pinch-to-zoom ----
  final TransformationController _tc = TransformationController();
  final double _baseScale = 1.0;

  @override void dispose() {
    _tc.dispose();
    super.dispose();
  }

  @override void initState() {
    super.initState();
    final s = context.read<Store>();
    _orientation = s.invoiceOrientation;
    _paperSize = s.invoiceSize;
    _invoiceType = s.defaultInvoiceType;
    _load();
  }

  Future<void> _load() async {
    final sale = await DB.rawFirst('SELECT s.*, c.name customer_name, c.mobile customer_mobile, c.phone customer_phone, c.address customer_address, c.national_id customer_nid, c.economic_code customer_econ, c.postal_code customer_postal, c.balance customer_balance FROM sales s LEFT JOIN customers c ON c.id = s.customer_id WHERE s.id = ?', [widget.saleId]);
    _sale = sale;
    if (sale != null) {
      _items = await DB.query('sale_items', where: 'sale_id = ?', whereArgs: [widget.saleId]);
      _charges = await DB.query('sale_charges', where: 'sale_id = ?', whereArgs: [widget.saleId]);
      _invoiceType = sale['invoice_type'] as String? ?? _invoiceType;
      // v65: بارگذاری مجموع برگشت‌های این فاکتور برای محاسبه دقیق باقی‌مانده
      // مهم: sale.paid در store (createSaleReturn) به نسبت برگشت کاهش می‌یابد،
      // پس paid فعلی در DB = مبلغ واقعی پرداخت‌شده (بعد از برگشت).
      final returnsRows = await DB.query('sale_returns', where: 'sale_id = ?', whereArgs: [widget.saleId]);
      _returnsTotal = returnsRows.fold<double>(0, (s, r) => s + ((r['total'] as num?)?.toDouble() ?? 0));
    }
    if (mounted) setState(() => _loading = false);
    // v68fix: باز کردن خودکار فرم پرداخت (از تب «طلب ما»)
    if (mounted && widget.autoOpenPay && !_autoOpened && _sale != null) {
      _autoOpened = true;
      final remaining = _remainingAmount();
      if (remaining > 0.01) {
        // تأخیر کوچک تا frame اول رسم شود
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _payFromInvoice(context, context.read<Store>());
        });
      } else {
        // قبلاً تسویه شده → پیام و بستن
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            showError(context, 'این فاکتور تسویه شده است');
            Navigator.pop(context);
          }
        });
      }
    }
  }

  // v65: مجموع برگشتی‌های این فاکتور
  double _returnsTotal = 0;

  // v58fix/v65: محاسبه باقی‌مانده فاکتور (مجموع مؤثر - پرداختی مؤثر)
  // effective_total = total - returns_total، effective_paid = paid (مقدار فعلی که در store کاهش یافته)
  double _remainingAmount() {
    if (_sale == null) return 0;
    final total = (_sale!['total'] as num?)?.toDouble() ?? 0;
    final paid = (_sale!['paid'] as num?)?.toDouble() ?? 0;
    final effectiveTotal = total - _returnsTotal;
    final effectivePaid = paid.clamp(0.0, double.infinity);
    final remaining = effectiveTotal - effectivePaid;
    return remaining > 0 ? remaining : 0;
  }

    // v58fix: پرداخت از فاکتور — با انتخاب حساب/بانک، ثبت در account_transactions
    Future<void> _payFromInvoice(BuildContext context, Store store) async {
      final sale = _sale;
      if (sale == null) return;
      // v73fix: محاسبه مقادیر برای کادر خلاصه — sale.paid فقط نقدی+چک cleared.
      // برای نمایش «باقی‌مانده»، چک pending متصل به این فاکتور را به effectivePaid اضافه می‌کنیم.
      final total = (sale['total'] as num?)?.toDouble() ?? 0;
      final paid = (sale['paid'] as num?)?.toDouble() ?? 0;
      // جمع چک‌های pending متصل به این فاکتور (نمایشی، در sale.paid واقعی نیست)
      final pendingChequeRows = await DB.rawQuery(
        "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques WHERE sale_id = ? AND status = 'pending'",
        [sale['id']]);
      final pendingCheques = (pendingChequeRows.first['c'] as num?)?.toDouble() ?? 0;
      final effectiveTotal = total - _returnsTotal;
      final effectivePaid = (paid + pendingCheques).clamp(0.0, double.infinity);
      final remaining = (effectiveTotal - effectivePaid).clamp(0.0, double.infinity);
      if (remaining <= 0.01) {
        showError(context, 'این فاکتور تسویه شده است');
        return;
      }
      final customerId = sale['customer_id'] as int?;
      if (customerId == null) {
        showError(context, 'فاکتور مشتری ندارد');
        return;
      }
      // v66fix: فیلد مبلغ خالی (نه باقی‌مانده) — کاربر مبلغ پرداختی را وارد می‌کند.
      final amount = TextEditingController();
      final notes = TextEditingController(text: 'پرداخت از فاکتور ${sale['code']}');
      // v68fix: فیلدهای چک
      final chequeNo = TextEditingController();
      final chequeBank = TextEditingController();
      final chequeDate = TextEditingController(text: H.today());
      String method = 'cash';
    int? accountId = store.accounts.isNotEmpty ? store.accounts.first['id'] as int : null;
    final formKey = GlobalKey<FormState>();
    final customerName = sale['customer_name'] as String? ?? 'مشتری';

    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => AlertDialog(
      title: Text('پرداخت از فاکتور ${sale['code']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
      content: SizedBox(width: double.maxFinite, child: Form(key: formKey, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        // v66fix: کادر خلاصه فاکتور — مبلغ کل، پیش‌پرداخت، باقی‌مانده
        Container(padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: AppColors.moduleColors['sales']!.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['sales']!.withOpacity(0.25))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.receipt_long_rounded, color: AppColors.moduleColors['sales'], size: 18),
              const SizedBox(width: 6),
              Expanded(child: Text('فاکتور ${sale['code']} • $customerName', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700))),
            ]),
            const SizedBox(height: 8),
            _paySummaryRowInv('مبلغ کل فاکتور', H.money(effectiveTotal)),
            _paySummaryRowInv('پرداختی', H.money(effectivePaid), color: AppColors.success),
            _paySummaryRowInv('باقی‌مانده', H.money(remaining), color: AppColors.danger, bold: true),
          ])),
        TextFormField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مبلغ پرداخت (تومان)', labelStyle: TextStyle(fontFamily: 'Vazirmatn'), hintText: 'مبلغ را وارد کنید'), validator: H.requiredNum),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(value: method, decoration: const InputDecoration(labelText: 'روش پرداخت'),
          items: const [DropdownMenuItem(value: 'cash', child: Text('نقدی')), DropdownMenuItem(value: 'card', child: Text('کارتی')), DropdownMenuItem(value: 'transfer', child: Text('انتقال')), DropdownMenuItem(value: 'cheque', child: Text('چک'))],
          onChanged: (v) => ss(() => method = v ?? 'cash')),
        // v68fix: فیلدهای چک (شماره/بانک/سررسید) وقتی روش چک است
        if (method == 'cheque') ...[
          const SizedBox(height: 8),
          TextFormField(controller: chequeNo, decoration: const InputDecoration(labelText: 'شماره چک', labelStyle: TextStyle(fontFamily: 'Vazirmatn'))),
          const SizedBox(height: 8),
          TextFormField(controller: chequeBank, decoration: const InputDecoration(labelText: 'بانک', labelStyle: TextStyle(fontFamily: 'Vazirmatn'))),
          const SizedBox(height: 8),
          TextFormField(controller: chequeDate, decoration: const InputDecoration(labelText: 'تاریخ سررسید (YYYY/MM/DD)', labelStyle: TextStyle(fontFamily: 'Vazirmatn')), keyboardType: TextInputType.number),
        ],
        if (store.accounts.isNotEmpty && method != 'cheque') Padding(padding: const EdgeInsets.only(top: 8), child: DropdownButtonFormField<int>(
          value: accountId,
          decoration: const InputDecoration(labelText: 'حساب/بانک دریافتی'),
          items: store.accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['name']} (موجودی: ${H.money((a['balance'] as num?)?.toDouble() ?? 0)})', style: const TextStyle(fontFamily: 'Vazirmatn')))).toList(),
          onChanged: (v) => ss(() => accountId = v),
        )),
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
      if (method == 'cheque') {
        // v73fix: ثبت چک (pending) — sale.paid تغییر نمی‌کند (مطابق v22/v23).
        // sale.paid فقط نقدی + چک cleared را شامل می‌شود. چک pending فقط در جدول cheques
        // ثبت می‌شود و در محاسبه «باقی‌مانده نمایشی» از طریق pendingCheques لحاظ می‌گردد.
        // وقتی چک وصول شود (setChequeStatus cleared)، sale.paid += amt انجام می‌شود.
        final now = DateTime.now().toIso8601String();
        final chqCode = await DB.nextCode('cheques', 'CHQ');
        await DB.transaction((db) async {
          await db.insert('cheques', {
            'code': chqCode, 'type': 'receipt', 'party_type': 'customer',
            'party_id': customerId, 'party_name': customerName,
            'amount': amt, 'cheque_no': chequeNo.text.trim(),
            'bank': chequeBank.text.trim(), 'branch': '',
            'issue_date': H.today(), 'due_date': chequeDate.text.trim().isEmpty ? H.today() : chequeDate.text.trim(),
            'status': 'pending', 'sale_id': widget.saleId, 'purchase_id': null,
            'notes': notes.text, 'image_path': null, 'created_at': now,
          });
          // v73fix: sale.paid ثابت می‌ماند — چک pending جزء paid واقعی نیست.
          // در نمایش «باقی‌مانده»، pendingCheques از جدول cheques خوانده می‌شود.
        });
        await store.refreshAll();
        await _load();
        if (context.mounted) showSuccess(context, 'چک ${H.money(amt)} در جریان ثبت شد (پس از وصول، طلب اصلاح می‌شود)');
      } else {
        // ثبت پرداخت نقد/کارتی/انتقال با recordPayment (به account_transactions متصل است)
        await store.recordPayment(
          type: 'receipt', partyType: 'customer', partyId: customerId,
          amount: amt, method: method, refType: 'sale', refId: widget.saleId,
          notes: notes.text, accountId: accountId,
        );
        // به‌روزرسانی paid در جدول sales
        final newPaid = ((_sale!['paid'] as num?)?.toDouble() ?? 0) + amt;
        await DB.transaction((db) async {
          await db.rawUpdate('UPDATE sales SET paid = ?, updated_at = ? WHERE id = ?', [newPaid, DateTime.now().toIso8601String(), widget.saleId]);
        });
        await store.refreshAll();
        await _load();
        if (context.mounted) showSuccess(context, 'پرداخت ${H.money(amt)} ثبت شد و به حساب/بانک متصل شد');
      }
    } catch (e) {
      if (context.mounted) showError(context, '$e');
    }
  }
  // v66fix: سطر خلاصه برای کادر پیش‌پرداخت/باقی‌مانده در فرم پرداخت فاکتور فروش
  Widget _paySummaryRowInv(String label, String value, {Color? color, bool bold = false}) {
    return Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [
      Expanded(child: Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: color ?? const Color(0xFF6B5D4F), fontWeight: bold ? FontWeight.w700 : FontWeight.w400))),
      Text(value, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: bold ? FontWeight.w800 : FontWeight.w700, color: color ?? const Color(0xFF3E2C1A))),
    ]));
  }

  @override Widget build(BuildContext context) {
    final store = context.watch<Store>();
    final isLandscape = _orientation == 'landscape';
    final isA4 = _paperSize == 'A4';

    // ---- v43: ابعاد استاندارد واقعی کاغذ (mm) ----
    // A4 portrait: 210×297, A4 landscape: 297×210
    // A5 portrait: 148×210, A5 landscape: 210×148
    final pageWidthMm = isA4 ? (isLandscape ? 297.0 : 210.0) : (isLandscape ? 210.0 : 148.0);
    final pageHeightMm = isA4 ? (isLandscape ? 210.0 : 297.0) : (isLandscape ? 148.0 : 210.0);
    final aspectRatio = pageHeightMm / pageWidthMm;  // ارتفاع/عرض
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(title: const Text('پیش‌نمایش فاکتور'), actions: [
        // v64: دکمه ویرایش فاکتور — باز کردن SalesPage با row
        if (_sale != null)
          IconButton(
            icon: const Icon(Icons.edit_rounded, color: Colors.white),
            tooltip: 'ویرایش فاکتور',
            onPressed: () {
              Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => SalesPage(editSaleId: widget.saleId)));
            },
          ),
        // v58fix: دکمه پرداخت/تسویه از فاکتور — با انتخاب حساب/بانک
        if (_sale != null && _remainingAmount() > 0.01)
          IconButton(
            icon: const Icon(Icons.account_balance_wallet_rounded, color: Colors.white),
            tooltip: 'پرداخت / تسویه (${H.money(_remainingAmount())})',
            onPressed: () => _payFromInvoice(context, store),
          ),
        IconButton(icon: const Icon(Icons.save_alt_rounded), tooltip: 'ذخیره PDF در فایل', onPressed: () => _savePdfToDownloads(context, store)),
        IconButton(icon: const Icon(Icons.print_rounded), tooltip: 'چاپ با انتخاب پرینتر', onPressed: () => _printPdf(context, store)),
        IconButton(icon: const Icon(Icons.share_rounded), tooltip: 'اشتراک‌گذاری PDF', onPressed: () => _sharePdf(context, store)),
      ]),
      body: _loading
        ? const Center(child: CircularProgressIndicator())
        : Column(children: [
            Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: Theme.of(context).cardTheme.color, border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.3)))),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                Expanded(child: DropdownButtonFormField<String>(value: _orientation, isDense: true, decoration: const InputDecoration(labelText: 'جهت', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
                  items: const [DropdownMenuItem(value: 'portrait', child: Text('عمودی')), DropdownMenuItem(value: 'landscape', child: Text('افقی'))],
                  onChanged: (v) async { if (v != null) { setState(() => _orientation = v); await store.saveSetting('invoice_orientation', v); } })),
                const SizedBox(width: 8),
                Expanded(child: DropdownButtonFormField<String>(value: _paperSize, isDense: true, decoration: const InputDecoration(labelText: 'اندازه', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
                  items: const [DropdownMenuItem(value: 'A4', child: Text('A4')), DropdownMenuItem(value: 'A5', child: Text('A5'))],
                  onChanged: (v) async { if (v != null) { setState(() => _paperSize = v); await store.saveSetting('invoice_size', v); } })),
                const SizedBox(width: 8),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(icon: const Icon(Icons.zoom_out_rounded, size: 20), tooltip: 'کوچک‌نمایی', onPressed: _zoom > 0.4 ? () => _setZoom((_zoom - 0.1).clamp(0.4, 4.0)) : null),
                  Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: Theme.of(context).dividerColor.withOpacity(0.1), borderRadius: BorderRadius.circular(6)),
                    child: Text('${(_zoom * 100).round()}٪', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primary))),
                  IconButton(icon: const Icon(Icons.zoom_in_rounded, size: 20), tooltip: 'بزرگ‌نمایی', onPressed: _zoom < 4.0 ? () => _setZoom((_zoom + 0.1).clamp(0.4, 4.0)) : null),
                  IconButton(icon: const Icon(Icons.fit_screen_outlined, size: 20), tooltip: 'برازش صفحه', onPressed: () => _setZoom(1.0)),
                ]),
                ]),
                const SizedBox(height: 6),
                // ---- تنظیمات برگه: تراز افقی/عمودی و حاشیه ----
                Row(children: [
                  Expanded(child: DropdownButtonFormField<String>(value: store.invoiceAlignH, isDense: true, decoration: const InputDecoration(labelText: 'تراز افقی', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
                    items: const [DropdownMenuItem(value: 'left', child: Text('چپ')), DropdownMenuItem(value: 'center', child: Text('وسط')), DropdownMenuItem(value: 'right', child: Text('راست'))],
                    onChanged: (v) async { if (v != null) { await store.saveSetting('invoice_align_h', v); setState(() {}); } })),
                  const SizedBox(width: 8),
                  Expanded(child: DropdownButtonFormField<String>(value: store.invoiceAlignV, isDense: true, decoration: const InputDecoration(labelText: 'تراز عمودی', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
                    items: const [DropdownMenuItem(value: 'top', child: Text('بالا')), DropdownMenuItem(value: 'middle', child: Text('وسط')), DropdownMenuItem(value: 'bottom', child: Text('پایین'))],
                    onChanged: (v) async { if (v != null) { await store.saveSetting('invoice_align_v', v); setState(() {}); } })),
                  const SizedBox(width: 8),
                  Expanded(child: DropdownButtonFormField<int>(value: store.invoiceMargin, isDense: true, decoration: const InputDecoration(labelText: 'حاشیه', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
                    items: const [DropdownMenuItem(value: 14, child: Text('کم')), DropdownMenuItem(value: 28, child: Text('متوسط')), DropdownMenuItem(value: 44, child: Text('زیاد'))],
                    onChanged: (v) async { if (v != null) { await store.saveSetting('invoice_margin', '$v'); setState(() {}); } })),
                ]),
              ])),
            // ---- v47: پیش‌نمایش فاکتور — زوم صفحه+محتوا با هم (InteractiveViewer) ----
            // کل صفحه کاغذ (شامل FittedBox که محتوا را به مقیاس واقعی کاغذ می‌چسباند) داخل
            // InteractiveViewer قرار می‌گیرد → زوم دو‌انگشتی روی صفحه و محتوا همزمان اعمال
            // می‌شود و چیدمان فاکتور به‌هم نمی‌ریزد (محتوا به صفحه چسبیده می‌ماند).
            Expanded(child: Container(
              color: isDark ? const Color(0xFF1A1410) : const Color(0xFFE8E4DE),
              child: LayoutBuilder(builder: (context, constraints) {
                // محاسبه ابعاد کاغذ قابل نمایش در حالت «برازش صفحه» (zoom=1)
                final availW = constraints.maxWidth - 24;
                final availH = constraints.maxHeight - 24;
                double fitW = availW;
                double fitH = fitW * aspectRatio;
                if (fitH > availH) {
                  fitH = availH;
                  fitW = fitH / aspectRatio;
                }
                // اندازه طبیعی کاغذ (۹۶dpi: 1mm ≈ 3.7795px) — برای FittedBox داخلی
                final naturalW = pageWidthMm * 3.7795;
                final naturalH = pageHeightMm * 3.7795;
                return ClipRect(child: InteractiveViewer(
                  transformationController: _tc,
                  minScale: 0.4,
                  maxScale: 4.0,
                  // v47: فعال‌سازی pinch-to-zoom (پیش‌فرض) و pan
                  scaleEnabled: true,
                  panEnabled: true,
                  boundaryMargin: const EdgeInsets.all(double.infinity),
                  clipBehavior: Clip.none,
                  onInteractionEnd: (_) {
                    // v47: به‌روزرسانی مقدار _zoom از روی ماتریس واقعی (دکمه‌ها و pinch همگام)
                    final s = _tc.value.getMaxScaleOnAxis();
                    if ((s - _zoom).abs() > 0.01) setState(() => _zoom = s);
                  },
                  child: Center(child: Padding(
                    padding: const EdgeInsets.all(12),
                    // v47: Container با ابعاد کاغذ در حالت برازش — InteractiveViewer این
                    // بلوک را با ماتریس زوم اعمال می‌کند، پس محتوا به‌صورت یکپارچه بزرگ/کوچک می‌شود.
                    child: Container(
                      width: fitW,
                      height: fitH,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.25), blurRadius: 16, offset: const Offset(0, 6))],
                        border: Border.all(color: Colors.grey.shade400, width: 0.5),
                      ),
                      // v46: FittedBox با SizedBox که هم width و هم height دارد
                      // → scale یکتا و قابل محاسبه (نه ارتفاع نامحدود)
                      child: FittedBox(
                        fit: BoxFit.contain,
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: naturalW,
                          height: naturalH,
                          child: _InvoiceBody(
                            sale: _sale,
                            items: _items,
                            charges: _charges,
                            store: store,
                            isMarket: false,
                            isLandscape: isLandscape,
                            isOfficial: _invoiceType == 'official',
                          ),
                        ),
                      ),
                    ),
                  )),
                ));
              }),
            )),
            // ---- برچسب اندازه برگه ----
            Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), decoration: BoxDecoration(color: Theme.of(context).cardColor, border: Border(top: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.3)))),
              child: Row(children: [
                Icon(Icons.description_outlined, size: 16, color: AppColors.moduleColors['sales']),
                const SizedBox(width: 6),
                Text('اندازه برگه: $_paperSize • جهت: ${isLandscape ? 'افقی' : 'عمودی'} • ${isA4 ? (isLandscape ? '۲۹۷×۲۱۰' : '۲۱۰×۲۹۷') : (isLandscape ? '۲۱۰×۱۴۸' : '۱۴۸×۲۱۰')} میلی‌متر',
                  style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
                const Spacer(),
                Text('زوم: ${(_zoom * 100).round()}٪', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
              ])),
          ]),
    );
  }

  // v47: تنظیم زوم هم از دکمه‌ها و هم از pinch-to-zoom همگام است.
  void _setZoom(double z) {
    setState(() => _zoom = z);
    // اعمال ماتریس زوم روی InteractiveViewer (محتوای صفحه با ماتریس فعلی translate حفظ می‌شود)
    final current = _tc.value;
    _tc.value = Matrix4.identity()
      ..translate(current.getTranslation())
      ..scale(z * _baseScale);
  }

  static const _channel = MethodChannel('com.cakemanager.cakemanager/print');

  Future<void> _printPdf(BuildContext context, Store store) async {
    try {
      final path = await _savePdf(store);
      // v45: نام نمایشی فارسی، ولی فایل از قبل با نام انگلیسی در cache ساخته شده
      // v47: ارسال اندازه و جهت کاغذ به کانال بومی تا چاپ هم با همان تنظیمات اجرا شود.
      await _channel.invokeMethod('printPdf', {
        'path': path,
        'name': 'فاکتور ${_sale?['code'] ?? ''}',
        'paperSize': _paperSize,
        'orientation': _orientation,
      });
    } catch (e) {
      if (context.mounted) showError(context, 'خطا در چاپ فاکتور:\n$e\n\nاگر مشکل ادامه داشت، از گزینه «ذخیره PDF» استفاده کنید.');
    }
  }

  Future<void> _sharePdf(BuildContext context, Store store) async {
    try {
      final path = await _savePdf(store);
      await _channel.invokeMethod('sharePdf', {
        'path': path,
        'name': 'فاکتور ${_sale?['code'] ?? ''}',
      });
    } catch (e) {
      if (context.mounted) showError(context, 'خطا در اشتراک‌گذاری:\n$e');
    }
  }

  // ---- ذخیره مستقیم PDF در مسیر قابل انتخاب توسط کاربر (v33/v34) ----
  // v34: اصلاح باگ ذخیره PDF — دو لایه fallback اضافه شد:
  //   1) ابتدا کانال بومی SAF (ACTION_CREATE_DOCUMENT)
  //   2) اگر کانال بومی در دسترس نبود یا خطا داد، فایل در پوشه Downloads/Documents ذخیره و با Share باز می‌شود
  //   3) اگر فایل PDF خودش ساخته نشد، خطای دقیق به کاربر نشان داده می‌شود (نه فقط «خطا»).
  Future<void> _savePdfToDownloads(BuildContext context, Store store) async {
    String? path;
    try {
      path = await _savePdf(store); // ابتدا PDF را در cache می‌سازیم
    } catch (e) {
      if (context.mounted) showError(context, 'ساخت فایل PDF ناموفق بود:\n$e');
      return;
    }
    // v45: نام فایل انگلیسی برای SAF (برخی نسخه‌های اندروید با نام فارسی مشکل دارند)
    final code = _sale?['code'] ?? '';
    final safeCode = code.toString().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final name = 'invoice_$safeCode';
    // ---- لایه ۱: کانال بومی SAF ----
    try {
      final result = await _channel.invokeMethod<String>('savePdf', {'path': path, 'name': name});
      if (!context.mounted) return;
      if (result == null) {
        // کاربر انصراف داد — خطا نشان نده
        return;
      }
      showSuccess(context, 'فاکتور PDF در مسیر انتخاب‌شده ذخیره شد');
      return;
    } catch (e) {
      // ---- لایه ۲: fallback با Share ----
      try {
        await _channel.invokeMethod('sharePdf', {'path': path, 'name': name});
        if (!context.mounted) return;
        showSuccess(context, 'ذخیره‌سازی مستقیم ممکن نشد. فایل برای اشتراک‌گذاری باز شد — از گزینه «ذخیره» استفاده کنید.');
      } catch (e2) {
        if (context.mounted) showError(context, 'ذخیره PDF ناموفق بود:\n$e\n\n$e2\n\nفایل در cache ساخته شده: $path');
      }
    }
  }

  Future<String> _savePdf(Store store) async {
    final doc = await _buildPdf(store);
    final bytes = await doc.save();
    // ---- v45: ذخیره در cache با نام انگلیسی (رفع خطای چاپ) ----
    // مشکل v44: نام فارسی «فاکتور_...pdf» در برخی نسخه‌های PrintManager اندروید
    // باعث FileNotFoundException می‌شد. نام فایل را به انگلیسی و یکتا می‌سازیم.
    final dir = await getTemporaryDirectory();
    final code = _sale?['code'] ?? DateTime.now().millisecondsSinceEpoch;
    // فقط کاراکترهای ASCII در نام فایل
    final safeCode = code.toString().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final path = '${dir.path}/invoice_$safeCode.pdf';
    await File(path).writeAsBytes(bytes);
    return path;
  }

  Future<pw.Document> _buildPdf(Store store) async {
    final isLandscape = _orientation == 'landscape';
    final isA4 = _paperSize == 'A4';
    final pageFormat = isA4
      ? (isLandscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4)
      : (isLandscape ? PdfPageFormat.a5.landscape : PdfPageFormat.a5);
    final doc = pw.Document();
    // بارگذاری فونت Vazirmatn از assets (آفلاین)
    pw.Font? fontReg;
    pw.Font? fontBold;
    try {
      final regData = await rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf');
      fontReg = pw.Font.ttf(regData);
    } catch (_) {}
    try {
      final boldData = await rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf');
      fontBold = pw.Font.ttf(boldData);
    } catch (_) {}
    final theme = (fontReg != null && fontBold != null)
      ? pw.ThemeData.withFont(base: fontReg, bold: fontBold)
      : pw.ThemeData();
    // ---- تنظیمات برگه: حاشیه و تراز افقی/عمودی محتوا ----
    final m = store.invoiceMargin.toDouble();
    final double ml, mr, mt, mb;
    switch (store.invoiceAlignH) {
      case 'left':   ml = (m - 10).clamp(6, 80); mr = (m + 30).clamp(6, 80); break;
      case 'right':  ml = (m + 30).clamp(6, 80); mr = (m - 10).clamp(6, 80); break;
      default:       ml = m; mr = m;
    }
    switch (store.invoiceAlignV) {
      case 'top':    mt = (m - 10).clamp(6, 80); mb = (m + 30).clamp(6, 80); break;
      case 'bottom': mt = (m + 30).clamp(6, 80); mb = (m - 10).clamp(6, 80); break;
      default:       mt = m + 12; mb = m + 12;
    }
    doc.addPage(pw.Page(
      pageFormat: pageFormat,
      theme: theme,
      margin: pw.EdgeInsets.only(left: ml, top: mt, bottom: mb, right: mr),
      build: (ctx) => pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Expanded(child: _PdfContent(sale: _sale, items: _items, charges: _charges, store: store, isMarket: false, isOfficial: _invoiceType == 'official')),
      ]),
    ));
    return doc;
  }
}

// ---- محتوای PDF ----
class _PdfContent extends pw.StatelessWidget {
  final Map<String, dynamic>? sale;
  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> charges;
  final Store store;
  final bool isMarket;
  final bool isOfficial;
  _PdfContent({required this.sale, required this.items, required this.charges, required this.store, required this.isMarket, this.isOfficial = false});

  // ---- v33: اعمال تنظیمات طراحی فاکتور (رنگ، اندازه لوگو، فونت) ----
  // کاربر می‌خواست: «امکان تنظیم رنگ فاکتور، اندازه لوگو، و فونت هم لازمه»
  // رنگ اصلی: اگر کاربر در تنظیمات رنگی تعیین کرده، از آن استفاده می‌شود؛ در غیر این صورت brown700 (پیش‌فرض).
  PdfColor get _primaryColor => _hexToPdfColor(store.invoicePrimaryColor) ?? PdfColors.brown700;
  PdfColor get _accentColor => _hexToPdfColor(store.invoiceAccentColor) ?? PdfColors.brown400;
  // رنگ روشن‌تر برای پس‌زمینه (با alpha کم)
  // v57fix: alpha را از 0.15 به 0.1 کاهش دادیم تا هماهنگ با پیش‌نمایش (Opacity(0.1)) شود.
  PdfColor get _primaryLightColor => _pdfWithAlpha(_primaryColor, 0.1);
  // اندازه لوگو از تنظیمات (پیش‌فرض 60)
  double get _logoSize => store.invoiceLogoSize.toDouble();
  // اندازه فونت بدنه و عنوان از تنظیمات
  double get _bodyFontSize => store.invoiceFontSizeBody.toDouble();
  double get _titleFontSize => store.invoiceFontSizeTitle.toDouble();

  // تبدیل رشته hex (مثل '8B4513') به PdfColor؛ null اگر رشته خالی یا نامعتبر
  static PdfColor? _hexToPdfColor(String? hex) {
    if (hex == null || hex.isEmpty) return null;
    final h = hex.replaceAll('#', '');
    if (h.length != 6) return null;
    try {
      final v = int.parse(h, radix: 16);
      final r = ((v >> 16) & 0xFF) / 255.0;
      final g = ((v >> 8) & 0xFF) / 255.0;
      final b = (v & 0xFF) / 255.0;
      return PdfColor(r, g, b);
    } catch (_) {
      return null;
    }
  }

  // کمکی: ساخت PdfColor با alpha مشخص (با پایبندی به PdfColor سازنده)
  static PdfColor _pdfWithAlpha(PdfColor c, double alpha) => PdfColor(c.red, c.green, c.blue, alpha);

  @override pw.Widget build(pw.Context context) {
    if (sale == null) return pw.Text('فاکتور یافت نشد');
    final si = store.storeInfo;
    final sections = store.invoiceSections;
    final invType = sale!['invoice_type'] as String? ?? 'simple';
    final isSimple = invType == 'simple'; // فاکتور دستی: فقط نام و شماره خریدار
    final sub = items.fold<double>(0, (s, it) => s + ((it['quantity'] as num) * (it['unit_price'] as num)).toDouble());
    final disc = (sale!['discount'] as num?)?.toDouble() ?? 0;
    final tax = (sale!['tax'] as num?)?.toDouble() ?? 0;
    final grand = (sale!['total'] as num?)?.toDouble() ?? 0;
    final paid = (sale!['paid'] as num?)?.toDouble() ?? 0;

    return pw.Directionality(
      textDirection: pw.TextDirection.rtl,
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        if (sections['header'] ?? true) ...[
          // ---- سربرگ: لوگو + عنوان وسط‌چین + شماره/تاریخ در گوشه ----
          pw.Container(decoration: pw.BoxDecoration(border: pw.Border.all(color: _primaryColor, width: 1.2), borderRadius: pw.BorderRadius.circular(6)),
            padding: const pw.EdgeInsets.all(10),
            child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
              if ((sections['logo'] ?? true) && store.showLogo) ...[_pdfLogo(si), pw.SizedBox(width: 10)],
              pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
                pw.Text(si?.name ?? 'قنادی', style: pw.TextStyle(fontSize: _titleFontSize, fontWeight: pw.FontWeight.bold, color: _primaryColor)),
                pw.SizedBox(height: 2),
                pw.Text(isOfficial ? 'فاکتور رسمی فروش' : 'فاکتور فروش', style: pw.TextStyle(fontSize: _titleFontSize - 1, fontWeight: pw.FontWeight.bold)),
              ])),
              pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
                pw.Text('شماره: ${sale!['code']}', style: const pw.TextStyle(fontSize: 11)),
                pw.Text('تاریخ: ${H.toJalali(sale!['date'] as String?)}', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600)),
              ]),
            ]),
          ),
          pw.SizedBox(height: 8),
        ],
        // ---- کادر مشخصات فروشنده (قابل حذف از تنظیمات) ----
        // نکته: در فاکتور رسمی مشخصات کامل فروشنده (کد اقتصادی/پستی/ملی) نمایش داده می‌شود.
        // در فاکتور دستی (simple) فقط نام و تلفن نمایش داده می‌شود (طبق درخواست کاربر).
        if ((sections['seller'] ?? true) && store.showSeller) pw.Container(decoration: pw.BoxDecoration(border: pw.Border.all(color: _accentColor), borderRadius: pw.BorderRadius.circular(6)),
          padding: const pw.EdgeInsets.all(8),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('مشخصات فروشنده', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _primaryColor)),
            pw.SizedBox(height: 4),
            pw.Wrap(spacing: 16, runSpacing: 2, children: [
              // باگ: «مالک» → «فروشنده»
              if (si?.owner != null) pw.Text('فروشنده: ${si!.owner}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
              if (si?.mobile != null || si?.phone != null) pw.Text('تلفن: ${si?.mobile ?? si?.phone}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
              // کدهای اقتصادی فقط در فاکتور رسمی
              if (isOfficial && si?.economicCode != null && si!.economicCode!.isNotEmpty) pw.Text('کد اقتصادی: ${si.economicCode}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
              if (isOfficial && si?.postalCode != null && si!.postalCode!.isNotEmpty) pw.Text('کد پستی: ${si.postalCode}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
              if (isOfficial && si?.nationalId != null && si!.nationalId!.isNotEmpty) pw.Text('کد ملی: ${si.nationalId}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
            ]),
            if (si?.address != null) pw.Text(si!.address!, style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
          ]),
        ),
        if ((sections['seller'] ?? true) && store.showSeller) pw.SizedBox(height: 8),
        // ---- کادر مشخصات خریدار (دستی = فقط نام و شماره) ----
        if (sections['customer'] ?? true) pw.Container(decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400), borderRadius: pw.BorderRadius.circular(6)),
          padding: const pw.EdgeInsets.all(8),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('مشخصات خریدار', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _primaryColor)),
            pw.SizedBox(height: 4),
            pw.Wrap(spacing: 16, runSpacing: 2, children: [
              pw.Text('نام: ${sale!['customer_name'] ?? '-'}', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
              if (isSimple) ...[
                if (sale!['customer_mobile'] != null) pw.Text('موبایل: ${sale!['customer_mobile']}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                if (sale!['customer_phone'] != null) pw.Text('تلفن: ${sale!['customer_phone']}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
              ] else ...[
                if (sale!['customer_econ'] != null) pw.Text('کد اقتصادی: ${sale!['customer_econ']}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                if (sale!['customer_postal'] != null) pw.Text('کد پستی: ${sale!['customer_postal']}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                if (sale!['customer_nid'] != null) pw.Text('کد ملی: ${sale!['customer_nid']}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                if (sale!['customer_mobile'] != null) pw.Text('موبایل: ${sale!['customer_mobile']}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                if (sale!['customer_phone'] != null) pw.Text('تلفن: ${sale!['customer_phone']}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
              ],
            ]),
            if (!isSimple && sale!['customer_address'] != null) pw.Text('آدرس: ${sale!['customer_address']}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
          ]),
        ),
        pw.SizedBox(height: 10),
        if (sections['items_table'] ?? true) ...[
          _itemsTable(),
          pw.SizedBox(height: 12),
        ],
        if (sections['summary'] ?? true) pw.Padding(padding: const pw.EdgeInsets.only(right: 4), child: pw.Row(children: [
          pw.Spacer(),
          pw.SizedBox(width: 200, child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            _sumRow('جمع کل:', H.money(sub)),
            if (disc > 0) _sumRow('تخفیف:', H.money(disc)),
            ...charges.map((c) => _sumRow('${c['title']}:', H.money(c['amount']))),
            if (isOfficial) _sumRow('ارزش افزوده:', H.money(tax)),
            // ---- v36/v62: کادر مبلغ نهایی در PDF با رنگ متضاد ----
            // v62: رنگ پس‌زمینه ملایم‌تر (alpha=0.85) تا هماهنگ با هدر کمرنگ‌تر باشد.
            // پس‌زمینه از primaryColor و متن/عدد سفید — همیشه خوانا، مستقل از تم.
            pw.Container(padding: pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: pw.BoxDecoration(color: _pdfWithAlpha(_primaryColor, 0.92), borderRadius: pw.BorderRadius.circular(4)),
              child: pw.Row(children: [pw.Text('مبلغ نهایی:', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.white)), pw.Spacer(), pw.Text(H.money(grand), style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColors.white))])),
            // مبلغ به حروف (ویژگی فاکتور رسمی)
            pw.Padding(padding: const pw.EdgeInsets.only(top: 4), child: pw.Container(padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3), decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400, width: 0.5), borderRadius: pw.BorderRadius.circular(3)),
              child: pw.Text('مبلغ به حروف: ${H.moneyWords(grand)}', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)))),
            _sumRow('پرداختی:', H.money(paid)),
            _sumRow('باقی:', H.money(grand - paid), color: PdfColors.red700),
          ])),
        ])),
        if (sale!['customer_id'] != null) ...[
          pw.SizedBox(height: 10),
          _pdfDebtCreditBox(grand, paid),
        ],
        pw.SizedBox(height: 16),
        // ---- فوتر قابل ویرایش ----
        if (sections['footer'] ?? true) pw.Padding(padding: const pw.EdgeInsets.only(top: 4, bottom: 8), child: pw.Text(store.invoiceFooterText, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600))),
        // ---- روش پرداخت (چپ) + کادر مهر و امضای فروشنده (راست) ----
        // باگ: مهر و امضا با toggleهای تنظیمات (showStamp/showSignature) کنترل نمی‌شد.
        // حالا: اگر showStamp فعال باشد مهر، اگر showSignature فعال باشد تصویر امضا چاپ می‌شود.
        if (sections['signature'] ?? true) pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          // روش پرداخت و تاریخ تسویه (سمت چپ)
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('روش پرداخت: ${_paymentLabel(sale!['payment_method'] as String?)}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
            pw.SizedBox(height: 4),
            pw.Text('تاریخ صدور: ${sale!['date'] as String? ?? ''}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
          ]),
          pw.Spacer(),
          // کادر مهر و امضای فروشنده (سمت راست) — تصویر مهر + تصویر امضا + خط امضا
          pw.Container(width: 120, padding: const pw.EdgeInsets.only(top: 4, bottom: 6), decoration: pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: PdfColors.grey500, width: 0.8))),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
              // مهر فروشنده (اگر در تنظیمات فعال باشد)
              if (store.showStamp) _pdfStamp(si),
              // تصویر امضای دستی فروشنده (اگر در تنظیمات فعال باشد)
              if (store.showSignature) _pdfSignature(si),
              pw.SizedBox(height: 4),
              pw.Text('مهر و امضای فروشنده', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700)),
            ])),
        ]),
      ]),
    );
  }

  pw.Widget _pdfLogo(StoreInfo? si) {
    final size = _logoSize;
    if (si?.logoPath != null && File(si!.logoPath!).existsSync()) {
      try {
        final bytes = File(si.logoPath!).readAsBytesSync();
        return pw.Image(pw.MemoryImage(bytes), width: size, height: size);
      } catch (_) {}
    }
    return pw.Container(width: size, height: size, decoration: pw.BoxDecoration(color: _primaryColor, borderRadius: pw.BorderRadius.circular(8)));
  }

  // تصویر مهر فروشنده برای چاپ (در صورت وجود)
  // باگ: وقتی تصویر مهر آپلود نشده بود، فضای خالی ۶۴×۶۴ نمایش داده می‌شد و کاربر می‌گفت «مهر ناپیدا است».
  // حل: اگر تصویر موجود نباشد، یک مهر متنی (دایره با نام فروشگاه) به‌عنوان جایگزین نمایش داده می‌شود.
  pw.Widget _pdfStamp(StoreInfo? si) {
    if (si?.stampPath != null && File(si!.stampPath!).existsSync()) {
      try {
        final bytes = File(si.stampPath!).readAsBytesSync();
        return pw.Image(pw.MemoryImage(bytes), width: 64, height: 64);
      } catch (_) {}
    }
    // ---- مهر متنی جایگزین: دایره با نام فروشگاه ----
    final stampName = (si?.name ?? 'قنادی').trim();
    return pw.Container(
      width: 72, height: 72,
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        shape: pw.BoxShape.circle,
        border: pw.Border.all(color: PdfColors.red700, width: 1.5),
      ),
      child: pw.Container(
        width: 60, height: 60,
        alignment: pw.Alignment.center,
        decoration: pw.BoxDecoration(
          shape: pw.BoxShape.circle,
          border: pw.Border.all(color: PdfColors.red700, width: 0.6),
        ),
        child: pw.Padding(padding: const pw.EdgeInsets.all(4),
          child: pw.Text(stampName,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold, color: PdfColors.red700),
            maxLines: 3,
          ),
        ),
      ),
    );
  }

  // تصویر امضای دستی فروشنده برای چاپ (در صورت وجود)
  pw.Widget _pdfSignature(StoreInfo? si) {
    if (si?.signaturePath != null && File(si!.signaturePath!).existsSync()) {
      try {
        final bytes = File(si.signaturePath!).readAsBytesSync();
        return pw.Image(pw.MemoryImage(bytes), width: 90, height: 40);
      } catch (_) {}
    }
    return pw.SizedBox(width: 90, height: 20);
  }

  pw.Widget _itemsTable() {
    // جدول با جهت راست‌به‌چپ: ستون ردیف در سمت راست و ستون مبلغ در سمت چپ.
    // در فاکتور رسمی، ستون «مالیات» به‌صورت جداگانه نمایش داده می‌شود (per-item tax).
    // ---- v36: اصلاح قطعی ترتیب ستون‌ها در PDF (کتابخانه pdf) ----
    // برخلاف تصور قبلی، در pw.Table با Directionality(rtl) کتابخانه pdf، children از
    // چپ به راست چیده می‌شوند (children[0]=سمت چپ، children[last]=سمت راست).
    // پس برای نمایش استاندارد فاکتور فارسی (ردیف سمت راست، مبلغ سمت چپ)، ترتیب children
    // باید برعکس باشد: [مبلغ، [مالیات]، فی، مقدار، شرح، ردیف].
    final showTaxCol = isOfficial;
    // اندازه ستون‌ها (index 0 = سمت چپ): مبلغ، [مالیات]، فی، مقدار، شرح، ردیف
    final colWidths = showTaxCol
      ? const {0: pw.FlexColumnWidth(1.4), 1: pw.FlexColumnWidth(1.2), 2: pw.FlexColumnWidth(1.2), 3: pw.FlexColumnWidth(1.0), 4: pw.FlexColumnWidth(3), 5: pw.FixedColumnWidth(26)}
      : const {0: pw.FlexColumnWidth(1.6), 1: pw.FlexColumnWidth(1.4), 2: pw.FlexColumnWidth(1.2), 3: pw.FlexColumnWidth(3), 4: pw.FixedColumnWidth(28)};
    return pw.Table(border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.4), columnWidths: colWidths, children: [
      // هدر: مبلغ، [مالیات]، فی، مقدار، شرح، ردیف (children از چپ به راست)
      // v62/v69fix/v69fix2: رنگ پس‌زمینه هدر — بسیار شفاف‌تر (alpha 0.04) تا در چاپ ملایم‌تر باشد.
      // طبق درخواست کاربر، ردیف تا مبلغ خیلی پررنگ بود. حالا ملایم‌تر.
      pw.TableRow(decoration: pw.BoxDecoration(color: _pdfWithAlpha(_primaryColor, 0.04)), children: showTaxCol
        ? [_th('مبلغ'), _th('مالیات'), _th('فی واحد'), _th('مقدار'), _th('شرح کالا'), _th('ردیف')]
        : [_th('مبلغ'), _th('فی واحد'), _th('مقدار'), _th('شرح کالا'), _th('ردیف')]),
      ...items.asMap().entries.map((e) {
        final it = e.value;
        final qty = (it['quantity'] as num).toDouble();
        final price = (it['unit_price'] as num).toDouble();
        final lineTax = (it['tax'] as num?)?.toDouble() ?? 0;
        final name = it['description'] as String? ?? store.recipeById(it['recipe_id'] as int?)?.name ?? store.materialById(it['material_id'] as int?)?.name ?? 'کالا';
        final unit = store.unitName(it['unit_id'] as int?);
        // سلول‌ها از چپ به راست: مبلغ، [مالیات]، فی، مقدار، شرح، ردیف
        final cells = showTaxCol
          ? [_td(H.money(qty * price)), _td(H.money(lineTax)), _td(H.money(price)), _td('${H.num(qty)} ${unit ?? ''}'), _td(name), _td('${e.key + 1}')]
          : [_td(H.money(qty * price)), _td(H.money(price)), _td('${H.num(qty)} ${unit ?? ''}'), _td(name), _td('${e.key + 1}')];
        // v57fix/v69fix/v69fix2: رنگ ردیف فرد بسیار شفاف‌تر — 0xFFFFFEFA (تقریباً سفید کرمی).
        return pw.TableRow(decoration: pw.BoxDecoration(color: e.key.isEven ? PdfColors.white : const PdfColor.fromInt(0xFFFFFEFA)), children: cells);
      }),
    ]);
  }

  // هدر جدول: متن وسط‌چین (خوانا در ستون‌های باریک‌تر)
  // ---- v36: textAlign به center تغییر یافت ----
  pw.Widget _th(String t) => pw.Padding(padding: pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4), child: pw.Text(t, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: _bodyFontSize, fontWeight: pw.FontWeight.bold)));
  // سلول جدول: متن وسط‌چین
  pw.Widget _td(String t, {bool bold = false}) => pw.Padding(padding: pw.EdgeInsets.symmetric(vertical: 5, horizontal: 4), child: pw.Text(t, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: _bodyFontSize - 1, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)));
  pw.Widget _sumRow(String label, String value, {PdfColor? color}) => pw.Padding(padding: pw.EdgeInsets.symmetric(vertical: 2, horizontal: 8), child: pw.Row(children: [pw.Text(label, style: pw.TextStyle(fontSize: _bodyFontSize, color: PdfColors.grey600)), pw.Spacer(), pw.Text(value, style: pw.TextStyle(fontSize: _bodyFontSize, fontWeight: pw.FontWeight.bold, color: color ?? PdfColors.black))]));

  String _paymentLabel(String? m) => switch (m) {
    'cash' => 'نقد', 'card' => 'کارتی', 'credit' => 'نسیه', 'transfer' => 'انتقال', _ => '-',
  };

  // ---- باکس بدهی/طلب (سبک هلو) ----
  // v56: اصلاح محاسبه «مانده قبلی» — قبلاً prevBal = curBal - (grand - paid) بود
  // که برای فاکتورهای چکی اشتباه بود (paid = مبلغ چک ولی debtPaid = 0 چون چک جایگزین نقد نیست).
  // اکنون prevBal = curBal - (grand - debtPaid) که debtPaid = paid برای نقد/کارتی/انتقال،
  // و 0 برای چک (چک وصول‌نشده هنوز بدهی را کم نمی‌کند).
  pw.Widget _pdfDebtCreditBox(double grand, double paid) {
    final curBal = (sale!['customer_balance'] as num?)?.toDouble() ?? 0;
    final method = sale!['payment_method'] as String?;
    // v56: debtPaid = مبلغی که واقعاً از بدهی کسر شده (چک وصول‌نشده = 0)
    final debtPaid = (method == 'cheque') ? 0.0 : paid;
    final prevBal = curBal - (grand - debtPaid);
    final status = curBal > 0.5 ? 'بدهکار' : (curBal < -0.5 ? 'طلبکار' : 'تسویه');
    final statusColor = curBal > 0.5 ? PdfColors.red700 : (curBal < -0.5 ? PdfColors.green700 : PdfColors.grey700);
    pw.Widget row(String label, String value, {PdfColor? color}) => pw.Padding(padding: pw.EdgeInsets.symmetric(vertical: 1.5), child: pw.Row(children: [pw.Text(label, style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700)), pw.Spacer(), pw.Text(value, style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: color ?? PdfColors.black))]));
    // v56: برچسب پرداختی — برای چک «چک»، برای نقدی «پرداختی»
    final paidLabel = (method == 'cheque') ? 'چک:' : 'پرداختی:';
    return pw.Container(decoration: pw.BoxDecoration(border: pw.Border.all(color: _accentColor, width: 0.8), borderRadius: pw.BorderRadius.circular(5)),
      padding: pw.EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Container(padding: const pw.EdgeInsets.only(bottom: 4), decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _pdfWithAlpha(_accentColor, 0.5), width: 0.5))),
          child: pw.Text('وضعیت حساب خریدار', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _primaryColor))),
        row('مانده قبلی:', H.money(prevBal)),
        row('جمع این فاکتور:', H.money(grand)),
        row(paidLabel, H.money(paid)),
        pw.Divider(color: _pdfWithAlpha(_accentColor, 0.5), height: 6, thickness: 0.5),
        pw.Row(children: [pw.Text('مانده فعلی:', style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)), pw.Spacer(), pw.Text(H.money(curBal), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: statusColor)),
          pw.SizedBox(width: 6),
          pw.Container(padding: pw.EdgeInsets.symmetric(horizontal: 6, vertical: 1), decoration: pw.BoxDecoration(color: statusColor, borderRadius: pw.BorderRadius.circular(3)), child: pw.Text(status, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.white))),
        ]),
      ]),
    );
  }
}

// ---- بدنه فاکتور در app (پیش‌نمایش) ----
class _InvoiceBody extends StatelessWidget {
  final Map<String, dynamic>? sale;
  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> charges;
  final Store store;
  final bool isMarket;
  final bool isLandscape;
  final bool isOfficial;
  const _InvoiceBody({required this.sale, required this.items, required this.charges, required this.store, required this.isMarket, required this.isLandscape, this.isOfficial = false});

  // ---- v33: اعمال تنظیمات طراحی فاکتور در پیش‌نمایش ----
  // رنگ اصلی: اگر کاربر در تنظیمات رنگی تعیین کرده، از آن استفاده می‌شود؛ در غیر این صورت AppColors.primary.
  Color get _primaryColor => _hexToColor(store.invoicePrimaryColor) ?? AppColors.primary;
  Color get _accentColor => _hexToColor(store.invoiceAccentColor) ?? AppColors.primary.withOpacity(0.4);
  // v61: _primaryLightColor یکسان با PDF (alpha = 0.1) — برای یکسان‌سازی پیش‌نمایش و چاپ
  Color get _primaryLightColor => _primaryColor.withOpacity(0.1);
  double get _logoSize => store.invoiceLogoSize.toDouble();
  double get _bodyFontSize => store.invoiceFontSizeBody.toDouble();
  double get _titleFontSize => store.invoiceFontSizeTitle.toDouble();

  static Color? _hexToColor(String? hex) {
    if (hex == null || hex.isEmpty) return null;
    final h = hex.replaceAll('#', '');
    if (h.length != 6) return null;
    try {
      return Color(int.parse('FF$h', radix: 16));
    } catch (_) {
      return null;
    }
  }

  Widget _buildLogo(StoreInfo? si) {
    final size = _logoSize;
    if (si?.logoPath != null && store.showLogo && File(si!.logoPath!).existsSync()) {
      return ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(File(si.logoPath!), width: size, height: size, errorBuilder: (c, e, s) => _defaultLogo()));
    }
    return _defaultLogo();
  }

  Widget _defaultLogo() => Container(width: _logoSize, height: _logoSize, decoration: BoxDecoration(color: _primaryColor, borderRadius: BorderRadius.circular(8)), child: Icon(Icons.cake_rounded, color: Colors.white, size: _logoSize * 0.5));

  @override Widget build(BuildContext context) {
    if (sale == null) return const Padding(padding: EdgeInsets.all(20), child: Text('فاکتور یافت نشد'));
    final si = store.storeInfo;
    final sections = store.invoiceSections;
    final invType = sale!['invoice_type'] as String? ?? 'simple';
    final isSimple = invType == 'simple'; // فاکتور دستی: فقط نام و شماره خریدار
    final sub = items.fold<double>(0, (s, it) => s + ((it['quantity'] as num) * (it['unit_price'] as num)).toDouble());
    final disc = (sale!['discount'] as num?)?.toDouble() ?? 0;
    final tax = (sale!['tax'] as num?)?.toDouble() ?? 0;
    final grand = (sale!['total'] as num?)?.toDouble() ?? 0;
    final paid = (sale!['paid'] as num?)?.toDouble() ?? 0;

    return Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (sections['header'] ?? true) ...[
        // ---- سربرگ: لوگو + عنوان وسط‌چین + شماره/تاریخ گوشه ----
        Container(decoration: BoxDecoration(border: Border.all(color: _primaryColor, width: 1.2), borderRadius: BorderRadius.circular(6)),
          padding: const EdgeInsets.all(10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            if (sections['logo'] ?? true) ...[_buildLogo(si), const SizedBox(width: 10)],
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Text(si?.name ?? 'قنادی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: _titleFontSize, fontWeight: FontWeight.w700, color: _primaryColor)),
              const SizedBox(height: 2),
              Text(isOfficial ? 'فاکتور رسمی فروش' : 'فاکتور فروش', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: _titleFontSize - 1, fontWeight: FontWeight.w700, color: Colors.black)),
            ])),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('شماره: ${sale!['code']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Colors.black87)),
              Text('تاریخ: ${H.toJalali(sale!['date'] as String?)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
            ]),
          ]),
        ),
        const SizedBox(height: 8),
      ],
      // ---- کادر مشخصات فروشنده (قابل حذف از تنظیمات) ----
      if ((sections['seller'] ?? true) && store.showSeller) ...[
        Container(decoration: BoxDecoration(border: Border.all(color: _accentColor), borderRadius: BorderRadius.circular(6)),
          padding: const EdgeInsets.all(8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('مشخصات فروشنده', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: _primaryColor)),
            const SizedBox(height: 4),
            Wrap(spacing: 16, runSpacing: 2, children: [
              // باگ: «مالک» → «فروشنده»
              if (si?.owner != null) Text('فروشنده: ${si!.owner}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
              if (si?.mobile != null || si?.phone != null) Text('تلفن: ${si?.mobile ?? si?.phone}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
              if (isOfficial && si?.economicCode != null && si!.economicCode!.isNotEmpty) Text('کد اقتصادی: ${si.economicCode}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
              if (isOfficial && si?.postalCode != null && si!.postalCode!.isNotEmpty) Text('کد پستی: ${si.postalCode}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
              if (isOfficial && si?.nationalId != null && si!.nationalId!.isNotEmpty) Text('کد ملی: ${si.nationalId}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
            ]),
            if (si?.address != null) Text(si!.address!, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
          ]),
        ),
        const SizedBox(height: 8),
      ],
      // ---- کادر مشخصات خریدار (دستی = فقط نام و شماره) ----
      if (sections['customer'] ?? true) Container(decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade400), borderRadius: BorderRadius.circular(6)),
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('مشخصات خریدار', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: _primaryColor)),
          const SizedBox(height: 4),
          Wrap(spacing: 16, runSpacing: 2, children: [
            Text('نام: ${sale!['customer_name'] ?? '-'}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600)),
            if (isSimple) ...[
              if (sale!['customer_mobile'] != null) Text('موبایل: ${sale!['customer_mobile']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
              if (sale!['customer_phone'] != null) Text('تلفن: ${sale!['customer_phone']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
            ] else ...[
              if (sale!['customer_econ'] != null) Text('کد اقتصادی: ${sale!['customer_econ']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
              if (sale!['customer_postal'] != null) Text('کد پستی: ${sale!['customer_postal']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
              if (sale!['customer_nid'] != null) Text('کد ملی: ${sale!['customer_nid']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
              if (sale!['customer_mobile'] != null) Text('موبایل: ${sale!['customer_mobile']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
              if (sale!['customer_phone'] != null) Text('تلفن: ${sale!['customer_phone']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
            ],
          ]),
          if (!isSimple && sale!['customer_address'] != null) Text('آدرس: ${sale!['customer_address']}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
        ]),
      ),
      const SizedBox(height: 10),
      // جدول اقلام: در فاکتور رسمی ستون «مالیات» جداگانه نمایش داده می‌شود
      // ---- v34: اصلاح قطعی باگ «ستون‌های ردیف تا مبلغ برعکس شده» ----
      // علت واقعی: در Flutter، Table داخل Directionality(rtl) children را از راست به چپ می‌چیند.
      // یعنی children[0] = سمت راست، children[last] = سمت چپ.
      // پس برای نمایش استاندارد فاکتور فارسی (از راست به چپ: ردیف، شرح، مقدار، فی، [مالیات]، مبلغ)
      // کافی است children را به همین ترتیب بدهیم: [ردیف، شرح، مقدار، فی، [مالیات]، مبلغ].
      // v32/v33 اشتباهاً فرض می‌کرد Directionality.rtl اثر ندارد و children را برعکس می‌داد.
      if (sections['items_table'] ?? true) Directionality(
        // ---- v34.1: اصلاح قطعی باگ «ستون‌های فاکتور چپ به راست» ----
        // علت واقعی: Material Table در Flutter 3.24+ رفتار Directionality.rtl را روی children
        // اعمال نمی‌کند — children همیشه از چپ به راست چیده می‌شوند (children[0]=سمت چپ).
        // راه‌حل: جدول را داخل Directionality.ltr قرار می‌دهیم تا ترتیب children قطعی باشد
        // (children[0]=سمت چپ) و سپس هر سلول را به‌صورت جداگانه RTL (textAlign: right) می‌چینیم.
        // ترتیب children از چپ به راست: [مبلغ، [مالیات]، فی، مقدار، شرح، ردیف] → نمایش: مبلغ چپ، ردیف راست.
        textDirection: TextDirection.ltr,
        child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder.all(color: Colors.grey.shade400, width: 0.5),
        columnWidths: isOfficial
          ? const {0: FlexColumnWidth(1.4), 1: FlexColumnWidth(1.2), 2: FlexColumnWidth(1.2), 3: FlexColumnWidth(1.0), 4: FlexColumnWidth(3), 5: FlexColumnWidth(0.4)}
          : (isLandscape
            ? const {0: FlexColumnWidth(1.5), 1: FlexColumnWidth(1.2), 2: FlexColumnWidth(1.2), 3: FlexColumnWidth(3), 4: FlexColumnWidth(0.5)}
            : const {0: FlexColumnWidth(1.2), 1: FlexColumnWidth(1), 2: FlexColumnWidth(1), 3: FlexColumnWidth(2.5), 4: FlexColumnWidth(0.5)}),
        children: [
          // هدر (children از چپ به راست): مبلغ، [مالیات]، فی، مقدار، شرح، ردیف
          // v62/v69fix: رنگ هدر بسیار شفاف‌تر (alpha از 0.15 به 0.06) — هماهنگ با PDF.
          TableRow(decoration: BoxDecoration(color: _primaryColor.withOpacity(0.06)), children: isOfficial
            ? [_th('مبلغ'), _th('مالیات'), _th('فی واحد'), _th('مقدار'), _th('شرح کالا'), _th('ردیف')]
            : [_th('مبلغ'), _th('فی واحد'), _th('مقدار'), _th('شرح کالا'), _th('ردیف')]),
          ...items.asMap().entries.map((e) {
            final it = e.value;
            final qty = (it['quantity'] as num).toDouble();
            final price = (it['unit_price'] as num).toDouble();
            final lineTax = (it['tax'] as num?)?.toDouble() ?? 0;
            final name = it['description'] as String? ?? store.recipeById(it['recipe_id'] as int?)?.name ?? store.materialById(it['material_id'] as int?)?.name ?? 'کالا';
            final unit = store.unitName(it['unit_id'] as int?);
            // سلول‌ها (children از چپ به راست): مبلغ، [مالیات]، فی، مقدار، شرح، ردیف
            final cells = isOfficial
              ? [_td(H.money(qty * price), bold: true), _td(H.money(lineTax)), _td(H.money(price)), _td('${H.num(qty)} ${unit ?? ''}'), _td(name), _td('${e.key + 1}')]
              : [_td(H.money(qty * price), bold: true), _td(H.money(price)), _td('${H.num(qty)} ${unit ?? ''}'), _td(name), _td('${e.key + 1}')];
            // v69fix: رنگ ردیف فرد شفاف‌تر (0xFFFEFBF3)
            return TableRow(decoration: BoxDecoration(color: e.key.isEven ? Colors.white : const Color(0xFFFEFBF3)), children: cells);
          }),
        ],
      )),
      const SizedBox(height: 12),
      if (sections['summary'] ?? true) Padding(padding: const EdgeInsets.only(right: 4), child: Row(children: [
        const Spacer(),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sumRow('جمع کل:', H.money(sub)),
          if (disc > 0) _sumRow('تخفیف:', H.money(disc)),
          ...charges.map((c) => _sumRow('${c['title']}:', H.money(c['amount']))),
          if (isOfficial) _sumRow('مالیات بر ارزش افزوده:', H.money(tax)),
          // ---- v36/v62: کادر مبلغ نهایی با رنگ متضاد (نه همرنگ پس‌زمینه) ----
          // علت: قبلاً پس‌زمینه و عدد هر دو از _primaryColor بودند → در تم کاراملی هم‌رنگ می‌شدند.
          // حالا: پس‌زمینه خاکستری روشن (ثابت در همه تم‌ها)، عدد با رنگ متضاد (مشکی برفیق).
          // v62: alpha=0.92 تا ملایم‌تر و هماهنگ با هدر کمرنگ‌تر باشد.
          Container(padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: _primaryColor.withOpacity(0.92), borderRadius: BorderRadius.circular(4)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: Text('مبلغ نهایی:', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white))),
                const SizedBox(width: 8),
                Text(H.money(grand), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
              ],
            )),
          Padding(padding: const EdgeInsets.only(top: 4), child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3), decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade400, width: 0.5), borderRadius: BorderRadius.circular(3)),
            child: Text('مبلغ به حروف: ${H.moneyWords(grand)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)))),
          _sumRow('پرداختی:', H.money(paid)),
          _sumRow('باقی:', H.money(grand - paid), color: AppColors.danger),
        ])),
      ])),
      if (sale!['customer_id'] != null) ...[
        const SizedBox(height: 10),
        _debtCreditBox(grand, paid),
      ],
      const SizedBox(height: 16),
      // ---- فوتر قابل ویرایش + روش پرداخت پایین سمت راست ----
      if (sections['footer'] ?? true) Padding(padding: const EdgeInsets.only(top: 4, bottom: 8), child: Text(store.invoiceFooterText, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, color: Colors.black54))),
      if (sections['signature'] ?? true) Padding(padding: const EdgeInsets.only(top: 8), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        // روش پرداخت و تاریخ (سمت چپ)
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('روش پرداخت: ${_paymentLabel(sale!['payment_method'] as String?)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.black54)),
          const SizedBox(height: 4),
          Text('تاریخ صدور: ${sale!['date'] as String? ?? ''}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, color: Colors.black54)),
        ]),
        const Spacer(),
        // کادر مهر و امضای فروشنده (سمت راست) — مهر + تصویر امضای دستی
        Container(width: 120, padding: const EdgeInsets.only(top: 4, bottom: 6), decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.grey.shade500, width: 0.8))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.center, children: [
            // مهر فروشنده (اگر در تنظیمات فعال باشد)
            if (store.showStamp)
              if (si?.stampPath != null && File(si!.stampPath!).existsSync())
                ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(File(si.stampPath!), width: 64, height: 64, errorBuilder: (c, e, s) => _defaultStamp(si)))
              else _defaultStamp(si),
            // تصویر امضای دستی فروشنده (اگر در تنظیمات فعال باشد)
            if (store.showSignature)
              if (si?.signaturePath != null && File(si!.signaturePath!).existsSync())
                Image.file(File(si.signaturePath!), width: 90, height: 40, errorBuilder: (c, e, s) => const SizedBox(width: 90, height: 20))
              else const SizedBox(width: 90, height: 20),
            const SizedBox(height: 4),
            const Text('مهر و امضای فروشنده', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Colors.black54)),
          ])),
      ])),
    ]));
  }

  // ---- مهر پیش‌فرض متنی (وقتی تصویر مهر آپلود نشده) ----
  // باگ: کاربر می‌گفت مهر ناپیدا است. حل: مهر متنی جایگزین با نام فروشگاه.
  Widget _defaultStamp(StoreInfo? si) {
    final stampName = (si?.name ?? 'قنادی').trim();
    return Container(
      width: 72, height: 72,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.danger, width: 1.5),
      ),
      child: Container(
        width: 60, height: 60,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.danger, width: 0.6),
        ),
        child: Padding(padding: const EdgeInsets.all(4),
          child: Text(stampName,
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 8, fontWeight: FontWeight.w700, color: AppColors.danger),
          ),
        ),
      ),
    );
  }

  // ---- v34.1: هر سلول داخل Directionality.rtl تا متن فارسی درست راست‌چین رندر شود
  // حتی اگر جدول داخل Directionality.ltr باشد (برای ترتیب قطعی ستون‌ها).
  Widget _th(String t) => Padding(padding: EdgeInsets.symmetric(vertical: 6, horizontal: 4), child: Directionality(textDirection: TextDirection.rtl, child: Text(t, textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: _bodyFontSize, fontWeight: FontWeight.w700, color: Colors.black87))));
  Widget _td(String t, {bool bold = false}) => Padding(padding: EdgeInsets.symmetric(vertical: 5, horizontal: 4), child: Directionality(textDirection: TextDirection.rtl, child: Text(t, textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: _bodyFontSize - 1, fontWeight: bold ? FontWeight.w600 : FontWeight.w400, color: Colors.black87))));
  // sumRow: استفاده از Expanded و maxLines:1 برای جلوگیری از شکسته‌بندی متن
  // (باگ v32: حرف 'a' ناخواسته روی کلمه «باقی‌مانده» در پیش‌نمایش ظاهر می‌شد.
  //  علت: Spacer در Row با Text کوتاه باعث می‌شد Flutter متن را با تنظیمات پیش‌فرض رندر کند
  //  و گاهی کاراکتر کنترلی به‌جای glyph فارسی نمایش داده می‌شد. Expanded با ellipsis این را رفع می‌کند.)
  Widget _sumRow(String label, String value, {Color? color}) => Padding(padding: EdgeInsets.symmetric(vertical: 2, horizontal: 8), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: _bodyFontSize, color: Colors.black54))), const SizedBox(width: 8), Text(value, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: _bodyFontSize, fontWeight: FontWeight.w600, color: color ?? Colors.black87))]));

  String _paymentLabel(String? m) => switch (m) {
    'cash' => 'نقد', 'card' => 'کارتی', 'credit' => 'نسیه', 'transfer' => 'انتقال', _ => '-',
  };

  // ---- باکس بدهی/طلب (سبک هلو) ----
  // v56: اصلاح محاسبه «مانده قبلی» برای فاکتورهای چکی (debtPaid = 0 برای چک).
  Widget _debtCreditBox(double grand, double paid) {
    final curBal = (sale!['customer_balance'] as num?)?.toDouble() ?? 0;
    final method = sale!['payment_method'] as String?;
    // v56: debtPaid = مبلغی که واقعاً از بدهی کسر شده (چک وصول‌نشده = 0)
    final debtPaid = (method == 'cheque') ? 0.0 : paid;
    final prevBal = curBal - (grand - debtPaid);
    final isDebtor = curBal > 0.5;
    final isCreditor = curBal < -0.5;
    final status = isDebtor ? 'بدهکار' : (isCreditor ? 'طلبکار' : 'تسویه');
    final statusColor = isDebtor ? AppColors.danger : (isCreditor ? AppColors.success : const Color(0xFF8B7E6A));
    // v56: برچسب پرداختی — برای چک «چک»، برای نقدی «پرداختی»
    final paidLabel = (method == 'cheque') ? 'چک:' : 'پرداختی:';
    // ---- باگ v32/v33: حرف 'a' ناخواسته روی «باقی‌مانده» و «مانده فعلی» ظاهر می‌شد ----
    // علت واقعی: Row با Spacer و Text فارسی در RTL گاهی کاراکتر کنترلی نمایش می‌دهد.
    // حل قطعی: استفاده از Row با MainAxisAlignment.spaceBetween و Expanded برای هر Text.
    Widget row(String label, String value, {Color? color}) => Padding(
      padding: EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Colors.black54))),
          const SizedBox(width: 8),
          Text(value, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: color ?? Colors.black87)),
        ],
      ),
    );
    return Container(decoration: BoxDecoration(border: Border.all(color: _accentColor, width: 1), borderRadius: BorderRadius.circular(6)),
      padding: EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // v61: یکسان‌سازی با PDF — خط جداکننده با accentColor (نه primaryColor)
        Container(padding: const EdgeInsets.only(bottom: 5), decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _accentColor.withOpacity(0.5), width: 0.8))),
          child: Text('وضعیت حساب خریدار', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: _primaryColor))),
        row('مانده قبلی:', H.money(prevBal)),
        row('جمع این فاکتور:', H.money(grand)),
        row(paidLabel, H.money(paid)),
        // v61: یکسان‌سازی با PDF — divider با accentColor
        Divider(height: 8, thickness: 0.6, color: _accentColor.withOpacity(0.5)),
        // ---- ردیف «مانده فعلی» با Expanded برای هر دو طرف (جلوگیری قطعی از حرف 'a') ----
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: Text('مانده فعلی:', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.black))),
            const SizedBox(width: 8),
            Text(H.money(curBal), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w800, color: statusColor)),
            const SizedBox(width: 6),
            Container(padding: EdgeInsets.symmetric(horizontal: 7, vertical: 2), decoration: BoxDecoration(color: statusColor, borderRadius: BorderRadius.circular(4)), child: Text(status, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white))),
          ],
        ),
      ]),
    );
  }
}
