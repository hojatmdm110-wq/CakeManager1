// ============================================================
// models.dart - مدل‌های داده (نسخه ۳)
// ============================================================
import 'db.dart';

// ============== واحد‌ها ==============
class Unit {
  final int? id; final String code, name, type; final String? symbol;
  final bool isBase; final double factor; final int? baseId; final bool isActive;
  Unit({this.id, required this.code, required this.name, this.symbol, required this.type,
    this.isBase = false, this.factor = 1, this.baseId, this.isActive = true});
  factory Unit.fromMap(Map<String, dynamic> m) => Unit(
    id: m['id'] as int?, code: m['code'] as String, name: m['name'] as String,
    symbol: m['symbol'] as String?, type: m['type'] as String,
    isBase: (m['is_base'] as int) == 1, factor: (m['factor'] as num?)?.toDouble() ?? 1,
    baseId: m['base_id'] as int?, isActive: (m['is_active'] as int) == 1);
  Map<String, dynamic> toMap() => {'id': id, 'code': code, 'name': name, 'symbol': symbol,
    'type': type, 'is_base': isBase ? 1 : 0, 'factor': factor, 'base_id': baseId, 'is_active': isActive ? 1 : 0};
}

// ============== مواد اولیه ==============
class MaterialItem {
  final int? id; final String code, name, type; final int? unitId, supplierId;
  final double stock, minStock, cost, sellPrice; final String? barcode, expiryDate; final bool isActive;
  MaterialItem({this.id, required this.code, required this.name, required this.type, this.unitId,
    this.stock = 0, this.minStock = 0, this.cost = 0, this.sellPrice = 0, this.barcode, this.expiryDate,
    this.supplierId, this.isActive = true});
  factory MaterialItem.fromMap(Map<String, dynamic> m) => MaterialItem(
    id: m['id'] as int?, code: m['code'] as String, name: m['name'] as String, type: m['type'] as String,
    unitId: m['unit_id'] as int?, stock: (m['stock'] as num?)?.toDouble() ?? 0,
    minStock: (m['min_stock'] as num?)?.toDouble() ?? 0, cost: (m['cost'] as num?)?.toDouble() ?? 0,
    sellPrice: (m['sell_price'] as num?)?.toDouble() ?? 0, barcode: m['barcode'] as String?,
    expiryDate: m['expiry_date'] as String?, supplierId: m['supplier_id'] as int?,
    isActive: (m['is_active'] as int) == 1);
  Map<String, dynamic> toMap() => {'id': id, 'code': code, 'name': name, 'type': type, 'unit_id': unitId,
    'stock': stock, 'min_stock': minStock, 'cost': cost, 'sell_price': sellPrice, 'barcode': barcode,
    'expiry_date': expiryDate, 'supplier_id': supplierId, 'is_active': isActive ? 1 : 0};
}

// ============== حرکت انبار (FIFO) ==============
class StockMovement {
  final int? id; final int materialId; final String type;
  final double quantity, unitPrice; final int? unitId; final String date;
  final String? refType, batchNo, expiryDate, notes; final int? refId;
  final double balanceAfter;
  StockMovement({this.id, required this.materialId, required this.type, required this.quantity,
    this.unitId, this.unitPrice = 0, this.refType, this.refId, this.batchNo, this.expiryDate,
    required this.date, this.notes, this.balanceAfter = 0});
  factory StockMovement.fromMap(Map<String, dynamic> m) => StockMovement(
    id: m['id'] as int?, materialId: m['material_id'] as int, type: m['type'] as String,
    quantity: (m['quantity'] as num?)?.toDouble() ?? 0, unitId: m['unit_id'] as int?,
    unitPrice: (m['unit_price'] as num?)?.toDouble() ?? 0, refType: m['ref_type'] as String?,
    refId: m['ref_id'] as int?, batchNo: m['batch_no'] as String?, expiryDate: m['expiry_date'] as String?,
    date: m['date'] as String, notes: m['notes'] as String?,
    balanceAfter: (m['balance_after'] as num?)?.toDouble() ?? 0);
  Map<String, dynamic> toMap() => {'id': id, 'material_id': materialId, 'type': type, 'quantity': quantity,
    'unit_id': unitId, 'unit_price': unitPrice, 'ref_type': refType, 'ref_id': refId, 'batch_no': batchNo,
    'expiry_date': expiryDate, 'balance_after': balanceAfter, 'date': date, 'notes': notes};
}

