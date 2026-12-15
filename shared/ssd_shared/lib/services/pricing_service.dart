import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/bill_model.dart';
import '../models/delivery_model.dart';
import '../models/price_model.dart';
import '../models/subscription_model.dart';

/// Thrown by [PricingService.setNewRate] or [PricingService.generateBill]
/// when the request is invalid.
class PricingException implements Exception {
  PricingException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Date-effective pricing & billing calculation logic.
/// Runs on-device inside the Admin app (no Cloud Functions – see Requirements §2.4).
/// Built in Phase 3 (price lookup) and Phase 7 (full bill generation).
class PricingService {
  PricingService({FirebaseFirestore? firestore})
      : _firestoreOverride = firestore;

  static const String _priceList = 'priceList';
  static const String _deliveries = 'deliveries';
  static const String _bills = 'bills';
  static const List<String> _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec', //
  ];

  final FirebaseFirestore? _firestoreOverride;

  FirebaseFirestore get _db => _firestoreOverride ?? FirebaseFirestore.instance;

  /// Live list of every price record (all milk types), newest first.
  Stream<List<PriceModel>> watchPrices() {
    return _db.collection(_priceList).snapshots().map((snap) {
      final prices = [
        for (final doc in snap.docs) PriceModel.fromFirestore(doc),
      ];
      prices.sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom));
      return prices;
    });
  }

  /// All price records for one milk type + [grade], oldest first (see
  /// [PriceModel.grade] — grades price completely independently of each
  /// other, the same way milk types always have). Filtered by equality only,
  /// so no composite Firestore index is needed.
  Future<List<PriceModel>> pricesFor(MilkType milkType,
      {String grade = PriceModel.defaultGrade}) async {
    // Filter the grade here, not in the query: records saved before grades
    // existed have no `grade` field, and Firestore's equality filter would
    // silently skip them, pricing those deliveries at 0.
    final snap = await _db
        .collection(_priceList)
        .where('milkType', isEqualTo: milkType.name)
        .get();
    final prices = [
      for (final doc in snap.docs)
        if (PriceModel.fromFirestore(doc).grade == grade)
          PriceModel.fromFirestore(doc),
    ];
    prices.sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));
    return prices;
  }

  /// Every grade currently defined for [milkType] (from existing price
  /// records), [PriceModel.defaultGrade] first if present, then
  /// alphabetically. Used to populate grade pickers in the UI — Admin sets
  /// up a grade by giving it its first rate on the Prices screen, then
  /// assigns it to customers from this list.
  Future<List<String>> gradesFor(MilkType milkType) async {
    final snap = await _db
        .collection(_priceList)
        .where('milkType', isEqualTo: milkType.name)
        .get();
    return gradesFromPriceList(
        milkType, [for (final doc in snap.docs) PriceModel.fromFirestore(doc)]);
  }

  /// Pure version of [gradesFor] over an already-fetched price list (e.g. one
  /// screens already hold via [watchPrices]), so callers with a live stream
  /// don't need a second Firestore round-trip just to list grades.
  static List<String> gradesFromPriceList(
      MilkType milkType, List<PriceModel> prices) {
    final grades = {
      for (final p in prices)
        if (p.milkType == milkType) p.grade,
    }.toList()
      ..sort((a, b) {
        if (a == PriceModel.defaultGrade) return -1;
        if (b == PriceModel.defaultGrade) return 1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    return grades;
  }

  /// The rate per litre that was in effect for [milkType] + [grade] on
  /// [date], or null if no price had started by then.
  Future<double?> rateEffectiveOn(MilkType milkType, DateTime date,
      {String grade = PriceModel.defaultGrade}) async {
    return rateFor(await pricesFor(milkType, grade: grade), date)?.ratePerLitre;
  }

  /// Pure lookup over an already-fetched price list: the record covering
  /// [date], or null. Use this when pricing many dates (e.g. a bill) so the
  /// list is fetched once.
  static PriceModel? rateFor(List<PriceModel> prices, DateTime date) {
    for (final price in prices) {
      if (price.coversDate(date)) return price;
    }
    return null;
  }

  /// Adds a new rate for [milkType] + [grade] starting [effectiveFrom], and
  /// closes that (milk type, grade) pair's currently open record with an
  /// `effectiveTo` of the day before (Requirements §4.5). Every other grade's
  /// history — including other grades of the same milk type — is untouched.
  /// Existing records are never otherwise edited. Passing a [grade] with no
  /// existing records defines a brand-new grade.
  ///
  /// [effectiveFrom] must be later than this grade's latest record's start
  /// (otherwise it would rewrite history). Throws [PricingException] if not,
  /// or if [ratePerLitre] isn't positive.
  Future<void> setNewRate({
    required MilkType milkType,
    String grade = PriceModel.defaultGrade,
    required double ratePerLitre,
    required DateTime effectiveFrom,
    required String changedBy,
    String changedByName = '',
  }) async {
    if (!(ratePerLitre > 0)) {
      throw PricingException('Enter a rate above 0.');
    }
    final from = PriceModel.dateOnly(effectiveFrom);
    final existing = await pricesFor(milkType, grade: grade);
    final open = existing.where((p) => p.effectiveTo == null).toList();
    final latest = existing.isEmpty ? null : existing.last;
    if (latest != null && !from.isAfter(latest.effectiveFrom)) {
      throw PricingException(
          'The new rate must start after the current rate started on '
          '${_format(latest.effectiveFrom)}. Past price records are never '
          'edited.');
    }

    final batch = _db.batch();
    final dayBefore = DateTime(from.year, from.month, from.day - 1);
    for (final record in open) {
      batch.update(_db.collection(_priceList).doc(record.id), {
        'effectiveTo': PriceModel.dayToTimestamp(dayBefore),
      });
    }
    batch.set(_db.collection(_priceList).doc(_idFor(milkType, grade, from)), {
      ...PriceModel(
        id: '',
        milkType: milkType,
        grade: grade,
        ratePerLitre: ratePerLitre,
        effectiveFrom: from,
        changedBy: changedBy,
        changedByName: changedByName,
      ).toMap(),
      'changedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  /// Generates (or refreshes) [customerId]'s bill for [periodFrom]–[periodTo]
  /// (Requirements §4.6): sums every `delivered`-status delivery in that
  /// range at the rate already stored on it (Phase 6 stamps each delivery
  /// with the rate effective that day, per the worked example in
  /// Requirements §9), and carries forward the previous period's unpaid
  /// balance as `previousDue`.
  ///
  /// Uses a deterministic id per customer + period, so calling this again for
  /// the same period (e.g. after a late delivery mark) recomputes the totals
  /// in place rather than creating a duplicate bill — but preserves whatever
  /// has already been paid against it (`amountPaid`), so re-generating never
  /// erases a recorded payment.
  Future<BillModel> generateBill({
    required String customerId,
    required DateTime periodFrom,
    required DateTime periodTo,
  }) async {
    final from = PriceModel.dateOnly(periodFrom);
    final to = PriceModel.dateOnly(periodTo);
    if (to.isBefore(from)) {
      throw PricingException('The billing period\'s end date must be on or '
          'after its start date.');
    }

    final deliverySnap = await _db
        .collection(_deliveries)
        .where('customerId', isEqualTo: customerId)
        .get();
    final totalAmount = [
      for (final doc in deliverySnap.docs) DeliveryModel.fromFirestore(doc),
    ]
        .where((d) =>
            d.status == DeliveryStatus.delivered &&
            !d.date.isBefore(from) &&
            !d.date.isAfter(to))
        .fold<double>(0, (sum, d) => sum + d.amount);

    final billSnap = await _db
        .collection(_bills)
        .where('customerId', isEqualTo: customerId)
        .get();
    final bills = [
      for (final doc in billSnap.docs) BillModel.fromFirestore(doc)
    ];
    final priorBills = bills.where((b) => b.periodTo.isBefore(from)).toList()
      ..sort((a, b) => b.periodTo.compareTo(a.periodTo));
    final previousDue = priorBills.isEmpty ? 0.0 : priorBills.first.netPayable;

    final id = billIdFor(customerId, from, to);
    // Re-generating an existing bill must never erase a payment already
    // recorded against it.
    final existing = bills.where((b) => b.id == id).toList();
    final amountPaid = existing.isEmpty ? 0.0 : existing.single.amountPaid;

    final bill = BillModel(
      id: id,
      customerId: customerId,
      periodFrom: from,
      periodTo: to,
      totalAmount: totalAmount,
      previousDue: previousDue,
      amountPaid: amountPaid,
      netPayable: totalAmount + previousDue - amountPaid,
    );
    await _db.collection(_bills).doc(id).set({
      ...bill.toMap(),
      'generatedAt': FieldValue.serverTimestamp(),
    });
    return bill;
  }

  /// Closes any extra "open" (no `effectiveTo`) price record for the same
  /// milk type + grade, keeping only the one with the latest `effectiveFrom`
  /// as current. This can only happen from the same root cause as
  /// [PricingService.pricesFor]'s old bug (see
  /// `DeliveryPlanningService.repriceZeroRateDeliveries`): a record
  /// `setNewRate` couldn't find, so never closed. Each closed record's
  /// `effectiveTo` becomes the day before the next-earliest open record for
  /// that pair, so no gap or overlap is introduced. Returns how many records
  /// were closed.
  ///
  /// Does not change any rate, and never touches a record that already has an
  /// `effectiveTo` — only a genuine duplicate "current" record is affected.
  Future<int> closeDuplicateOpenPrices() async {
    final snap = await _db.collection(_priceList).get();
    final all = [for (final doc in snap.docs) PriceModel.fromFirestore(doc)];
    final groups = <String, List<PriceModel>>{};
    for (final p in all) {
      if (p.effectiveTo != null) continue;
      groups.putIfAbsent('${p.milkType.name}|${p.grade}', () => []).add(p);
    }

    final batch = _db.batch();
    var closed = 0;
    for (final group in groups.values) {
      if (group.length < 2) continue;
      group.sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));
      for (var i = 0; i < group.length - 1; i++) {
        final dayBefore = PriceModel.dateOnly(group[i + 1].effectiveFrom)
            .subtract(const Duration(days: 1));
        batch.update(_db.collection(_priceList).doc(group[i].id),
            {'effectiveTo': PriceModel.dayToTimestamp(dayBefore)});
        closed++;
      }
    }
    if (closed > 0) await batch.commit();
    return closed;
  }

  /// Re-generates every existing bill from the current `deliveries`, oldest
  /// period first per customer so each bill's `previousDue` picks up an
  /// earlier bill's corrected total. Use after correcting delivery rates (see
  /// [DeliveryPlanningService.repriceZeroRateDeliveries]) so reports that read
  /// `bills` (Outstanding dues, Collection) aren't left showing stale amounts.
  /// Never erases a recorded payment — see [generateBill]. Returns how many
  /// bills were regenerated.
  Future<int> regenerateAllBills() async {
    final snap = await _db.collection(_bills).get();
    final bills = [for (final doc in snap.docs) BillModel.fromFirestore(doc)]
      ..sort((a, b) {
        final byCustomer = a.customerId.compareTo(b.customerId);
        return byCustomer != 0
            ? byCustomer
            : a.periodFrom.compareTo(b.periodFrom);
      });
    for (final b in bills) {
      await generateBill(
          customerId: b.customerId,
          periodFrom: b.periodFrom,
          periodTo: b.periodTo);
    }
    return bills.length;
  }

  /// Re-generates one customer's **existing** bills affected by a change to
  /// their delivery on [changedDay]: the bill whose period contains that day,
  /// plus every later bill, because each bill's `previousDue` carries the
  /// earlier one's total forward. Oldest first, so the chain stays right.
  /// Never creates a new bill and never erases a recorded payment (see
  /// [generateBill]). Called after Admin changes a day (quantity, status,
  /// skip) so the bill always matches the delivery list. Returns how many
  /// bills were re-generated.
  Future<int> refreshBills(String customerId, DateTime changedDay) async {
    final day = PriceModel.dateOnly(changedDay);
    final snap = await _db
        .collection(_bills)
        .where('customerId', isEqualTo: customerId)
        .get();
    final affected = [
      for (final doc in snap.docs) BillModel.fromFirestore(doc),
    ].where((b) => !PriceModel.dateOnly(b.periodTo).isBefore(day)).toList()
      ..sort((a, b) => a.periodFrom.compareTo(b.periodFrom));
    for (final b in affected) {
      await generateBill(
          customerId: customerId,
          periodFrom: b.periodFrom,
          periodTo: b.periodTo);
    }
    return affected.length;
  }

  /// The deterministic id [generateBill] uses for a customer + period, exposed
  /// so callers can check whether a bill already exists before generating
  /// (e.g. to decide whether to notify the customer only on first generation).
  static String billIdFor(String customerId, DateTime from, DateTime to) =>
      '${customerId}_${_ymd(from)}_${_ymd(to)}';

  static String _ymd(DateTime d) => '${d.year}'
      '${d.month.toString().padLeft(2, '0')}'
      '${d.day.toString().padLeft(2, '0')}';

  /// Deterministic id so the same milk type + grade + start date can never be
  /// duplicated.
  static String _idFor(MilkType type, String grade, DateTime from) =>
      '${type.name}_${_slug(grade)}_${from.year}'
      '${from.month.toString().padLeft(2, '0')}'
      '${from.day.toString().padLeft(2, '0')}';

  /// A Firestore-doc-id-safe version of a grade name.
  static String _slug(String grade) => grade
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  static String _format(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}-${_months[d.month - 1]}-${d.year}';
}
