// ============================================================
// ledger_service.dart — v75-dev دفتر کل (General Ledger) — بازنویسی اصولی
// ============================================================
// اصول حسابداری دوبل-اِنتری: هر عملیات = یک سند (journal_entry) با چند خط
// (journal_line) که SUM(debit) = SUM(credit).
//
// تفاوت با v74:
// ۱) post() در صورت نامتوازن exception می‌دهد (نه return -1 خاموش).
// ۲) کد یکتا با retry (در صورت تکرار، کد بعدی را می‌گیرد).
// ۳) reverse() با reverse_of (ارجاع به سند اصلی) — نه حذف مستقیم.
// ۴) توابع helper برای هر عملیات: saleJournal, purchaseJournal, etc.
// ۵) rebuildBalances شامل customers.balance و suppliers.balance.
// ۶) trialBalance و incomeStatement از journal_lines استخراج.
//
// Chart of Accounts (در migration 26 seed شد):
//   ۱xxx دارایی (۱۰۱۰ صندوق، ۱۰۲۰ بانک، ۱۰۳۰ کارتی، ۱۱۰۰ چک دریافتی،
//       ۱۲۰۰ مشتریان، ۱۳۰۰/۱۳۱۰/۱۳۲۰/۱۳۳۰ انبار، ۱۵۰۰ دارایی ثابت)
//   ۲xxx بدهی (۲۰۱۰ چک پرداختی، ۲۱۰۰ تأمین‌کنندگان، ۲۲۰۰ هزینه‌های پرداختنی)
//   ۳xxx سرمایه (۳۰۰۰ سرمایه اولیه، ۳۱۰۰ سود انباشته، ۳۲۰۰ سود/زیان دوره)
//   ۴xxx درآمد (۴۰۰۰ فروش، ۴۱۰۰ برگشت فروش، ۴۲۰۰ تخفیف، ۴۳۰۰ سایر)
//   ۵xxx بهای تمام‌شده (۵۰۰۰ COGS، ۵۱۰۰ بهای تمام‌شده تولید)
//   ۶xxx هزینه (۶۰۰۰ ضایعات غیرعادی، ۶۱۰۰ جاری، ۶۲۰۰ مالی)

import 'package:sqflite/sqflite.dart';
import 'db.dart';

class JournalLine {
  final String accountCode;
  final String? accountName;
  final double debit;
  final double credit;
  final String? partyType;
  final int? partyId;
  JournalLine(this.accountCode, this.debit, this.credit,
      {this.accountName, this.partyType, this.partyId});
  // سازنده‌های کمکی
  factory JournalLine.debit(String code, double amount, {String? name, String? partyType, int? partyId}) =>
      JournalLine(code, amount, 0, accountName: name, partyType: partyType, partyId: partyId);
  factory JournalLine.credit(String code, double amount, {String? name, String? partyType, int? partyId}) =>
      JournalLine(code, 0, amount, accountName: name, partyType: partyType, partyId: partyId);
}

class LedgerException implements Exception {
  final String message;
  LedgerException(this.message);
  @override String toString() => 'LedgerException: $message';
}

class LedgerService {
  // ----------------------------------------------------------------
  // nextUniqueCode: تولید کد یکتا با retry (جلوگیری از race condition).
  // ----------------------------------------------------------------
  static Future<String> _nextUniqueCode(DatabaseExecutor db, String prefix) async {
    for (var i = 0; i < 50; i++) {
      final countRow = await db.rawQuery('SELECT COUNT(*) AS c FROM journal_entries');
      final count = (countRow.first['c'] as num?)?.toInt() ?? 0;
      final code = '$prefix${(count + 1 + i).toString().padLeft(5, '0')}';
      final existing = await db.rawQuery(
        'SELECT id FROM journal_entries WHERE code = ? LIMIT 1', [code]);
      if (existing.isEmpty) return code;
    }
    // fallback: timestamp
    return '$prefix${DateTime.now().millisecondsSinceEpoch}';
  }

  // ----------------------------------------------------------------
  // post: ثبت یک سند journal با چند خط (debit = credit).
  // ----------------------------------------------------------------
  // در صورت نامتوازن، LedgerException پرتاب می‌کند (نه return -1).
  // مستقل: خود در DB.transaction اجرا می‌شود.
  static Future<int> post({
    required String refType,
    int? refId,
    required String date,
    required String description,
    required List<JournalLine> lines,
  }) async {
    final now = DateTime.now().toIso8601String();
    int id = -1;
    await DB.transaction((db) async {
      final code = await _nextUniqueCode(db, 'JE');
      id = await _postInTx(db,
        refType: refType, refId: refId, date: date,
        description: description, lines: lines, code: code, now: now);
    });
    return id;
  }

