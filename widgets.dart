// ============================================================
// widgets.dart - ویجت‌های مشترک (نسخه ۳)
// ============================================================
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui' show ImageFilter;
import 'package:shamsi_date/shamsi_date.dart';
import '../core/constants.dart';
import '../core/db.dart';
import '../core/helpers.dart';
import '../core/theme.dart';

// ---- کارت آمار داشبورد ----
class StatCard extends StatelessWidget {
  final String title; final String value; final IconData icon; final Color color;
  final String? subtitle; final VoidCallback? onTap;
  const StatCard({super.key, required this.title, required this.value, required this.icon, required this.color, this.subtitle, this.onTap});
  @override Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF2A211A) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withOpacity(0.18), width: 1),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(isDark ? 0.25 : 0.05), blurRadius: 8, offset: const Offset(0, 2))],
          ),
          child: Row(children: [
            Container(width: 3.5, height: 34, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 9),
            Container(width: 30, height: 30, alignment: Alignment.center, decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(8)), child: Icon(icon, size: 17, color: color)),
            const SizedBox(width: 9),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 17, fontWeight: FontWeight.w800, color: color, height: 1.1)),
              const SizedBox(height: 2),
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: isDark ? const Color(0xFFBDB0A0) : const Color(0xFF7A6B58))),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 9.5, fontWeight: FontWeight.w600, color: color.withOpacity(0.85))),
              ],
            ])),
            if (onTap != null) Padding(padding: const EdgeInsets.only(right: 2), child: Icon(Icons.chevron_left_rounded, color: color.withOpacity(0.35), size: 18)),
          ]),
        ),
      ),
    );
  }
}

// ---- دکمه مربعی سفید با آیکون بزرگ (گرید دسترسی داشبورد) ----
class ModuleTile extends StatelessWidget {
  final String title; final IconData icon; final Color color;
  final String? badge; final VoidCallback onTap;
  // ---- v36: حالت compact برای آیکون‌های دسترسی سریع (بدون کادر سفید و فونت ریزتر) ----
  final bool compact;
  // ---- v46: حالت square — کارت‌های مربعی با گوشه‌های کم‌گرد و فاصله کمتر (دسترسی به بخش‌ها) ----
  final bool square;
  // ---- v46: حالت add — کارت افزودن بخش با علامت + (دسترسی به بخش‌ها) ----
  final bool isAdd;
  const ModuleTile({super.key, required this.title, required this.icon, required this.color, this.badge, required this.onTap, this.compact = false, this.square = false, this.isAdd = false});
  @override Widget build(BuildContext context) {
    if (compact) {
      // ---- حالت compact: فقط دایره رنگی با آیکون + متن زیرش، بدون کادر سفید ----
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 20, color: color),
              ),
              const SizedBox(height: 4),
              Text(title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, fontWeight: FontWeight.w600, color: Theme.of(context).textTheme.bodyMedium?.color)),
            ]),
          ),
        ),
      );
    }
    // ---- v46: حالت add — کارت افزودن بخش با علامت + و خط‌چین ----
    if (isAdd) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            decoration: BoxDecoration(
              color: color.withOpacity(0.04),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: color.withOpacity(0.45), width: 1.2, strokeAlign: BorderSide.strokeAlignOutside),
            ),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(Icons.add_rounded, size: 24, color: color),
              ),
              const SizedBox(height: 6),
              Text(title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: color)),
            ]),
          ),
        ),
      );
    }
    // ---- v46: حالت square — کارت مربعی با گوشه‌های کم‌گرد و فاصله کمتر ----
    final double radius = square ? 6 : AppSizes.radius;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).cardTheme.color ?? Colors.white,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: color.withOpacity(0.25), width: 1.2),
            boxShadow: square ? null : [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))],
          ),
          // v46: padding کمتر در حالت square
          padding: EdgeInsets.symmetric(vertical: square ? 6 : 8, horizontal: 4),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Stack(alignment: Alignment.topLeft, children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(square ? 6 : AppSizes.radius),
                ),
                child: Icon(icon, size: 24, color: color),
              ),
              if (badge != null)
                Positioned(top: -2, left: -2, child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 1.5)),
                  child: Text(badge!, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white)),
                )),
            ]),
            const SizedBox(height: 6),
            Text(title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: Theme.of(context).textTheme.bodyMedium?.color)),
          ]),
        ),
      ),
    );
  }
}

// ---- کارت ساده با عنوان و آیکون ----
class ModuleHeader extends StatelessWidget {
  final String title; final IconData icon; final Color color; final String? count;
  const ModuleHeader({super.key, required this.title, required this.icon, required this.color, this.count});
  @override Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(gradient: LinearGradient(colors: [color, color.withOpacity(0.85)]), borderRadius: BorderRadius.circular(AppSizes.radius)),
      child: Row(children: [
        Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(10)), child: Icon(icon, color: Colors.white, size: 22)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
          if (count != null) Text(count!, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Colors.white.withOpacity(0.85))),
        ])),
      ]),
    );
  }
}