// ============== قالب‌ها ==============
class Mold {
  final int? id; final String code, name, shapeType; final double? dimA, dimB, dimC, effectiveCapacity;
  final int servingsPerMold; final bool isActive;
  Mold({this.id, required this.code, required this.name, required this.shapeType, this.dimA, this.dimB,
    this.dimC, this.effectiveCapacity, this.servingsPerMold = 1, this.isActive = true});
  factory Mold.fromMap(Map<String, dynamic> m) => Mold(
    id: m['id'] as int?, code: m['code'] as String, name: m['name'] as String,
    shapeType: m['shape_type'] as String, dimA: (m['dimension_a'] as num?)?.toDouble(),
    dimB: (m['dimension_b'] as num?)?.toDouble(), dimC: (m['dimension_c'] as num?)?.toDouble(),
    effectiveCapacity: (m['effective_capacity'] as num?)?.toDouble(),
    servingsPerMold: (m['servings_per_mold'] as int?) ?? 1, isActive: (m['is_active'] as int) == 1);
  Map<String, dynamic> toMap() => {'id': id, 'code': code, 'name': name, 'shape_type': shapeType,
    'dimension_a': dimA, 'dimension_b': dimB, 'dimension_c': dimC,
    'effective_capacity': effectiveCapacity, 'servings_per_mold': servingsPerMold, 'is_active': isActive ? 1 : 0};
  String get shapeLabel {
    switch (shapeType) {
      case 'round': return 'گرد';
      case 'square': return 'مربع';
      case 'rectangle': return 'مستطیل';
      case 'heart': return 'قلبی';
      case 'hexagon': return 'شش‌ضلعی';
      case 'star': return 'ستاره';
      case 'flower': return 'گل‌دار';
      case 'ring': return 'حلقه‌ای';
      case 'loaf': return 'نان‌بستی';
      case 'character': return 'کاراکتری';
      case 'custom': return 'سفارشی';
      default: return shapeType;
    }
  }
}

// ============== فرمول‌ها ==============
class Recipe {
  final int? id; final String code, name; final String? category; final int servings, version;
  final int? moldId; final int? prepTime, bakeTime; final double? yield; final double salePrice; final String? notes;
  final String? instructions;  // v48fix4: دستور پخت (چاپ/PDF)
  final bool isActive; final int? parentId;
  Recipe({this.id, required this.code, required this.name, this.category, this.servings = 1,
    this.moldId, this.prepTime, this.bakeTime, this.yield, this.salePrice = 0, this.notes, this.instructions,
    this.isActive = true, this.version = 1, this.parentId});
  factory Recipe.fromMap(Map<String, dynamic> m) => Recipe(
    id: m['id'] as int?, code: m['code'] as String, name: m['name'] as String,
    category: m['category'] as String?, servings: (m['servings'] as int?) ?? 1,
    moldId: m['mold_id'] as int?, prepTime: m['prep_time'] as int?, bakeTime: m['bake_time'] as int?,
    yield: (m['yield'] as num?)?.toDouble(),
    salePrice: (m['sale_price'] as num?)?.toDouble() ?? 0,
    notes: m['notes'] as String?,
    instructions: m['instructions'] as String?,
    isActive: (m['is_active'] as int) == 1, version: (m['version'] as int?) ?? 1,
    parentId: m['parent_id'] as int?);
  Map<String, dynamic> toMap() => {'id': id, 'code': code, 'name': name, 'category': category,
    'servings': servings, 'mold_id': moldId, 'prep_time': prepTime, 'bake_time': bakeTime,
    'yield': yield, 'sale_price': salePrice, 'notes': notes, 'instructions': instructions,
    'is_active': isActive ? 1 : 0, 'version': version, 'parent_id': parentId};
  // alias برای دسترسی خارج از توابع async (yield کلیدواژه است)
  double? get baseYield => yield;
}

class RecipeItem {
  final int? id, recipeId, materialId, unitId; final double quantity, wastePercent;
  RecipeItem({this.id, required this.recipeId, required this.materialId, required this.quantity,
    this.unitId, this.wastePercent = 0});
  factory RecipeItem.fromMap(Map<String, dynamic> m) => RecipeItem(
    id: m['id'] as int?, recipeId: m['recipe_id'] as int, materialId: m['material_id'] as int,
    quantity: (m['quantity'] as num).toDouble(), unitId: m['unit_id'] as int?,
    wastePercent: (m['waste_percent'] as num?)?.toDouble() ?? 0);
  Map<String, dynamic> toMap() => {'id': id, 'recipe_id': recipeId, 'material_id': materialId,
    'quantity': quantity, 'unit_id': unitId, 'waste_percent': wastePercent};
}