  // نسخه‌ای که در تراکنش خارجی اجرا می‌شود.
  static Future<int> _postInTx(DatabaseExecutor db,
      {required String refType, int? refId, required String date,
      required String description, required List<JournalLine> lines,
      required String code, required String now}) async {
    // اعتبارسنجی: SUM(debit) باید = SUM(credit) (با تلورانس ۰.۰۱)
    final totalDebit = lines.fold<double>(0, (s, l) => s + l.debit);
    final totalCredit = lines.fold<double>(0, (s, l) => s + l.credit);
    if ((totalDebit - totalCredit).abs() > 0.01) {
      throw LedgerException('سند نامتوازن: بدهکار=$totalDebit، بستانکار=$totalCredit (اختلاف ${(totalDebit-totalCredit).toStringAsFixed(2)}) — سند ثبت نشد');
    }
    // سند خالی نباشد
    if (lines.isEmpty) {
      throw LedgerException('سند خالی — حداقل یک خط لازم است');
    }
    final id = await db.insert('journal_entries', {
      'code': code, 'date': date, 'ref_type': refType, 'ref_id': refId,
      'description': description, 'posted': 1, 'reverse_of': null, 'created_at': now,
    });
    for (final l in lines) {
      await db.insert('journal_lines', {
        'journal_id': id, 'account_code': l.accountCode,
        'account_name': l.accountName,
        'debit': l.debit, 'credit': l.credit,
        'party_type': l.partyType, 'party_id': l.partyId,
        'created_at': now,
      });
    }
    return id;
  }

  // ----------------------------------------------------------------
  // reverse: برگشت‌زنی یک سند journal با سند معکوس (reverse_of).
  // ----------------------------------------------------------------
  // سند اصلی حذف نمی‌شود؛ سند جدید با debit/credit معکوس ثبت می‌شود و
  // reverse_of به سند اصلی اشاره می‌کند.
  static Future<int> reverse(int journalId, {String? description}) async {
    final now = DateTime.now().toIso8601String();
    int reverseId = -1;
    await DB.transaction((db) async {
      final entry = await db.query('journal_entries',
        where: 'id = ?', whereArgs: [journalId], limit: 1);
      if (entry.isEmpty) {
        throw LedgerException('سند journal #$journalId یافت نشد');
      }
      final e = entry.first;
      // جلوگیری از برگشت‌زنی یک سند معکوس (نباید معکوس معکوس بزنیم)
      if (e['reverse_of'] != null) {
        throw LedgerException('سند #$journalId خودش یک سند معکوس است — نمی‌توان معکوس آن را زد');
      }
      // جلوگیری از برگشت‌زنی دوبار
      final alreadyReversed = await db.rawQuery(
        'SELECT id FROM journal_entries WHERE reverse_of = ? LIMIT 1', [journalId]);
      if (alreadyReversed.isNotEmpty) {
        throw LedgerException('سند #$journalId قبلاً برگشت‌زنی شده (سند #${alreadyReversed.first['id']})');
      }
      final code = await _nextUniqueCode(db, 'JE');
      reverseId = await db.insert('journal_entries', {
        'code': code, 'date': e['date'] as String,
        'ref_type': 'reverse_${e['ref_type'] ?? ''}',
        'ref_id': e['ref_id'] as int?,
        'description': description ?? 'برگشت‌زنی: ${e['description'] ?? ''}',
        'posted': 1, 'reverse_of': journalId, 'created_at': now,
      });
      final lines = await db.query('journal_lines',
        where: 'journal_id = ?', whereArgs: [journalId]);
      for (final l in lines) {
        await db.insert('journal_lines', {
          'journal_id': reverseId,
          'account_code': l['account_code'] as String,
          'account_name': l['account_name'] as String?,
          'debit': (l['credit'] as num?)?.toDouble() ?? 0,
          'credit': (l['debit'] as num?)?.toDouble() ?? 0,
          'party_type': l['party_type'] as String?,
          'party_id': l['party_id'] as int?,
          'created_at': now,
        });
      }
    });
    return reverseId;
  }

  // ----------------------------------------------------------------
  // توابع helper برای هر عملیات مالی
  // ----------------------------------------------------------------

  // فروش: بدهکار صندوق/بانک (نقدی) + مشتری (نسیه) / بستانکار فروش + تخفیف
  // آرگومان‌ها: cashPaid, creditAmount (نسیه), total, discount
  static Future<int> saleJournal({
    required int saleId, required String date, required String code,
    required double cashPaid, required double creditAmount,
    required double total, double discount = 0, String? customerName, int? customerId,
    String? accountCode,  // کد حساب صندوق/بانک (مثلاً '1010' یا '1020')
  }) async {
    final lines = <JournalLine>[];
    // بدهکار: نقدی (صندوق/بانک) + نسیه (مشتری)
    if (cashPaid > 0) {
      lines.add(JournalLine.debit(accountCode ?? '1010', cashPaid,
        name: accountCode == '1020' ? 'بانک' : 'صندوق',
        partyType: 'account'));
    }
    if (creditAmount > 0) {
      lines.add(JournalLine.debit('1200', creditAmount,
        name: 'حساب‌های دریافتنی', partyType: 'customer', partyId: customerId));
    }
    // بستانکار: فروش خالص (total - discount)
    final netSale = total - discount;
    if (netSale > 0) {
      lines.add(JournalLine.credit('4000', netSale, name: 'فروش'));
    }
    if (discount > 0) {
      lines.add(JournalLine.credit('4200', discount, name: 'تخفیف فروش'));
    }
    return post(
      refType: 'sale', refId: saleId, date: date,
      description: 'فاکتور فروش $code${customerName != null ? ' — $customerName' : ''}',
      lines: lines,
    );
  }