// ---- حالت خالی ----
class EmptyState extends StatelessWidget {
  final String message; final IconData icon; final String? actionLabel; final VoidCallback? onAction;
  const EmptyState({super.key, required this.message, this.icon = Icons.inbox_rounded, this.actionLabel, this.onAction});
  @override Widget build(BuildContext context) {
    return Center(child: Padding(padding: const EdgeInsets.all(32), child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 64, color: const Color(0xFFC9BCA8)),
      const SizedBox(height: 16),
      Text(message, textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, color: Color(0xFF8B7E6A))),
      if (actionLabel != null && onAction != null) ...[
        const SizedBox(height: 16),
        ElevatedButton.icon(onPressed: onAction, icon: const Icon(Icons.add), label: Text(actionLabel!)),
      ],
    ])));
  }
}

// ---- دیالوگ تأیید حذف ----
class ConfirmDialog extends StatelessWidget {
  final String title; final String message; final String confirmText; final Color confirmColor;
  const ConfirmDialog({super.key, this.title = 'تأیید عملیات', required this.message, this.confirmText = 'تأیید', this.confirmColor = AppColors.danger});
  static Future<bool?> show(BuildContext context, {String? title, required String message, String? confirmText, Color? confirmColor}) {
    return showDialog<bool>(context: context, builder: (_) => ConfirmDialog(
      title: title ?? 'تأیید عملیات', message: message,
      confirmText: confirmText ?? 'تأیید', confirmColor: confirmColor ?? AppColors.danger,
    ));
  }
  @override Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(children: [Icon(Icons.warning_amber_rounded, color: confirmColor), const SizedBox(width: 8), Text(title)]),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('انصراف')),
        ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: confirmColor), onPressed: () => Navigator.pop(context, true), child: Text(confirmText)),
      ],
    );
  }
}

// ---- فیلد جستجو ----
class SearchField extends StatelessWidget {
  final String hint; final ValueChanged<String> onChanged;
  const SearchField({super.key, required this.hint, required this.onChanged});
  @override Widget build(BuildContext context) {
    return TextField(
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
    );
  }
}

// ---- چاپ برچسب وضعیت ----
class StatusBadge extends StatelessWidget {
  final String label; final Color color; final IconData? icon;
  const StatusBadge({super.key, required this.label, required this.color, this.icon});
  @override Widget build(BuildContext context) {
    return Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
        Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w600, color: color)),
      ]),
    );
  }
}

// ---- آیتم لیست با آیکون/آواتار ----
class TileCard extends StatelessWidget {
  final Widget? leading; final String title; final String? subtitle; final String? trailing;
  final VoidCallback? onTap; final List<Widget>? actions; final Color? accent;
  const TileCard({super.key, this.leading, required this.title, this.subtitle, this.trailing, this.onTap, this.actions, this.accent});
  @override Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSizes.radius),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w600)),
              if (subtitle != null) ...[const SizedBox(height: 2), Text(subtitle!, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Color(0xFF7A6B58)))],
            ])),
            if (trailing != null) Text(trailing!, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: accent ?? AppColors.primary)),
            if (actions != null) ...actions!,
          ]),
        ),
      ),
    );
  }
}

// ---- عنوان بخش ----
class SectionTitle extends StatelessWidget {
  final String title; final Widget? action;
  const SectionTitle({super.key, required this.title, this.action});
  @override Widget build(BuildContext context) {
    return Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
      child: Row(children: [
        Container(width: 4, height: 18, decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 8),
        Expanded(child: Text(title, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700))),
        if (action != null) action!,
      ]));
  }
}

// ---- سربرگ گزارش (نام فروشگاه + عنوان + تاریخ) ----
class ReportHeader extends StatelessWidget {
  final String title; final String? subtitle; final String storeName; final String date;
  const ReportHeader({super.key, required this.title, required this.storeName, required this.date, this.subtitle});
  @override Widget build(BuildContext context) {
    return Container(margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(gradient: LinearGradient(colors: [AppColors.primary, AppColors.primary.withOpacity(0.78)], begin: Alignment.topRight, end: Alignment.bottomLeft), borderRadius: BorderRadius.circular(AppSizes.radius)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.assessment_rounded, color: Colors.white, size: 22),
          const SizedBox(width: 8),
          Expanded(child: Text(storeName, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white))),
          Text(date, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Colors.white70)),
        ]),
        const SizedBox(height: 8),
        Text(title, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
        if (subtitle != null) ...[const SizedBox(height: 2), Text(subtitle!, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Colors.white70))],
      ]),
    );
  }
}

// ---- کارت اطلاعات کلید/مقدار ----
class InfoRow extends StatelessWidget {
  final String label; final String value; final Color? valueColor;
  const InfoRow({super.key, required this.label, required this.value, this.valueColor});
  @override Widget build(BuildContext context) {
    return Padding(padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 100, child: Text(label, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, color: Color(0xFF8B7E6A)))),
        const Text(': ', style: TextStyle(color: Color(0xFF8B7E6A))),
        Expanded(child: Text(value, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600, color: valueColor))),
      ]));
  }
}

