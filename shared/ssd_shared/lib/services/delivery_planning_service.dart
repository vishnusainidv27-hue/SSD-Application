import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/customer_model.dart';
import '../models/delivery_model.dart';
import '../models/subscription_model.dart';
import '../models/price_model.dart';
import '../utils/delivery_planner.dart';
import 'firestore_service.dart';
import 'pricing_service.dart';

/// Turns each active, delivery-boy-assigned customer's subscription (plus any
/// approved exception) into `deliveries` rows, so the Delivery Boy App has a
/// worklist and Admin's tracking dashboard has something to query. Runs
/// client-side inside the Admin app (Requirements §2.4 — no Cloud Functions),
/// triggered by Admin opening the Delivery Tracking screen (or tapping
/// Refresh), or by saving a customer whose milk start date is in the past
/// (see [generateDeliveries]), rather than a midnight cron, since Spark has none.
///
/// Idempotent: a customer + date + milk type that already has a `deliveries`
/// doc (already generated, or already marked) is left untouched — this never
/// overwrites a real mark back to pending.
class DeliveryPlanningService {
  DeliveryPlanningService({
    required this.firestoreService,
    required this.pricingService,
    FirebaseFirestore? firestore,
  }) : _firestoreOverride = firestore;

  final FirestoreService firestoreService;
  final PricingService pricingService;
  final FirebaseFirestore? _firestoreOverride;

  static const String _deliveries = 'deliveries';
  static const int _batchSize = 400; // stay under Firestore's 500-op limit

  FirebaseFirestore get _db => _firestoreOverride ?? FirebaseFirestore.instance;

  /// Generates [date]'s `deliveries` rows for every active customer who has
  /// an assigned delivery boy. Returns how many new rows were created.
  Future<int> generateDeliveriesForDate(DateTime date) =>
      generateDeliveries(from: date, to: date);

  /// Fixes delivery rows saved with a rate of 0 (made before the price could be
  /// read — see [PricingService.pricesFor]). Each is re-priced at the rate
  /// effective on its own date. Rows with no price on their date stay at 0,
  /// which is correct when no rate was set yet. Returns how many were fixed.
  Future<int> repriceZeroRateDeliveries() async {
    final snap = await _db
        .collection(_deliveries)
        .where('rateApplied', isEqualTo: 0)
        .get();
    final priceCache = <String, List<PriceModel>>{};
    final toFix = <DocumentReference<Map<String, dynamic>>, double>{};
    for (final doc in snap.docs) {
      final data = doc.data();
      final milk = MilkType.values.firstWhere(
          (t) => t.name == data['milkType'],
          orElse: () => MilkType.cow);
      final grade = data['grade'] as String? ?? PriceModel.defaultGrade;
      final date = data['date'] as Timestamp?;
      if (date == null) continue;
      final key = '${milk.name}|$grade';
      final prices = priceCache[key] ??=
          await pricingService.pricesFor(milk, grade: grade);
      final rate = PricingService.rateFor(
          prices, PriceModel.dayFromTimestamp(date))?.ratePerLitre;
      if (rate != null && rate > 0) toFix[doc.reference] = rate;
    }

    final refs = toFix.keys.toList();
    for (var i = 0; i < refs.length; i += _batchSize) {
      final batch = _db.batch();
      for (final ref in refs.skip(i).take(_batchSize)) {
        batch.update(ref, {'rateApplied': toFix[ref]});
      }
      await batch.commit();
    }
    return refs.length;
  }

  /// Generates `deliveries` rows for every day from [from] to [to] (both
  /// inclusive). Pass [customer] to limit it to one customer — used when Admin
  /// sets a milk start date in the past, so that customer's earlier days exist
  /// to be marked and billed. Returns how many new rows were created.
  ///
  /// Each row is priced at the rate effective on its own day, so a backdated
  /// start is billed at the historical rate, not today's.
  Future<int> generateDeliveries({
    required DateTime from,
    required DateTime to,
    CustomerModel? customer,
  }) async {
    final first = PriceModel.dateOnly(from);
    final last = PriceModel.dateOnly(to);
    final customers =
        customer == null ? await firestoreService.getAllCustomers() : [customer];
    final priceCache = <String, List<PriceModel>>{};

    final toCreate = <DeliveryModel>[];
    for (final c in customers) {
      if (!c.active || c.assignedDeliveryBoyId == null) continue;
      final subscriptions = await firestoreService.getSubscriptions(c.id);
      if (subscriptions.isEmpty) continue;
      final exceptions = await firestoreService.watchExceptions(c.id).first;

      for (var day = first;
          !day.isAfter(last);
          day = PriceModel.dateOnly(DateTime(day.year, day.month, day.day + 1))) {
        final plan = plannedDeliveriesForDate(
          subscriptions: subscriptions,
          exceptions: exceptions,
          date: day,
        );
        for (final item in plan) {
          final id = DeliveryModel.idFor(c.id, day, item.milkType, item.slot);
          final exists = await _db.collection(_deliveries).doc(id).get();
          if (exists.exists) continue; // already generated or already marked

          final cacheKey = '${item.milkType.name}|${item.grade}';
          final prices = priceCache[cacheKey] ??=
              await pricingService.pricesFor(item.milkType, grade: item.grade);
          final rate = PricingService.rateFor(prices, day)?.ratePerLitre ?? 0;

          toCreate.add(DeliveryModel(
            customerId: c.id,
            date: day,
            milkType: item.milkType,
            grade: item.grade,
            quantityLitres: item.skipped ? 0 : item.quantityLitres,
            rateApplied: rate,
            status: item.skipped
                ? DeliveryStatus.skipped
                : DeliveryStatus.pending,
            deliveryBoyId: c.assignedDeliveryBoyId,
            timeSlot: item.slot,
          ));
        }
      }
    }

    for (var i = 0; i < toCreate.length; i += _batchSize) {
      final batch = _db.batch();
      for (final d in toCreate.skip(i).take(_batchSize)) {
        batch.set(_db.collection(_deliveries).doc(d.id), d.toMap());
      }
      await batch.commit();
    }
    return toCreate.length;
  }
}