// ============== تولید ==============
class Production {
  final int? id; final String code; final int recipeId, servings; final int? moldId, operatorId;
  final double producedQty; // تعداد کیک/محصول تولیدشده (عدد) - از انبار کیک کسر/به آن اضافه می‌شود
  final String? plannedDate, startTime, endTime; final String status; final double? yieldActual; final String? notes;
  Production({this.id, required this.code, required this.recipeId, this.servings = 1, this.producedQty = 0, this.moldId,
    this.plannedDate, this.startTime, this.endTime, this.status = 'planned', this.yieldActual,
    this.operatorId, this.notes});
  factory Production.fromMap(Map<String, dynamic> m) => Production(
    id: m['id'] as int?, code: m['code'] as String, recipeId: m['recipe_id'] as int,
    servings: (m['servings'] as int?) ?? 1,
    producedQty: (m['produced_qty'] as num?)?.toDouble() ?? 0,
    moldId: m['mold_id'] as int?,
    plannedDate: m['planned_date'] as String?, startTime: m['start_time'] as String?,
    endTime: m['end_time'] as String?, status: m['status'] as String? ?? 'planned',
    yieldActual: (m['yield_actual'] as num?)?.toDouble(), operatorId: m['operator_id'] as int?,
    notes: m['notes'] as String?);
  Map<String, dynamic> toMap() => {'id': id, 'code': code, 'recipe_id': recipeId, 'servings': servings,
    'produced_qty': producedQty, 'mold_id': moldId, 'planned_date': plannedDate, 'start_time': startTime, 'end_time': endTime,
    'status': status, 'yield_actual': yieldActual, 'operator_id': operatorId, 'notes': notes};
}

// ============== مشتری ==============
class Customer {
  final int? id; final String code, name, type; final String? phone, mobile, address, nationalId, economicCode, postalCode, notes;
  final double creditLimit, balance; final bool isActive;
  Customer({this.id, required this.code, required this.name, this.type = 'individual',
    this.phone, this.mobile, this.address, this.nationalId, this.economicCode, this.postalCode, this.creditLimit = 0, this.balance = 0,
    this.notes, this.isActive = true});
  factory Customer.fromMap(Map<String, dynamic> m) => Customer(
    id: m['id'] as int?, code: m['code'] as String, name: m['name'] as String,
    type: m['type'] as String? ?? 'individual', phone: m['phone'] as String?,
    mobile: m['mobile'] as String?, address: m['address'] as String?,
    nationalId: m['national_id'] as String?, economicCode: m['economic_code'] as String?, postalCode: m['postal_code'] as String?,
    creditLimit: (m['credit_limit'] as num?)?.toDouble() ?? 0,
    balance: (m['balance'] as num?)?.toDouble() ?? 0, notes: m['notes'] as String?,
    isActive: (m['is_active'] as int) == 1);
  Map<String, dynamic> toMap() => {'id': id, 'code': code, 'name': name, 'type': type, 'phone': phone,
    'mobile': mobile, 'address': address, 'national_id': nationalId, 'economic_code': economicCode, 'postal_code': postalCode,
    'credit_limit': creditLimit,
    'balance': balance, 'notes': notes, 'is_active': isActive ? 1 : 0};
}

// ============== تأمین‌کننده ==============
class Supplier {
  final int? id; final String code, name; final String? phone, mobile, address, economicCode, notes;
  final double balance; final bool isActive;
  Supplier({this.id, required this.code, required this.name, this.phone, this.mobile, this.address,
    this.economicCode, this.balance = 0, this.notes, this.isActive = true});
  factory Supplier.fromMap(Map<String, dynamic> m) => Supplier(
    id: m['id'] as int?, code: m['code'] as String, name: m['name'] as String,
    phone: m['phone'] as String?, mobile: m['mobile'] as String?, address: m['address'] as String?,
    economicCode: m['economic_code'] as String?, balance: (m['balance'] as num?)?.toDouble() ?? 0,
    notes: m['notes'] as String?, isActive: (m['is_active'] as int) == 1);
  Map<String, dynamic> toMap() => {'id': id, 'code': code, 'name': name, 'phone': phone, 'mobile': mobile,
    'address': address, 'economic_code': economicCode, 'balance': balance, 'notes': notes, 'is_active': isActive ? 1 : 0};
}