// ---- دکمه شناور با لیبل ----
class LabeledFAB extends StatelessWidget {
  final String label; final IconData icon; final VoidCallback onPressed;
  const LabeledFAB({super.key, required this.label, required this.icon, required this.onPressed});
  @override Widget build(BuildContext context) {
    final color = AppColors.primary;
    return Material(color: Colors.transparent, child: InkWell(
      onTap: onPressed,
      customBorder: const CircleBorder(),
      child: Container(
        width: 52, height: 52,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color.withOpacity(0.10), border: Border.all(color: color.withOpacity(0.45), width: 1.6)),
        child: const Icon(Icons.add_rounded, color: AppColors.primary, size: 28),
      ),
    ));
  }
}

// ---- دکمه دایره‌ای شفاف با + (برای باز کردن فرم‌های پاپ‌آپ درون فرم) ----
class AddCircleButton extends StatelessWidget {
  final VoidCallback onPressed; final String? tooltip; final Color? color;
  const AddCircleButton({super.key, required this.onPressed, this.tooltip, this.color});
  @override Widget build(BuildContext context) {
    final c = color ?? AppColors.primary;
    return Tooltip(message: tooltip ?? 'افزودن', child: Material(color: Colors.transparent, child: InkWell(
      onTap: onPressed,
      customBorder: const CircleBorder(),
      child: Container(
        width: 38, height: 38,
        decoration: BoxDecoration(shape: BoxShape.circle, color: c.withOpacity(0.10), border: Border.all(color: c.withOpacity(0.45), width: 1.4)),
        child: Icon(Icons.add_rounded, color: c, size: 22),
      ),
    )));
  }
}

// ---- انتخابگر تب کادری با حرکت نرم (مستطیل رنگی متحرک) ----
// v43: بازطراحی — تیک کنار گزینه فعال، عرض زمینه کمتر، دکمه شیشه‌ای دقیقاً روی گزینه فعال
class SlidingTabSelector extends StatelessWidget {
  final int index; final List<String> labels; final List<Color> colors; final ValueChanged<int> onChanged;
  const SlidingTabSelector({super.key, required this.index, required this.labels, required this.colors, required this.onChanged});
  @override Widget build(BuildContext context) {
    final n = labels.length;
    assert(colors.length >= n);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    // v43: محاسبه جایگاه دقیق کادر فعال با LayoutBuilder
    // محاسبه جایگاه به‌صورت کسر: index / (n-1) → 0..1
    // سپس به alignment: -1 + 2 * (index/(n-1))
    final double frac = n == 1 ? 0.5 : (index / (n - 1));
    final double t = -1.0 + 2.0 * frac;  // LTR: -1 (چپ) .. +1 (راست)
    final double ax = isRtl ? -t : t;
    // v43: رنگ پالت انتخاب‌شده
    final paletteColor = colors[index];
    // v43: افکت شیشه‌ای — بسیار کم‌رنگ
    final selectedBg = paletteColor.withOpacity(isDark ? 0.10 : 0.07);
    final selectedBorder = paletteColor.withOpacity(isDark ? 0.5 : 0.4);
    // v43: پس‌زمینه track — ملایم، نزدیک به سفید
    final trackBg = isDark ? const Color(0xFF2A211A) : const Color(0xFFF5F0E8);
    return Container(
      // v45: عرض بیشتر و گوشه‌های کم‌گرد (مستطیلی به‌جای بیضی)
      constraints: const BoxConstraints(maxWidth: 480),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: isDark ? const Color(0xFF3D3329) : const Color(0xFFE0D6C2), width: 0.6),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        // محاسبه عرض هر گزینه
        final itemWidth = (constraints.maxWidth - 6) / n;  // 6 = padding کل
        return SizedBox(
          height: 38,
          child: Stack(children: [
            // ---- کادر متحرک روی گزینه انتخاب‌شده ----
            // v45: گوشه‌های کم‌گرد (مستطیلی)
            AnimatedPositioned(
              left: (isRtl ? (n - 1 - index) : index) * itemWidth + 3,
              top: 0,
              width: itemWidth,
              height: 38,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
                    child: Container(
                      decoration: BoxDecoration(
                        color: selectedBg,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: selectedBorder, width: 1.0),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // ---- ردیف برچسب‌ها + تیک کنار گزینه فعال ----
            Row(children: [for (int i = 0; i < n; i++) Expanded(child: GestureDetector(
              onTap: () => onChanged(i),
              behavior: HitTestBehavior.opaque,
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                // v43: تیک کنار گزینه فعال + متن
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // v43: تیک کنار گزینه فعال (آیکن کوچک چک)
                    if (index == i) ...[
                      Icon(Icons.check_circle_rounded, size: 13, color: paletteColor),
                      const SizedBox(width: 4),
                    ],
                    Flexible(child: Text(labels[i], style: TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 12,
                      fontWeight: index == i ? FontWeight.w700 : FontWeight.w500,
                      // v43: متن فعال هم‌رنگ پالت؛ غیرفعال خاکستری
                      color: index == i ? paletteColor : (isDark ? const Color(0xFFB5A695) : const Color(0xFF7A6B58)),
                    ), overflow: TextOverflow.ellipsis)),
                  ],
                ),
              ),
            ))]),
          ]),
        );
      }),
    );
  }
}