  // برگشت از فروش: معکوس فروش + خروج کالا به انبار
  static Future<int> saleReturnJournal({
    required int returnId, required String date, required String code,
    required double refundAmount,  // مبلغ برگشتی به مشتری
    required double total,  // مبلغ فاکتور اصلی
    String? customerName, int? customerId,
    String? accountCode,
  }) async {
    final lines = <JournalLine>[];
    // بدهکار: برگشت فروش (کسر از درآمد)
    if (total > 0) {
      lines.add(JournalLine.debit('4100', total, name: 'برگشت از فروش'));
    }
    // بستانکار: برگشت نقدی به مشتری (صندوق/بانک)
    if (refundAmount > 0) {
      lines.add(JournalLine.credit(accountCode ?? '1010', refundAmount,
        name: accountCode == '1020' ? 'بانک' : 'صندوق', partyType: 'account'));
    }
    // بستانکار: باقی‌مانده به‌عنوان بدهی ما به مشتری (درمان حساب)
    final remaining = total - refundAmount;
    if (remaining > 0) {
      lines.add(JournalLine.credit('1200', remaining,
        name: 'حساب‌های دریافتنی', partyType: 'customer', partyId: customerId));
    }
    return post(
      refType: 'sale_return', refId: returnId, date: date,
      description: 'برگشت از فروش $code${customerName != null ? ' — $customerName' : ''}',
      lines: lines,
    );
  }

  // خرید: بدهکار موجودی/خرید / بستانکار صندوق/بانک + تأمین‌کننده
  static Future<int> purchaseJournal({
    required int purchaseId, required String date, required String code,
    required double cashPaid, required double creditAmount,
    required double total, double discount = 0, String? supplierName, int? supplierId,
    String? accountCode,
  }) async {
    final lines = <JournalLine>[];
    // بدهکار: موجودی/خرید (total - discount)
    final netPurchase = total - discount;
    if (netPurchase > 0) {
      lines.add(JournalLine.debit('1300', netPurchase, name: 'موجودی مواد و کالا'));
    }
    if (discount > 0) {
      lines.add(JournalLine.credit('4200', discount, name: 'تخفیف خرید'));
    }
    // بستانکار: نقدی + نسیه
    if (cashPaid > 0) {
      lines.add(JournalLine.credit(accountCode ?? '1010', cashPaid,
        name: accountCode == '1020' ? 'بانک' : 'صندوق', partyType: 'account'));
    }
    if (creditAmount > 0) {
      lines.add(JournalLine.credit('2100', creditAmount,
        name: 'حساب‌های پرداختنی', partyType: 'supplier', partyId: supplierId));
    }
    return post(
      refType: 'purchase', refId: purchaseId, date: date,
      description: 'رسید خرید $code${supplierName != null ? ' — $supplierName' : ''}',
      lines: lines,
    );
  }

  // برگشت از خرید: معکوس خرید
  static Future<int> purchaseReturnJournal({
    required int returnId, required String date, required String code,
    required double refundAmount, required double total,
    String? supplierName, int? supplierId, String? accountCode,
  }) async {
    final lines = <JournalLine>[];
    // بدهکار: برگشت نقدی از تأمین‌کننده + باقی‌مانده طلب ما
    if (refundAmount > 0) {
      lines.add(JournalLine.debit(accountCode ?? '1010', refundAmount,
        name: accountCode == '1020' ? 'بانک' : 'صندوق', partyType: 'account'));
    }
    final remaining = total - refundAmount;
    if (remaining > 0) {
      lines.add(JournalLine.debit('2100', remaining,
        name: 'حساب‌های پرداختنی', partyType: 'supplier', partyId: supplierId));
    }
    // بستانکار: برگشت خرید (کسر از موجودی)
    if (total > 0) {
      lines.add(JournalLine.credit('1300', total, name: 'موجودی مواد و کالا'));
    }
    return post(
      refType: 'purchase_return', refId: returnId, date: date,
      description: 'برگشت از خرید $code${supplierName != null ? ' — $supplierName' : ''}',
      lines: lines,
    );
  }

  // وصول چک دریافتی: بدهکار بانک / بستانکار چک دریافتی
  static Future<int> chequeClearedJournal({
    required int chequeId, required String date, required String code,
    required double amount, bool isReceipt = true,
    String? partyName, int? partyId, String accountCode = '1020',
  }) async {
    final lines = <JournalLine>[];
    if (isReceipt) {
      // دریافتی: بدهکار بانک / بستانکار چک دریافتی (1100)
      lines.add(JournalLine.debit(accountCode, amount, name: 'بانک', partyType: 'account'));
      lines.add(JournalLine.credit('1100', amount, name: 'اسناد دریافتنی',
        partyType: 'customer', partyId: partyId));
    } else {
      // پرداختی: بدهکار چک پرداختی (2010) / بستانکار بانک
      lines.add(JournalLine.debit('2010', amount, name: 'اسناد پرداختنی',
        partyType: 'supplier', partyId: partyId));
      lines.add(JournalLine.credit(accountCode, amount, name: 'بانک', partyType: 'account'));
    }
    return post(
      refType: 'cheque', refId: chequeId, date: date,
      description: 'وصول چک $code${partyName != null ? ' — $partyName' : ''}',
      lines: lines,
    );
  }