// ============== سفارش ==============
class Order {
  final int? id, customerId; final String code, date; final String? deliveryDate, notes;
  final String status; final double total, discount, paid;
  Order({this.id, required this.code, this.customerId, required this.date, this.deliveryDate,
    this.status = 'pending', this.total = 0, this.discount = 0, this.paid = 0, this.notes});
  factory Order.fromMap(Map<String, dynamic> m) => Order(
    id: m['id'] as int?, code: m['code'] as String, customerId: m['customer_id'] as int?,
    date: m['date'] as String, deliveryDate: m['delivery_date'] as String?,
    status: m['status'] as String? ?? 'pending', total: (m['total'] as num?)?.toDouble() ?? 0,
    discount: (m['discount'] as num?)?.toDouble() ?? 0, paid: (m['paid'] as num?)?.toDouble() ?? 0,
    notes: m['notes'] as String?);
  Map<String, dynamic> toMap() => {'id': id, 'code': code, 'customer_id': customerId, 'date': date,
    'delivery_date': deliveryDate, 'status': status, 'total': total, 'discount': discount,
    'paid': paid, 'notes': notes};
}

// ============== فروش ==============
class Sale {
  final int? id, customerId, orderId; final String code, date; final String? paymentMethod, notes;
  final double total, discount, tax, paid; final String invoiceType;
  Sale({this.id, required this.code, this.customerId, this.orderId, required this.date,
    this.total = 0, this.discount = 0, this.tax = 0, this.paid = 0, this.paymentMethod, this.notes,
    this.invoiceType = 'simple'});
  factory Sale.fromMap(Map<String, dynamic> m) => Sale(
    id: m['id'] as int?, code: m['code'] as String, customerId: m['customer_id'] as int?,
    orderId: m['order_id'] as int?, date: m['date'] as String,
    total: (m['total'] as num?)?.toDouble() ?? 0, discount: (m['discount'] as num?)?.toDouble() ?? 0,
    tax: (m['tax'] as num?)?.toDouble() ?? 0, paid: (m['paid'] as num?)?.toDouble() ?? 0,
    paymentMethod: m['payment_method'] as String?, notes: m['notes'] as String?,
    invoiceType: m['invoice_type'] as String? ?? 'simple');
  Map<String, dynamic> toMap() => {'id': id, 'code': code, 'customer_id': customerId, 'order_id': orderId,
    'date': date, 'total': total, 'discount': discount, 'tax': tax, 'paid': paid,
    'payment_method': paymentMethod, 'notes': notes, 'invoice_type': invoiceType};
}

// ============== خرید ==============
class Purchase {
  final int? id, supplierId; final String code, date; final String? invoiceNo, paymentMethod, notes;
  final double total, discount, tax, paid;
  Purchase({this.id, required this.code, this.supplierId, required this.date,
    this.total = 0, this.discount = 0, this.tax = 0, this.paid = 0, this.invoiceNo, this.paymentMethod, this.notes});
  factory Purchase.fromMap(Map<String, dynamic> m) => Purchase(
    id: m['id'] as int?, code: m['code'] as String, supplierId: m['supplier_id'] as int?,
    date: m['date'] as String, total: (m['total'] as num?)?.toDouble() ?? 0,
    discount: (m['discount'] as num?)?.toDouble() ?? 0, tax: (m['tax'] as num?)?.toDouble() ?? 0,
    paid: (m['paid'] as num?)?.toDouble() ?? 0, invoiceNo: m['invoice_no'] as String?,
    paymentMethod: m['payment_method'] as String?, notes: m['notes'] as String?);
  Map<String, dynamic> toMap() => {'id': id, 'code': code, 'supplier_id': supplierId, 'date': date,
    'total': total, 'discount': discount, 'tax': tax, 'paid': paid, 'invoice_no': invoiceNo,
    'payment_method': paymentMethod, 'notes': notes};
}

// ============== اعلان ==============
class AppNotification {
  final int? id; final String title; final String? body; final String type;
  final String? refType; final int? refId; final bool isRead; final int priority;
  final String date;
  AppNotification({this.id, required this.title, this.body, this.type = 'info',
    this.refType, this.refId, this.isRead = false, this.priority = 0, required this.date});
  factory AppNotification.fromMap(Map<String, dynamic> m) => AppNotification(
    id: m['id'] as int?, title: m['title'] as String, body: m['body'] as String?,
    type: m['type'] as String? ?? 'info', refType: m['ref_type'] as String?,
    refId: m['ref_id'] as int?, isRead: (m['is_read'] as int) == 1,
    priority: (m['priority'] as int?) ?? 0, date: m['date'] as String);
  Map<String, dynamic> toMap() => {'id': id, 'title': title, 'body': body, 'type': type,
    'ref_type': refType, 'ref_id': refId, 'is_read': isRead ? 1 : 0, 'priority': priority, 'date': date};
}