// ---- اسنک‌بار بالای فرم (به‌جای پایین) ----
void _topSnack(BuildContext context, String msg, Color color, IconData icon) {
  final mq = MediaQuery.of(context);
  // ارتفاع قابل استفاده بین AppBar و BottomNav (با احتساب کیبورد)
  final appBarH = kToolbarHeight;
  final bottomH = mq.padding.bottom + 64;
  final keyboardH = mq.viewInsets.bottom;
  final availH = mq.size.height - mq.padding.top - appBarH - bottomH - keyboardH;
  const snackH = 48.0;
  final bottomMargin = (availH - snackH - 12).clamp(0.0, mq.size.height);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Row(children: [Icon(icon, color: Colors.white, size: 20), const SizedBox(width: 8), Expanded(child: Text(msg, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)))]),
    backgroundColor: color,
    behavior: SnackBarBehavior.floating,
    duration: const Duration(seconds: 3),
    margin: EdgeInsets.fromLTRB(12, 0, 12, bottomMargin),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  ));
}

void showSuccess(BuildContext context, String msg) => _topSnack(context, msg, AppColors.success, Icons.check_circle);

void showError(BuildContext context, String msg) => _topSnack(context, msg, AppColors.danger, Icons.error_outline);

// ---- جداکننده هزارگان برای ورودی عددی ----
class ThousandsInputFormatter extends TextInputFormatter {
  final bool allowDecimal;
  ThousandsInputFormatter({this.allowDecimal = true});

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final raw = H.asciiDigits(newValue.text);
    String sign = '';
    int i = 0;
    if (raw.isNotEmpty && raw[0] == '-') { sign = '-'; i = 1; }
    bool hasDot = false;
    final intBuf = StringBuffer();
    final fracBuf = StringBuffer();
    for (; i < raw.length; i++) {
      final c = raw[i];
      if (c == '.') {
        if (!allowDecimal || hasDot) continue;
        hasDot = true;
        continue;
      }
      final d = c.codeUnitAt(0) ^ 0x30;
      if (d < 0 || d > 9) continue;
      if (hasDot) {
        if (fracBuf.length >= 4) continue;
        fracBuf.write(c);
      } else {
        intBuf.write(c);
      }
    }
    String intPart = intBuf.toString().replaceAll(RegExp(r'^0+(?=\d)'), '');
    final formatted = StringBuffer(sign);
    for (int k = 0; k < intPart.length; k++) {
      if (k > 0 && (intPart.length - k) % 3 == 0) formatted.write(',');
      formatted.write(intPart[k]);
    }
    if (hasDot) { formatted.write('.'); formatted.write(fracBuf.toString()); }
    final result = formatted.toString();
    return TextEditingValue(text: result, selection: TextSelection.collapsed(offset: result.length));
  }
}

// ---- فیلد فرم با فاصله عمودی بهتر ----
Widget formField(String label, TextEditingController ctrl, {String? Function(String?)? validator, TextInputType? kb, String? hint, int maxLines = 1, ValueChanged<String>? onChanged, bool readOnly = false, String? helperText, bool pinMode = false, int? maxLength}) {
  // v43: pinMode → بدون فرمت‌کننده جداکننده ۳ رقمی (برای پین/کد)
  final bool numeric = kb == TextInputType.number;
  final formatters = pinMode
    ? [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(maxLength ?? 4)]
    : (numeric ? [ThousandsInputFormatter(allowDecimal: true)] : null);
  return Padding(
    padding: const EdgeInsets.only(bottom: AppSizes.fieldSpacing),
    child: TextFormField(
      controller: ctrl, validator: validator, keyboardType: kb, maxLines: maxLines, onChanged: onChanged, readOnly: readOnly,
      inputFormatters: formatters,
      // v45: اگر maxLength مشخص شده، اعمال کن
      maxLength: maxLength,
      decoration: InputDecoration(
        labelText: label, hintText: hint, helperText: helperText, alignLabelWithHint: maxLines > 1,
        // v45: جلوگیری از overflow متن طولانی در فیلد
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
  );
}

// ---- فیلد تاریخ با تقویم بازشونده (همگام با TextEditingController) ----
Widget dateField(String label, TextEditingController ctrl) {
  return Padding(
    padding: const EdgeInsets.only(bottom: AppSizes.fieldSpacing),
    child: JalaliDatePicker(
      initialDate: ctrl.text.isEmpty ? H.today() : ctrl.text,
      label: label,
      onChanged: (v) => ctrl.text = v,
    ),
  );
}

Widget formRow(List<Widget> children) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
  // v39: فاصله بین فیلدها در یک ردیف افزایش یافت (10 → 14)
  for (int i = 0; i < children.length; i++) ...[Expanded(child: children[i]), if (i < children.length - 1) const SizedBox(width: 14)],
]);