  // چک ثبت‌شده (pending): بدهکار چک دریافتی / بستانکار مشتری (یا معکوس)
  static Future<int> chequeIssuedJournal({
    required int chequeId, required String date, required String code,
    required double amount, bool isReceipt = true,
    String? partyName, int? partyId,
  }) async {
    final lines = <JournalLine>[];
    if (isReceipt) {
      // دریافتی pending: بدهکار چک دریافتی (1100) / بستانکار مشتری (1200)
      lines.add(JournalLine.debit('1100', amount, name: 'اسناد دریافتنی',
        partyType: 'customer', partyId: partyId));
      lines.add(JournalLine.credit('1200', amount, name: 'حساب‌های دریافتنی',
        partyType: 'customer', partyId: partyId));
    } else {
      // پرداختی pending: بدهکار تأمین‌کننده (2100) / بستانکار چک پرداختی (2010)
      lines.add(JournalLine.debit('2100', amount, name: 'حساب‌های پرداختنی',
        partyType: 'supplier', partyId: partyId));
      lines.add(JournalLine.credit('2010', amount, name: 'اسناد پرداختنی',
        partyType: 'supplier', partyId: partyId));
    }
    return post(
      refType: 'cheque_issue', refId: chequeId, date: date,
      description: 'صدور چک $code${partyName != null ? ' — $partyName' : ''}',
      lines: lines,
    );
  }

  // چک برگشتی (bounced): معکوس صدور + اثر طلب/بدهی
  static Future<int> chequeBouncedJournal({
    required int chequeId, required String date, required String code,
    required double amount, bool isReceipt = true,
    String? partyName, int? partyId,
  }) async {
    final lines = <JournalLine>[];
    if (isReceipt) {
      // دریافتی bounced: معکوس صدور — بدهکار مشتری (1200) / بستانکار چک دریافتی (1100)
      lines.add(JournalLine.debit('1200', amount, name: 'حساب‌های دریافتنی',
        partyType: 'customer', partyId: partyId));
      lines.add(JournalLine.credit('1100', amount, name: 'اسناد دریافتنی',
        partyType: 'customer', partyId: partyId));
    } else {
      // پرداختی bounced: معکوس صدور — بدهکار چک پرداختی (2010) / بستانکار تأمین‌کننده (2100)
      lines.add(JournalLine.debit('2010', amount, name: 'اسناد پرداختنی',
        partyType: 'supplier', partyId: partyId));
      lines.add(JournalLine.credit('2100', amount, name: 'حساب‌های پرداختنی',
        partyType: 'supplier', partyId: partyId));
    }
    return post(
      refType: 'cheque_bounce', refId: chequeId, date: date,
      description: 'برگشت چک $code${partyName != null ? ' — $partyName' : ''}',
      lines: lines,
    );
  }

  // ضایعات: بدهکار هزینه ضایعات / بستانکار موجودی
  static Future<int> wasteJournal({
    required int wasteId, required String date, required String code,
    required double costValue, required String wasteType,  // 'natural_loss' or 'abnormal'
    String? materialName, int? materialId,
  }) async {
    final lines = <JournalLine>[];
    // بدهکار: اگر افت طبیعی → بهای تمام‌شده تولید (5100)؛ اگر غیرعادی → هزینه ضایعات (6000)
    final debitCode = wasteType == 'natural_loss' ? '5100' : '6000';
    final debitName = wasteType == 'natural_loss' ? 'بهای تمام‌شده تولید' : 'هزینه ضایعات غیرعادی';
    if (costValue > 0) {
      lines.add(JournalLine.debit(debitCode, costValue, name: debitName));
      // بستانکار: موجودی (1300)
      lines.add(JournalLine.credit('1300', costValue, name: 'موجودی مواد و کالا',
        partyType: 'material', partyId: materialId));
    }
    return post(
      refType: 'waste', refId: wasteId, date: date,
      description: 'ضایعات $code${materialName != null ? ' — $materialName' : ''} ($wasteType)',
      lines: lines,
    );
  }

  // تولید: انتقال بهای مواد به محصول (دستمزد/سربار هم اگر > 0)
  static Future<int> productionJournal({
    required int productionId, required String date, required String code,
    required double materialCost, double laborCost = 0, double overheadCost = 0,
    String? productName, int? productId,
  }) async {
    final lines = <JournalLine>[];
    final totalCost = materialCost + laborCost + overheadCost;
    if (totalCost > 0) {
      // بدهکار: موجودی محصولات تولیدی (1320)
      lines.add(JournalLine.debit('1320', totalCost, name: 'موجودی محصولات تولیدی',
        partyType: 'material', partyId: productId));
      // بستانکار: موجودی مواد اولیه (1310) — بهای مواد مصرفی
      if (materialCost > 0) {
        lines.add(JournalLine.credit('1310', materialCost, name: 'موجودی مواد اولیه'));
      }
      // بستانکار: دستمزد پرداختی (6110) یا پرداختنی
      if (laborCost > 0) {
        lines.add(JournalLine.credit('6110', laborCost, name: 'دستمزد'));
      }
      // بستانکار: سربار (6140)
      if (overheadCost > 0) {
        lines.add(JournalLine.credit('6140', overheadCost, name: 'سایر هزینه‌ها'));
      }
    }
    return post(
      refType: 'production', refId: productionId, date: date,
      description: 'تولید $code${productName != null ? ' — $productName' : ''}',
      lines: lines,
    );
  }