// ============== رویداد تقویم ==============
class CalendarEvent {
  final int? id; final String title; final String? description, time, endDate;
  final String date; final String type, status; final String? refType; final int? refId;
  final String? color;
  CalendarEvent({this.id, required this.title, this.description, required this.date,
    this.endDate, this.time, this.type = 'reminder', this.status = 'pending',
    this.refType, this.refId, this.color});
  factory CalendarEvent.fromMap(Map<String, dynamic> m) => CalendarEvent(
    id: m['id'] as int?, title: m['title'] as String, description: m['description'] as String?,
    date: m['date'] as String, endDate: m['end_date'] as String?, time: m['time'] as String?,
    type: m['type'] as String? ?? 'reminder', status: m['status'] as String? ?? 'pending',
    refType: m['ref_type'] as String?, refId: m['ref_id'] as int?, color: m['color'] as String?);
  Map<String, dynamic> toMap() => {'id': id, 'title': title, 'description': description, 'date': date,
    'end_date': endDate, 'time': time, 'type': type, 'status': status, 'ref_type': refType,
    'ref_id': refId, 'color': color};
}

// ============== اطلاعات فروشگاه ==============
class StoreInfo {
  final int id; final String name; final String? owner, economicCode, nationalId, postalCode, phone, mobile, address;
  final String? logoPath, signaturePath, stampPath; final double taxRate; final bool isActive;
  StoreInfo({this.id = 1, required this.name, this.owner, this.economicCode, this.nationalId, this.postalCode,
    this.phone, this.mobile, this.address, this.logoPath, this.signaturePath, this.stampPath,
    this.taxRate = 0.09, this.isActive = true});
  factory StoreInfo.fromMap(Map<String, dynamic> m) => StoreInfo(
    id: m['id'] as int? ?? 1, name: m['name'] as String, owner: m['owner'] as String?,
    economicCode: m['economic_code'] as String?, nationalId: m['national_id'] as String?,
    postalCode: m['postal_code'] as String?,
    phone: m['phone'] as String?, mobile: m['mobile'] as String?, address: m['address'] as String?,
    logoPath: m['logo_path'] as String?, signaturePath: m['signature_path'] as String?,
    stampPath: m['stamp_path'] as String?, taxRate: (m['tax_rate'] as num?)?.toDouble() ?? 0.09,
    isActive: (m['is_active'] as int?) == 1);
  Map<String, dynamic> toMap() => {'id': id, 'name': name, 'owner': owner, 'economic_code': economicCode,
    'national_id': nationalId, 'postal_code': postalCode, 'phone': phone, 'mobile': mobile, 'address': address,
    'logo_path': logoPath, 'signature_path': signaturePath, 'stamp_path': stampPath,
    'tax_rate': taxRate, 'is_active': isActive ? 1 : 0};
}

// ============== آیتم‌های سفارش/فروش/خرید (Map-based) ==============
typedef OrderItem = Map<String, dynamic>;
typedef SaleItem = Map<String, dynamic>;
typedef PurchaseItem = Map<String, dynamic>;
typedef RecipeItemMap = Map<String, dynamic>;

// ============== هزینه جاری (v13) ==============
class Expense {
  final int? id;
  final String code;
  final String category;   // rent, salary, utilities, phone, advertising, maintenance, transport, taxes, other
  final String title;
  final double amount;
  final String date;
  final String? notes;
  Expense({this.id, required this.code, required this.category, required this.title, required this.amount, required this.date, this.notes});
  factory Expense.fromMap(Map<String, dynamic> m) => Expense(
    id: m['id'] as int?,
    code: m['code'] as String? ?? '',
    category: m['category'] as String? ?? 'other',
    title: m['title'] as String? ?? '',
    amount: (m['amount'] as num?)?.toDouble() ?? 0,
    date: m['date'] as String? ?? '',
    notes: m['notes'] as String?,
  );
  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'code': code, 'category': category, 'title': title,
    'amount': amount, 'date': date, 'notes': notes,
  };
}