// ---- v48fix: بسته‌بندی یک ویجت با padding پایینی استاندارد فیلد ----
// برای DropdownButtonFormField و سایر ویجت‌هایی که داخل formRow می‌روند
// ولی خودشان padding ندارند، تا به فیلد بعدی نچسبند.
Widget fieldCell(Widget child, {double bottom = AppSizes.fieldSpacing}) =>
  Padding(padding: EdgeInsets.only(bottom: bottom), child: child);

// ---- v48: آیتم لیست داخل فرم (بدون کادر داخل کادر) ----
// کاربر شکایت داشت که اقلام داخل فرم‌ها (مثل اقلام فاکتور، برگشت، فرمول)
// در Card قرار می‌گیرند و روی پس‌زمینه FormDialog کادر داخل کادر می‌سازند.
// این ویجت به‌جای Card از Container ساده با divider ملایم استفاده می‌کند.
Widget formItemTile({Widget? leading, Widget? title, Widget? subtitle, Widget? trailing, EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 4, vertical: 10)}) {
  return Container(
    padding: padding,
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: const Color(0xFFE8E0D2).withOpacity(0.7), width: 0.6)),
    ),
    child: Row(children: [
      if (leading != null) ...[leading, const SizedBox(width: 12)],
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (title != null) title,
        if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: subtitle),
      ])),
      if (trailing != null) trailing,
    ]),
  );
}

// ---- دیالوگ فرم تمام‌صفحه (جایگزین AlertDialog برای فرم‌ها) ----
// v41: عرض دیالوگ بزرگ‌تر (حداکثر ۶۰۰px) برای جلوگیری از هم‌چسبیدگی کادرها
class FormDialog extends StatelessWidget {
  final Widget title; final Widget content; final List<Widget> actions;
  const FormDialog({required this.title, required this.content, required this.actions, super.key});
  @override Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // v44: عرض دیالوگ = حداقل ۹۰٪ عرض صفحه، حداکثر ۶۰۰px
    final dialogWidth = (mq.size.width * 0.92).clamp(320.0, 600.0);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // v44: رفع کادر داخل کادر — به‌جای Scaffold از Container ساده استفاده می‌کنیم
    // تا Card‌های داخل محتوا روی پس‌زمینه ساده قرار گیرند (نه روی Dialog با elevation)
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      alignment: Alignment.center,
      backgroundColor: Colors.transparent,  // v44: پس‌زمینه شفاف — خود Container رنگ می‌دهد
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: dialogWidth, maxHeight: mq.size.height * 0.88),
          child: Container(
            // v44: پس‌زمینه ساده — بدون Scaffold، بدون elevation اضافه
            color: isDark ? const Color(0xFF241C16) : Colors.white,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // ---- نوار بالای ساده (به‌جای AppBar) ----
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                ),
                child: Row(children: [
                  IconButton(icon: const Icon(Icons.close_rounded, color: Colors.white, size: 22), onPressed: () => Navigator.pop(context)),
                  const SizedBox(width: 4),
                  Expanded(child: DefaultTextStyle.merge(style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white), child: title)),
                ]),
              ),
              // ---- محتوا ----
              // v44: محتوا مسئول scroll خودش است؛ padding از اینجا اعمال می‌شود
              Flexible(child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                child: content,
              )),
              // ---- دکمه‌های پایین ----
              if (actions.isNotEmpty) SafeArea(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: (isDark ? const Color(0xFF3D3329) : const Color(0xFFE8E0D2)).withOpacity(0.5), width: 0.5)),
                  ),
                  child: Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---- dropdown فرم ----
Widget formDropdown<T>(String label, T? value, List<DropdownMenuItem<T>> items, ValueChanged<T?>? onChanged) {
  return Padding(
    padding: const EdgeInsets.only(bottom: AppSizes.fieldSpacing),
    child: DropdownButtonFormField<T>(value: value, decoration: InputDecoration(labelText: label), items: items, onChanged: onChanged, isExpanded: true),
  );
}

// ---- v45: راهنمای بخش (آیکن ? با Tooltip و دیالوگ) ----
// برای توضیح بلندتر از Tooltip، روی آیکن کلیک کنید تا دیالوگ باز شود.
class HelpHint extends StatelessWidget {
  final String title;
  final String body;
  const HelpHint({super.key, required this.title, required this.body});
  @override Widget build(BuildContext context) {
    return Tooltip(
      message: title,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => showDialog(context: context, builder: (ctx) => AlertDialog(
          title: Row(children: [
            Icon(Icons.help_outline_rounded, color: AppTheme.primaryColor),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700))),
          ]),
          content: SingleChildScrollView(child: Text(body, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, height: 1.6))),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('متوجه شدم'))],
        )),
        child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.help_outline_rounded, size: 18, color: Colors.blue.shade400)),
      ),
    );
  }
}