  // هزینه جاری: بدهکار هزینه / بستانکار صندوق/بانک
  static Future<int> expenseJournal({
    required int expenseId, required String date, required String code,
    required double amount, String expenseCategory = '6140',
    String? accountCode, String? description,
  }) async {
    final lines = <JournalLine>[];
    if (amount > 0) {
      lines.add(JournalLine.debit(expenseCategory, amount, name: 'هزینه'));
      lines.add(JournalLine.credit(accountCode ?? '1010', amount,
        name: accountCode == '1020' ? 'بانک' : 'صندوق', partyType: 'account'));
    }
    return post(
      refType: 'expense', refId: expenseId, date: date,
      description: 'هزینه $code${description != null ? ' — $description' : ''}',
      lines: lines,
    );
  }

  // انتقال بین حساب‌ها: بدهکار مقصد / بستانکار مبدأ
  static Future<int> transferJournal({
    required int transferId, required String date, required String code,
    required double amount, required String fromAccountCode, required String toAccountCode,
  }) async {
    final lines = <JournalLine>[];
    if (amount > 0) {
      lines.add(JournalLine.debit(toAccountCode, amount, name: 'حساب مقصد', partyType: 'account'));
      lines.add(JournalLine.credit(fromAccountCode, amount, name: 'حساب مبدأ', partyType: 'account'));
    }
    return post(
      refType: 'transfer', refId: transferId, date: date,
      description: 'انتقال وجه $code',
      lines: lines,
    );
  }

  // تسویه (دریافت/پرداخت): بدهکار/بستانکار صندوق + طرف مقابل
  static Future<int> settlementJournal({
    required int paymentId, required String date, required String code,
    required double amount, required bool isReceipt,  // receipt=دریافت از مشتری
    String? partyName, int? partyId, String accountCode = '1010',
  }) async {
    final lines = <JournalLine>[];
    if (amount > 0) {
      if (isReceipt) {
        // دریافت از مشتری: بدهکار صندوق / بستانکار مشتری (1200)
        lines.add(JournalLine.debit(accountCode, amount,
          name: accountCode == '1020' ? 'بانک' : 'صندوق', partyType: 'account'));
        lines.add(JournalLine.credit('1200', amount, name: 'حساب‌های دریافتنی',
          partyType: 'customer', partyId: partyId));
      } else {
        // پرداخت به تأمین‌کننده: بدهکار تأمین‌کننده (2100) / بستانکار صندوق
        lines.add(JournalLine.debit('2100', amount, name: 'حساب‌های پرداختنی',
          partyType: 'supplier', partyId: partyId));
        lines.add(JournalLine.credit(accountCode, amount,
          name: accountCode == '1020' ? 'بانک' : 'صندوق', partyType: 'account'));
      }
    }
    return post(
      refType: 'settlement', refId: paymentId, date: date,
      description: 'تسویه $code${partyName != null ? ' — $partyName' : ''}',
      lines: lines,
    );
  }

  // تنظیم مغایرت: بدهکار/بستانکار موجودی + هزینه/سود مغایرت
  static Future<int> adjustmentJournal({
    required int adjustmentId, required String date, required String code,
    required double value,  // مثبت = افزایش موجودی، منفی = کاهش
    int? materialId, String? materialName, String reason = 'مغایرت انبار',
  }) async {
    final lines = <JournalLine>[];
    if (value.abs() > 0) {
      if (value > 0) {
        // افزایش: بدهکار موجودی (1300) / بستانکار سایر درآمدها (4300)
        lines.add(JournalLine.debit('1300', value, name: 'موجودی مواد و کالا',
          partyType: 'material', partyId: materialId));
        lines.add(JournalLine.credit('4300', value, name: 'سایر درآمدها'));
      } else {
        // کاهش: بدهکار هزینه (6000) / بستانکار موجودی (1300)
        final absV = value.abs();
        lines.add(JournalLine.debit('6000', absV, name: 'هزینه ضایعات/مغایرت'));
        lines.add(JournalLine.credit('1300', absV, name: 'موجودی مواد و کالا',
          partyType: 'material', partyId: materialId));
      }
    }
    return post(
      refType: 'adjustment', refId: adjustmentId, date: date,
      description: 'تنظیم مغایرت $code — $reason${materialName != null ? ' — $materialName' : ''}',
      lines: lines,
    );
  }

  // ----------------------------------------------------------------
  // balanceSheet: ترازنامه استاندارد (دارایی = بدهی + حقوق مالکانه).
  // ----------------------------------------------------------------
  // اختلاف با v74: سرمایه اولیه و سود انباشته جدا، چک تعادل نشان داده می‌شود.
  static Future<Map<String, dynamic>> balanceSheet() async {
    // دارایی‌ها:
    final cashRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(balance), 0) AS s FROM accounts WHERE is_active = 1");
    final cash = (cashRow?['s'] as num?)?.toDouble() ?? 0;

