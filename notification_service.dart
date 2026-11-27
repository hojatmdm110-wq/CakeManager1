// ============================================================
// notification_service.dart - سرویس نوتیفیکیشن سیستمی گوشی (v34)
// ============================================================
// نمایش نوتیفیکیشن سیستمی اندروید (در notification shade) برای:
//   1) موجودی کم (هنگام فروش یا ورود به انبار)
//   2) اعلان‌های جدید برنامه (مثلاً یادآوری تولید)
//   3) رویدادهای تقویم کاری (یادآوری‌ها)
//
// این کلاس با کانال بومی com.cakemanager.cakemanager/notify در MainActivity.kt ارتباط دارد.
// به ازای هر فراخوانی show()، یک نوتیفیکیشن سیستمی نمایش داده می‌شود.
// ============================================================
import 'package:flutter/services.dart';

class NotificationService {
  static const _channel = MethodChannel('com.cakemanager.cakemanager/notify');

  /// نمایش نوتیفیکیشن موجودی کم
  /// [materialName] نام ماده اولیه/محصول
  /// [stock] موجودی فعلی
  /// [minStock] حداقل موجودی
  static Future<void> notifyLowStock(String materialName, double stock, double minStock) async {
    try {
      await _channel.invokeMethod('show', {
        'title': 'موجودی کم: $materialName',
        'body': 'موجودی فعلی ${stock.toStringAsFixed(0)} است (حداقل: ${minStock.toStringAsFixed(0)}). لطفاً تأمین کنید.',
        'id': 100 + (materialName.hashCode & 0x3FF), // یک id پایدار برای هر ماده (حداکثر ۴۰۰+۱۰۰)
        'channel': 'low_stock',
      });
    } catch (_) {
      // اگر کانال بومی در دسترس نباشد (مثلاً در iOS)، بی‌صدا نادیده گرفته می‌شود.
    }
  }

  /// نمایش نوتیفیکیشن اعلان جدید برنامه
  static Future<void> notifyAppNotification(String title, String body, {int id = 200}) async {
    try {
      await _channel.invokeMethod('show', {
        'title': title,
        'body': body,
        'id': id,
        'channel': 'notification',
      });
    } catch (_) {}
  }

  /// نمایش نوتیفیکیشن رویداد تقویم کاری
  static Future<void> notifyCalendarEvent(String title, String description, {int id = 300}) async {
    try {
      await _channel.invokeMethod('show', {
        'title': 'یادآوری: $title',
        'body': description,
        'id': id,
        'channel': 'calendar',
      });
    } catch (_) {}
  }
}