// ---- v45: بنر راهنما (banner) برای بالای صفحات ----
class HelpBanner extends StatelessWidget {
  final String text;
  final Color? color;
  const HelpBanner({super.key, required this.text, this.color});
  @override Widget build(BuildContext context) {
    final c = color ?? AppTheme.primaryColor;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.withOpacity(0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.withOpacity(0.25), width: 0.8),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.lightbulb_outline_rounded, size: 18, color: c),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, height: 1.5, color: c.withOpacity(0.9)))),
      ]),
    );
  }
}

// ---- انتخاب‌گر تاریخ شمسی بازشونده ----
class JalaliDatePicker extends StatefulWidget {
  final String initialDate;
  final ValueChanged<String> onChanged;
  final String? label;
  const JalaliDatePicker({super.key, required this.initialDate, required this.onChanged, this.label});

  static Future<String?> pick(BuildContext context, {String? initial}) async {
    String initialStr = initial ?? H.today();
    Jalali? initialJ;
    try {
      final p = initialStr.split('/').map(int.parse).toList();
      if (p.length == 3) initialJ = Jalali(p[0], p[1], p[2]);
    } catch (_) {}
    initialJ ??= Jalali.now();
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _JalaliPickerDialog(initial: initialJ!),
    );
    return result;
  }

  @override State<JalaliDatePicker> createState() => _JalaliDatePickerState();
}

class _JalaliDatePickerState extends State<JalaliDatePicker> {
  late TextEditingController _ctrl;
  @override void initState() { super.initState(); _ctrl = TextEditingController(text: H.faDigits(widget.initialDate)); }
  @override void dispose() { _ctrl.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    return TextFormField(
      controller: _ctrl,
      readOnly: true,
      decoration: InputDecoration(
        labelText: widget.label ?? 'تاریخ شمسی',
        suffixIcon: const Icon(Icons.calendar_today_rounded, size: 20),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      onTap: () async {
        final r = await JalaliDatePicker.pick(context, initial: widget.initialDate);
        if (r != null) {
          _ctrl.text = H.faDigits(r);
          widget.onChanged(r);
        }
      },
    );
  }
}

class _JalaliPickerDialog extends StatefulWidget {
  final Jalali initial;
  const _JalaliPickerDialog({required this.initial});
  @override State<_JalaliPickerDialog> createState() => _JalaliPickerDialogState();
}

class _JalaliPickerDialogState extends State<_JalaliPickerDialog> {
  late Jalali _current;
  static const _weekDays = ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج'];
  static const _monthNames = ['فروردین','اردیبهشت','خرداد','تیر','مرداد','شهریور','مهر','آبان','آذر','دی','بهمن','اسفند'];

  @override void initState() { super.initState(); _current = widget.initial; }

  int get _firstWeekday {
    // 1 = شنبه در تقویم شمسی
    final first = Jalali(_current.year, _current.month, 1);
    // Jalali.weekDay: 1=Saturday..7=Friday
    return first.weekDay - 1;
  }
  int get _monthLength => _current.monthLength;

  List<Widget> _buildDays() {
    final today = Jalali.now();
    final cells = <Widget>[];
    for (int i = 0; i < _firstWeekday; i++) cells.add(const SizedBox());
    for (int d = 1; d <= _monthLength; d++) {
      final date = Jalali(_current.year, _current.month, d);
      final isToday = date == today;
      final isSelected = d == _current.day && _current.year == widget.initial.year && _current.month == widget.initial.month;
      cells.add(_DayCell(day: d, isToday: isToday, isSelected: isSelected, onTap: () {
        final picked = '${_current.year}/${_current.month.toString().padLeft(2, '0')}/${d.toString().padLeft(2, '0')}';
        Navigator.pop(context, picked);
      }));
    }
    return cells;
  }

  @override Widget build(BuildContext context) {
    final today = Jalali.now();
    return AlertDialog(
      title: Row(children: [
        IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => setState(() {
          if (_current.month == 1) _current = Jalali(_current.year - 1, 12, 1);
          else _current = Jalali(_current.year, _current.month - 1, 1);
        })),
        Expanded(child: Text('${_monthNames[_current.month - 1]} ${H.faDigits(_current.year.toString())}', textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, fontWeight: FontWeight.w700))),
        IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() {
          if (_current.month == 12) _current = Jalali(_current.year + 1, 1, 1);
          else _current = Jalali(_current.year, _current.month + 1, 1);
        })),
      ]),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: _weekDays.map((d) => Expanded(child: Center(child: Text(d, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF8B7E6A))))) ).toList()),
        const SizedBox(height: 6),
        GridView.count(crossAxisCount: 7, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), childAspectRatio: 1.1, mainAxisSpacing: 2, crossAxisSpacing: 2,
          children: _buildDays(),
        ),
      ])),),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف')),
        TextButton(onPressed: () {
          final picked = '${today.year}/${today.month.toString().padLeft(2, '0')}/${today.day.toString().padLeft(2, '0')}';
          Navigator.pop(context, picked);
        }, child: const Text('امروز')),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  final int day; final bool isToday; final bool isSelected; final VoidCallback onTap;
  const _DayCell({required this.day, required this.isToday, required this.isSelected, required this.onTap});
  @override Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : (isToday ? AppColors.primary.withOpacity(0.12) : Colors.transparent),
          borderRadius: BorderRadius.circular(8),
          border: isToday && !isSelected ? Border.all(color: AppColors.primary, width: 1) : null,
        ),
        child: Center(child: Text(H.faDigits(day.toString()),
          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600,
            color: isSelected ? Colors.white : (isToday ? AppColors.primary : Theme.of(context).textTheme.bodyMedium?.color)))),
      ),
    );
  }
}