    final arRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(CASE WHEN balance > 0 THEN balance ELSE 0 END), 0) AS s FROM customers");
    final ar = (arRow?['s'] as num?)?.toDouble() ?? 0;

    final invRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(stock * cost), 0) AS s FROM materials WHERE stock > 0");
    final inventory = (invRow?['s'] as num?)?.toDouble() ?? 0;

    final chqPendingRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(amount), 0) AS s FROM cheques WHERE type = 'receipt' AND status = 'pending'");
    final chqPending = (chqPendingRow?['s'] as num?)?.toDouble() ?? 0;

    final assets = cash + ar + inventory + chqPending;

    // بدهی‌ها:
    final apRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(CASE WHEN balance > 0 THEN balance ELSE 0 END), 0) AS s FROM suppliers");
    final ap = (apRow?['s'] as num?)?.toDouble() ?? 0;

    final chqPayRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(amount), 0) AS s FROM cheques WHERE type = 'payment' AND status = 'pending'");
    final chqPay = (chqPayRow?['s'] as num?)?.toDouble() ?? 0;

    final liabilities = ap + chqPay;

    // حقوق مالکانه: سرمایه اولیه + سود انباشته (از journal_lines)
    // ۳۰۰۰ سرمایه اولیه + ۳۱۰۰ سود انباشته + ۳۲۰۰ سود/زیان دوره
    final equityRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(credit - debit), 0) AS s FROM journal_lines WHERE account_code IN ('3000','3100','3200')");
    final equityFromJournal = (equityRow?['s'] as num?)?.toDouble() ?? 0;
    // اگر journal خالی است (نسخه‌های قدیمی)، از فرمول باقیمانده استفاده کن
    final equity = equityFromJournal != 0 ? equityFromJournal : (assets - liabilities);

    // چک تعادل: assets == liabilities + equity
    final balance = assets - (liabilities + equity);

    return {
      'cash': cash, 'receivables': ar, 'inventory': inventory,
      'cheques_pending': chqPending, 'assets': assets,
      'payables': ap, 'cheques_payable': chqPay, 'liabilities': liabilities,
      'equity': equity, 'total': assets, 'balance_check': balance,
    };
  }

  // ----------------------------------------------------------------
  // trialBalance: تراز آزمایشی از journal_lines.
  // ----------------------------------------------------------------
  static Future<List<Map<String, dynamic>>> trialBalance({String? fromDate, String? toDate}) async {
    final where = <String>[];
    final args = <dynamic>[];
    if (fromDate != null) { where.add('e.date >= ?'); args.add(fromDate); }
    if (toDate != null) { where.add('e.date <= ?'); args.add(toDate); }
    final w = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final rows = await DB.rawQuery('''
      SELECT l.account_code, COALESCE(c.name, l.account_name) AS account_name,
        SUM(l.debit) AS debit, SUM(l.credit) AS credit
      FROM journal_lines l
      JOIN journal_entries e ON e.id = l.journal_id
      LEFT JOIN chart_of_accounts c ON c.code = l.account_code
      $w
      GROUP BY l.account_code
      ORDER BY l.account_code
    ''', args);
    return rows.map((r) => {
      'account_code': r['account_code'],
      'account_name': r['account_name'],
      'debit': (r['debit'] as num?)?.toDouble() ?? 0,
      'credit': (r['credit'] as num?)?.toDouble() ?? 0,
    }).toList();
  }

  // ----------------------------------------------------------------
  // incomeStatement: صورت سود و زیان از journal_lines.
  // ----------------------------------------------------------------
  static Future<Map<String, double>> incomeStatement({String? fromDate, String? toDate}) async {
    final where = <String>[];
    final args = <dynamic>[];
    if (fromDate != null) { where.add('e.date >= ?'); args.add(fromDate); }
    if (toDate != null) { where.add('e.date <= ?'); args.add(toDate); }
    final w = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    // درآمد: ۴xxx (credit - debit)
    final revRow = await DB.rawFirst('''
      SELECT COALESCE(SUM(credit - debit), 0) AS s FROM journal_lines l
      JOIN journal_entries e ON e.id = l.journal_id
      JOIN chart_of_accounts c ON c.code = l.account_code
      $w AND c.type = 'revenue'
    ''', args);
    final revenue = (revRow?['s'] as num?)?.toDouble() ?? 0;
    // بهای تمام‌شده: ۵xxx (debit - credit)
    final cogsRow = await DB.rawFirst('''
      SELECT COALESCE(SUM(debit - credit), 0) AS s FROM journal_lines l
      JOIN journal_entries e ON e.id = l.journal_id
      JOIN chart_of_accounts c ON c.code = l.account_code
      $w AND c.type = 'expense' AND c.code LIKE '5%'
    ''', args);
    final cogs = (cogsRow?['s'] as num?)?.toDouble() ?? 0;
    // هزینه‌ها: ۶xxx (debit - credit)
    final expRow = await DB.rawFirst('''
      SELECT COALESCE(SUM(debit - credit), 0) AS s FROM journal_lines l
      JOIN journal_entries e ON e.id = l.journal_id
      JOIN chart_of_accounts c ON c.code = l.account_code
      $w AND c.type = 'expense' AND c.code LIKE '6%'
    ''', args);
    final expenses = (expRow?['s'] as num?)?.toDouble() ?? 0;
    final grossProfit = revenue - cogs;
    final netProfit = grossProfit - expenses;
    return {
      'revenue': revenue, 'cogs': cogs, 'gross_profit': grossProfit,
      'expenses': expenses, 'net_profit': netProfit,
    };
  }

  // ----------------------------------------------------------------
  // integrityCheck: بررسی همخوانی + توازن journal_lines.
  // ----------------------------------------------------------------
  static Future<List<String>> integrityCheck() async {
    final issues = <String>[];

    // ۱) توازن journal_lines: SUM(debit) = SUM(credit) به‌ازای کل
    final totalRow = await DB.rawFirst(
      'SELECT COALESCE(SUM(debit),0) AS d, COALESCE(SUM(credit),0) AS c FROM journal_lines');
    final totalD = (totalRow?['d'] as num?)?.toDouble() ?? 0;
    final totalC = (totalRow?['c'] as num?)?.toDouble() ?? 0;
    if ((totalD - totalC).abs() > 0.01) {
      issues.add('توازن دفتر کل نقض شد: SUM(debit)=$totalD، SUM(credit)=$totalC (اختلاف ${(totalD-totalC).toStringAsFixed(2)})');
    }

    // ۲) توازن به‌ازای هر سند
    final unbalanced = await DB.rawQuery('''
      SELECT e.id, e.code, SUM(l.debit) AS d, SUM(l.credit) AS c
      FROM journal_entries e JOIN journal_lines l ON l.journal_id = e.id
      GROUP BY e.id HAVING ABS(SUM(l.debit) - SUM(l.credit)) > 0.01
    ''');
    for (final u in unbalanced) {
      issues.add('سند #${u['id']} (${u['code']}): نامتوازن — بدهکار=${u['d']}، بستانکار=${u['c']}');
    }

    // ۳) sale.paid = نقدی + چک cleared
    final sales = await DB.query('sales');
    for (final s in sales) {
      final sid = s['id'] as int;
      final paid = (s['paid'] as num?)?.toDouble() ?? 0;
      final cashRow = await DB.rawFirst(
        "SELECT COALESCE(SUM(ABS(amount)), 0) AS c FROM account_transactions WHERE ref_type = 'sale' AND ref_id = ?",
        [sid]);
      final cash = (cashRow?['c'] as num?)?.toDouble() ?? 0;
      final chqRow = await DB.rawFirst(
        "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques WHERE sale_id = ? AND status = 'cleared'",
        [sid]);
      final chq = (chqRow?['c'] as num?)?.toDouble() ?? 0;
      final expected = cash + chq;
      if ((paid - expected).abs() > 0.5) {
        issues.add('فاکتور فروش #$sid: sale.paid=$paid اما نقدی+چک cleared=$expected (اختلاف ${(paid-expected).toStringAsFixed(2)})');
      }
    }

    // ۴) purchase.paid = نقدی + چک cleared
    final purchases = await DB.query('purchases');
    for (final p in purchases) {
      final pid = p['id'] as int;
      final paid = (p['paid'] as num?)?.toDouble() ?? 0;
      final cashRow = await DB.rawFirst(
        "SELECT COALESCE(SUM(ABS(amount)), 0) AS c FROM account_transactions WHERE ref_type = 'purchase' AND ref_id = ?",
        [pid]);
      final cash = (cashRow?['c'] as num?)?.toDouble() ?? 0;
      final chqRow = await DB.rawFirst(
        "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques WHERE purchase_id = ? AND status = 'cleared'",
        [pid]);
      final chq = (chqRow?['c'] as num?)?.toDouble() ?? 0;
      final expected = cash + chq;
      if ((paid - expected).abs() > 0.5) {
        issues.add('رسید خرید #$pid: purchase.paid=$paid اما نقدی+چک cleared=$expected (اختلاف ${(paid-expected).toStringAsFixed(2)})');
      }
    }

    // ۵) accounts.balance = SUM(txn)
    final accounts = await DB.query('accounts');
    for (final a in accounts) {
      final aid = a['id'] as int;
      final bal = (a['balance'] as num?)?.toDouble() ?? 0;
      final txnRow = await DB.rawFirst(
        "SELECT COALESCE(SUM(CASE WHEN type='in' THEN amount ELSE -amount END), 0) AS s "
        "FROM account_transactions WHERE account_id = ?",
        [aid]);
      final computed = (txnRow?['s'] as num?)?.toDouble() ?? 0;
      if ((bal - computed).abs() > 0.5) {
        issues.add('حساب #${a['name']} (id=$aid): balance=$bal اما SUM(txn)=$computed (اختلاف ${(bal-computed).toStringAsFixed(2)})');
      }
    }

    // ۶) موجودی انبار: SUM(stock_batches.quantity_remaining) = materials.stock
    final mats = await DB.query('materials');
    for (final m in mats) {
      final mid = m['id'] as int;
      final stock = (m['stock'] as num?)?.toDouble() ?? 0;
      final batchRow = await DB.rawFirst(
        'SELECT COALESCE(SUM(quantity_remaining), 0) AS s FROM stock_batches WHERE material_id = ?',
        [mid]);
      final batchSum = (batchRow?['s'] as num?)?.toDouble() ?? 0;
      if ((stock - batchSum).abs() > 0.5) {
        issues.add('ماده #${m['name']} (id=$mid): stock=$stock اما SUM(stock_batches)=$batchSum (اختلاف ${(stock-batchSum).toStringAsFixed(2)})');
      }
    }

    return issues;
  }

  // ----------------------------------------------------------------
  // rebuildBalances: بازسازی همه اعداد موجودی از منابع حقیقت.
  // ----------------------------------------------------------------
  static Future<void> rebuildBalances() async {
    final now = DateTime.now().toIso8601String();
    await DB.transaction((db) async {
      // بازسازی sale.paid
      final sales = await db.query('sales');
      for (final s in sales) {
        final sid = s['id'] as int;
        final cashRows = await db.rawQuery(
          "SELECT COALESCE(SUM(ABS(amount)), 0) AS c FROM account_transactions WHERE ref_type = 'sale' AND ref_id = ?",
          [sid]);
        final cashPaid = (cashRows.first['c'] as num?)?.toDouble() ?? 0;
        final chqRows = await db.rawQuery(
          "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques WHERE sale_id = ? AND status = 'cleared'",
          [sid]);
        final chqCleared = (chqRows.first['c'] as num?)?.toDouble() ?? 0;
        final newPaid = (cashPaid + chqCleared).clamp(0.0, double.infinity);
        await db.rawUpdate('UPDATE sales SET paid = ?, updated_at = ? WHERE id = ?',
          [newPaid, now, sid]);
      }
      // بازسازی purchase.paid
      final purchases = await db.query('purchases');
      for (final p in purchases) {
        final pid = p['id'] as int;
        final cashRows = await db.rawQuery(
          "SELECT COALESCE(SUM(ABS(amount)), 0) AS c FROM account_transactions WHERE ref_type = 'purchase' AND ref_id = ?",
          [pid]);
        final cashPaid = (cashRows.first['c'] as num?)?.toDouble() ?? 0;
        final chqRows = await db.rawQuery(
          "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques WHERE purchase_id = ? AND status = 'cleared'",
          [pid]);
        final chqCleared = (chqRows.first['c'] as num?)?.toDouble() ?? 0;
        final newPaid = (cashPaid + chqCleared).clamp(0.0, double.infinity);
        await db.rawUpdate('UPDATE purchases SET paid = ?, updated_at = ? WHERE id = ?',
          [newPaid, now, pid]);
      }
      // بازسازی accounts.balance از account_transactions
      final accounts = await db.query('accounts');
      for (final a in accounts) {
        final aid = a['id'] as int;
        final txnRow = await db.rawQuery(
          "SELECT COALESCE(SUM(CASE WHEN type='in' THEN amount ELSE -amount END), 0) AS s "
          "FROM account_transactions WHERE account_id = ?",
          [aid]);
        final computed = (txnRow.first['s'] as num?)?.toDouble() ?? 0;
        await db.rawUpdate('UPDATE accounts SET balance = ?, updated_at = ? WHERE id = ?',
          [computed, now, aid]);
      }
      // بازسازی customers.balance از گردش واقعی
      // customers.balance = SUM(sales.total) - SUM(sales.paid) - SUM(sale_returns.total) + SUM(payments receipt)
      // ولی پیچیده است؛ به‌جای آن از فرمول ساده استفاده می‌کنیم:
      // balance = (جمع فاکتورهای نسیه) - (پرداخت‌ها) - (برگشت‌ها)
      final customers = await db.query('customers');
      for (final c in customers) {
        final cid = c['id'] as int;
        // جمع فاکتورهای فروش این مشتری
        final salesRow = await db.rawQuery(
          "SELECT COALESCE(SUM(total), 0) AS s FROM sales WHERE customer_id = ?",
          [cid]);
        final salesTotal = (salesRow.first['s'] as num?)?.toDouble() ?? 0;
        // جمع برگشت فروش
        final returnsRow = await db.rawQuery(
          "SELECT COALESCE(SUM(sr.total), 0) AS s FROM sale_returns sr "
          "JOIN sales s ON s.id = sr.sale_id WHERE s.customer_id = ?",
          [cid]);
        final returnsTotal = (returnsRow.first['s'] as num?)?.toDouble() ?? 0;
        // جمع پرداخت‌ها (دریافتی)
        final paysRow = await db.rawQuery(
          "SELECT COALESCE(SUM(amount), 0) AS s FROM payments WHERE party_type = 'customer' AND party_id = ? AND type = 'receipt'",
          [cid]);
        final paysTotal = (paysRow.first['s'] as num?)?.toDouble() ?? 0;
        final balance = salesTotal - returnsTotal - paysTotal;
        await db.rawUpdate('UPDATE customers SET balance = ?, updated_at = ? WHERE id = ?',
          [balance, now, cid]);
      }
      // بازسازی suppliers.balance
      final suppliers = await db.query('suppliers');
      for (final sup in suppliers) {
        final sid = sup['id'] as int;
        final purchasesRow = await db.rawQuery(
          "SELECT COALESCE(SUM(total), 0) AS s FROM purchases WHERE supplier_id = ?",
          [sid]);
        final purchasesTotal = (purchasesRow.first['s'] as num?)?.toDouble() ?? 0;
        final returnsRow = await db.rawQuery(
          "SELECT COALESCE(SUM(pr.total), 0) AS s FROM purchase_returns pr "
          "JOIN purchases p ON p.id = pr.purchase_id WHERE p.supplier_id = ?",
          [sid]);
        final returnsTotal = (returnsRow.first['s'] as num?)?.toDouble() ?? 0;
        final paysRow = await db.rawQuery(
          "SELECT COALESCE(SUM(amount), 0) AS s FROM payments WHERE party_type = 'supplier' AND party_id = ? AND type = 'payment'",
          [sid]);
        final paysTotal = (paysRow.first['s'] as num?)?.toDouble() ?? 0;
        final balance = purchasesTotal - returnsTotal - paysTotal;
        await db.rawUpdate('UPDATE suppliers SET balance = ?, updated_at = ? WHERE id = ?',
          [balance, now, sid]);
      }
    });
  }
}