// ---- کارت تنظیمات با عنوان ----
class SettingsCard extends StatelessWidget {
  final String title; final IconData icon; final List<Widget> children;
  const SettingsCard({super.key, required this.title, required this.icon, required this.children});
  @override Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle(title: title),
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: children))),
      const SizedBox(height: AppSizes.fieldSpacing),
    ]);
  }
}

// ---- سوییچ تنظیمات ----
class SettingSwitch extends StatelessWidget {
  final String title; final String? subtitle; final bool value; final ValueChanged<bool> onChanged;
  final IconData? icon;
  const SettingSwitch({super.key, required this.title, this.subtitle, required this.value, required this.onChanged, this.icon});
  @override Widget build(BuildContext context) {
    return SwitchListTile(
      title: Row(children: [
        if (icon != null) ...[Icon(icon, size: 20, color: AppTheme.primaryColor), const SizedBox(width: 10)],
        Text(title, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)),
      ]),
      subtitle: subtitle != null ? Text(subtitle!, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12)) : null,
      value: value,
      onChanged: onChanged,
      activeTrackColor: AppTheme.primaryColor.withOpacity(0.45),
      activeColor: AppTheme.primaryColor,
    );
  }
}

// ---- جستجوی سراسری (SearchDelegate) روی همه جداول ----
class GlobalSearchDelegate extends SearchDelegate<String?> {
  // v37: navigation بر اساس id ماژول (string) به‌جای index عددی
  final void Function(String moduleId) onNavigate;
  GlobalSearchDelegate({required this.onNavigate});

  @override
  String get searchFieldLabel => 'جستجوی کلی: کالا، فاکتور، مشتری…';

  @override
  ThemeData appBarTheme(BuildContext context) {
    final t = Theme.of(context);
    return t.copyWith(
      appBarTheme: t.appBarTheme.copyWith(backgroundColor: t.cardTheme.color, foregroundColor: t.textTheme.bodyMedium?.color),
      inputDecorationTheme: const InputDecorationTheme(border: InputBorder.none, hintStyle: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14)),
    );
  }

  Future<List<_SearchHit>> _search(String q) async {
    final s = q.trim();
    if (s.isEmpty) return const [];
    final like = '%$s%';
    final hits = <_SearchHit>[];
    final tasks = <Future<void>>[];

    tasks.add(() async {
      for (final r in await DB.rawQuery("SELECT id, name, code FROM materials WHERE name LIKE ? OR code LIKE ? OR IFNULL(barcode,'') LIKE ? LIMIT 6", [like, like, like])) {
        hits.add(_SearchHit('مواد اولیه', r['name'] as String, 'کد: ${r['code']}', Icons.inventory_2_rounded, AppColors.moduleColors['materials']!, 'materials'));
      }
    }());
    tasks.add(() async {
      // ---- v36: جستجوی محصولات تولیدی (کیک) → هدایت به صفحه تولید (تب انبار کیک) ----
      for (final r in await DB.rawQuery("SELECT id, name, code FROM materials WHERE type = 'finished' AND (name LIKE ? OR code LIKE ?) LIMIT 6", [like, like])) {
        hits.add(_SearchHit('انبار کیک', r['name'] as String, 'کد: ${r['code']}', Icons.bakery_dining_rounded, AppColors.moduleColors['production']!, 'production'));
      }
    }());
    tasks.add(() async {
      for (final r in await DB.rawQuery("SELECT id, name, code FROM recipes WHERE name LIKE ? OR code LIKE ? LIMIT 6", [like, like])) {
        hits.add(_SearchHit('فرمول‌ها', r['name'] as String, 'کد: ${r['code']}', Icons.menu_book_rounded, AppColors.moduleColors['recipes']!, 'recipes'));
      }
    }());
    tasks.add(() async {
      for (final r in await DB.rawQuery("SELECT id, name, code FROM molds WHERE name LIKE ? OR code LIKE ? LIMIT 6", [like, like])) {
        hits.add(_SearchHit('قالب‌ها', r['name'] as String, 'کد: ${r['code']}', Icons.cake_rounded, AppColors.moduleColors['molds']!, 'molds'));
      }
    }());
    tasks.add(() async {
      for (final r in await DB.rawQuery("SELECT id, name, code FROM customers WHERE name LIKE ? OR code LIKE ? OR IFNULL(mobile,'') LIKE ? OR IFNULL(phone,'') LIKE ? LIMIT 6", [like, like, like, like])) {
        hits.add(_SearchHit('مشتریان', r['name'] as String, 'کد: ${r['code']}', Icons.people_rounded, AppColors.moduleColors['customers']!, 'customers'));
      }
    }());
    tasks.add(() async {
      for (final r in await DB.rawQuery("SELECT id, name, code FROM suppliers WHERE name LIKE ? OR code LIKE ? LIMIT 6", [like, like])) {
        hits.add(_SearchHit('تأمین‌کنندگان', r['name'] as String, 'کد: ${r['code']}', Icons.local_shipping_rounded, AppColors.moduleColors['suppliers']!, 'suppliers'));
      }
    }());
    tasks.add(() async {
      for (final r in await DB.rawQuery("SELECT s.id, s.code, s.date, c.name customer_name FROM sales s LEFT JOIN customers c ON c.id = s.customer_id WHERE s.code LIKE ? OR IFNULL(c.name,'') LIKE ? LIMIT 8", [like, like])) {
        hits.add(_SearchHit('فاکتور فروش', 'فاکتور ${r['code']}', '${r['customer_name'] ?? '-'} • ${H.toJalali(r['date'] as String?)}', Icons.receipt_long_rounded, AppColors.moduleColors['sales']!, 'sales'));
      }
    }());
    tasks.add(() async {
      for (final r in await DB.rawQuery("SELECT p.id, p.code, p.date, sp.name supplier_name FROM purchases p LEFT JOIN suppliers sp ON sp.id = p.supplier_id WHERE p.code LIKE ? OR IFNULL(sp.name,'') LIKE ? LIMIT 8", [like, like])) {
        hits.add(_SearchHit('خرید', 'رسید ${r['code']}', '${r['supplier_name'] ?? '-'} • ${H.toJalali(r['date'] as String?)}', Icons.shopping_cart_rounded, AppColors.moduleColors['purchases']!, 'purchases'));
      }
    }());
    tasks.add(() async {
      for (final r in await DB.rawQuery("SELECT id, code, recipe_id FROM productions WHERE code LIKE ? LIMIT 6", [like])) {
        hits.add(_SearchHit('تولید', 'تولید ${r['code']}', 'کد تولید', Icons.bakery_dining_rounded, AppColors.moduleColors['production']!, 'production'));
      }
    }());
    tasks.add(() async {
      for (final r in await DB.rawQuery("SELECT id, title, date FROM calendar_events WHERE title LIKE ? LIMIT 6", [like])) {
        // ---- v36: اصلاح اندیس تقویم (17، نه 18 — پس از حذف انبار کیک تولیدی از nav) ----
        hits.add(_SearchHit('تقویم', r['title'] as String, H.faDigits(r['date'] as String), Icons.event_rounded, AppColors.moduleColors['calendar']!, 'calendar'));
      }
    }());

    await Future.wait(tasks);
    return hits;
  }

  Widget _build(BuildContext context) {
    if (query.trim().isEmpty) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.search_rounded, size: 56, color: Color(0xFFC9BCA8)),
        const SizedBox(height: 12),
        const Text('برای جستجوی کلی در همه بخش‌ها تایپ کنید', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, color: Color(0xFF8B7E6A))),
      ]));
    }
    return FutureBuilder<List<_SearchHit>>(
      future: _search(query),
      builder: (_, snap) {
        final hits = snap.data ?? [];
        if (hits.isEmpty) {
          return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.search_off_rounded, size: 56, color: Color(0xFFC9BCA8)),
            const SizedBox(height: 12),
            const Text('نتیجه‌ای یافت نشد', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, color: Color(0xFF8B7E6A))),
          ]));
        }
        return ListView.separated(padding: const EdgeInsets.all(12), itemCount: hits.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
          itemBuilder: (_, i) {
            final h = hits[i];
            return Card(child: ListTile(
              leading: CircleAvatar(backgroundColor: h.color.withOpacity(0.12), child: Icon(h.icon, color: h.color)),
              title: Text(h.title, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)),
              subtitle: Text('${h.module} • ${h.subtitle}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)),
              trailing: const Icon(Icons.chevron_left_rounded, color: Color(0xFFBDB0A0)),
              onTap: () { close(context, null); onNavigate(h.pageId); },
            ));
          });
      },
    );
  }

  @override Widget buildSuggestions(BuildContext context) => _build(context);
  @override Widget buildResults(BuildContext context) => _build(context);
  @override Widget buildLeading(BuildContext context) => IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => close(context, null));
  @override List<Widget>? buildActions(BuildContext context) => [
    if (query.isNotEmpty) IconButton(icon: const Icon(Icons.clear_rounded), onPressed: () { query = ''; showSuggestions(context); }),
  ];
}

class _SearchHit {
  final String module, title, subtitle; final IconData icon; final Color color; final String pageId;
  const _SearchHit(this.module, this.title, this.subtitle, this.icon, this.color, this.pageId);
}
