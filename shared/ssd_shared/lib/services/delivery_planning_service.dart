import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/customer_model.dart';
import '../models/delivery_exception_model.dart';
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
      final milk = MilkType.values.firstWhere((t) => t.name == data['milkType'],
          orElse: () => MilkType.cow);
      final grade = data['grade'] as String? ?? PriceModel.defaultGrade;
      final date = data['date'] as Timestamp?;
      if (date == null) continue;
      final key = '${milk.name}|$grade';
      final prices = priceCache[key] ??=
          await pricingService.pricesFor(milk, grade: grade);
      final rate =
          PricingService.rateFor(prices, PriceModel.dayFromTimestamp(date))
              ?.ratePerLitre;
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
  ///
  /// Also runs [syncDeliveries] over the same range first, so rows that
  /// already exist pick up any change to the customer (quantity, milk type,
  /// grade, delivery boy, deactivation). [today] is only for tests.
  Future<int> generateDeliveries({
    required DateTime from,
    required DateTime to,
    CustomerModel? customer,
    DateTime? today,
  }) async {
    // Customers with no delivery boy (or one who was deactivated or deleted)
    // go to the default one first, so they get rows at all.
    final assigned = await assignDefaultDeliveryBoy(customer == null
        ? await firestoreService.getAllCustomers()
        : [customer]);
    final customers = assigned.customers;
    await syncDeliveries(
        from: from,
        to: to,
        customer: customer == null ? null : customers.single,
        today: today);
    final first = PriceModel.dateOnly(from);
    final last = PriceModel.dateOnly(to);
    final now = PriceModel.dateOnly(today ?? DateTime.now());
    // Everyone: one date-range read of the rows that already exist, instead
    // of one read per planned row (this runs for a week at a time).
    final existing = customer == null ? await _existingIds(first, last) : null;
    final priceCache = <String, List<PriceModel>>{};

    final toCreate = <DeliveryModel>[];
    for (final c in customers) {
      if (!c.active || c.assignedDeliveryBoyId == null) continue;
      final subscriptions = await firestoreService.getSubscriptions(c.id);
      if (subscriptions.isEmpty) continue;
      final exceptions = await firestoreService.watchExceptions(c.id).first;

      for (var day = first;
          !day.isAfter(last);
          day =
              PriceModel.dateOnly(DateTime(day.year, day.month, day.day + 1))) {
        final plan = plannedDeliveriesForDate(
          subscriptions: subscriptions,
          exceptions: exceptions,
          date: day,
        );
        for (final item in plan) {
          final id = DeliveryModel.idFor(c.id, day, item.milkType, item.slot);
          // Already generated or already marked: leave it.
          if (existing != null) {
            if (existing.contains(id)) continue;
          } else if ((await _db.collection(_deliveries).doc(id).get()).exists) {
            continue;
          }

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
            status:
                item.skipped ? DeliveryStatus.skipped : DeliveryStatus.pending,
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

    // A customer just moved to the default delivery boy: their earlier
    // unmarked rows (still under the old boy, or flagged removed for having
    // none) follow, and the last [backfillDays] days are filled in so they
    // show on the boy's history too.
    for (final c in assigned.reassigned) {
      if (!c.active) continue;
      await refreshCustomer(c.id, today: now);
      await generateDeliveries(
          from: _daysBefore(now, backfillDays - 1),
          to: now,
          customer: c,
          today: now);
    }
    return toCreate.length;
  }

  /// How many days, today included, are filled in when a customer gets a
  /// delivery boy, and when the Admin app starts ([generateRecentDeliveries]).
  /// Matches the Delivery Boy App's 7-day summary.
  static const int backfillDays = 7;

  static DateTime _daysBefore(DateTime day, int days) =>
      PriceModel.dateOnly(DateTime(day.year, day.month, day.day - days));

  /// Creates any missing rows for the last [backfillDays] days, today
  /// included, for every customer. Run when the Admin app starts, so the
  /// delivery boy's list for today exists even if Admin never opens Delivery
  /// tracking, and a day Admin missed is filled in afterwards.
  Future<int> generateRecentDeliveries({DateTime? today}) {
    final now = PriceModel.dateOnly(today ?? DateTime.now());
    return generateDeliveries(
        from: _daysBefore(now, backfillDays - 1), to: now, today: now);
  }

  /// Ids of every `deliveries` row dated [first]–[last], removed ones
  /// included (they exist, so they are not made again).
  Future<Set<String>> _existingIds(DateTime first, DateTime last) async {
    final snap = await _db
        .collection(_deliveries)
        .where('date', isGreaterThanOrEqualTo: PriceModel.dayToTimestamp(first))
        .where('date', isLessThanOrEqualTo: PriceModel.dayToTimestamp(last))
        .get();
    return {for (final doc in snap.docs) doc.id};
  }

  /// Gives every customer in [customers] with no delivery boy, or one who is
  /// no longer an active delivery boy (deactivated or deleted), the default
  /// one ([FirestoreService.defaultDeliveryBoyId]: the only active delivery
  /// boy). Saved on the customer, so it stays until Admin changes it on
  /// Add/Edit customer, and the delivery boy can open the customer's details.
  /// With no or several active delivery boys nothing changes. Returns the
  /// customers as they are now, and the ones that changed.
  Future<({List<CustomerModel> customers, List<CustomerModel> reassigned})>
      assignDefaultDeliveryBoy(List<CustomerModel> customers) async {
    if (customers.isEmpty)
      return (customers: customers, reassigned: const <CustomerModel>[]);
    final boy = await firestoreService.defaultDeliveryBoyId();
    if (boy == null) {
      return (customers: customers, reassigned: const <CustomerModel>[]);
    }
    final updated = <CustomerModel>[];
    final reassigned = <CustomerModel>[];
    for (final c in customers) {
      if (c.assignedDeliveryBoyId == boy) {
        updated.add(c);
      } else {
        // With one active delivery boy, any other id is unset, deactivated
        // or deleted.
        final moved = c.withDeliveryBoy(boy);
        updated.add(moved);
        reassigned.add(moved);
      }
    }
    for (var i = 0; i < reassigned.length; i += _batchSize) {
      final batch = _db.batch();
      for (final c in reassigned.skip(i).take(_batchSize)) {
        batch.update(_db.collection('customers').doc(c.id),
            {'assignedDeliveryBoyId': boy});
      }
      await batch.commit();
    }
    return (customers: updated, reassigned: reassigned);
  }

  /// Call after anything about one customer changes (saved on Add/Edit,
  /// deactivated or reactivated, a request approved, a day changed in the
  /// calendar). Re-reads the customer, syncs every row from today onward that
  /// was already made for them, and creates today's missing rows, so the
  /// delivery boy's list is right straight away rather than only after Admin
  /// next opens Delivery tracking. A deleted customer is left to the next
  /// tracking refresh, which flags their rows as removed.
  Future<void> refreshCustomer(String customerId, {DateTime? today}) async {
    final saved = await firestoreService.getCustomer(customerId);
    if (saved == null) return;
    final assigned = await assignDefaultDeliveryBoy([saved]);
    final customer = assigned.customers.single;
    final now = PriceModel.dateOnly(today ?? DateTime.now());
    // A subscription has one quantity for its whole span, from its start
    // date. So an edit (e.g. 7 L → 6 L, start 1 Dec) also applies to earlier
    // days that nobody has marked yet, not just from today.
    final subs = await firestoreService.getSubscriptions(customerId);
    var from = now;
    // Deactivating (or losing the delivery boy) only takes effect from
    // today: earlier days are not hidden.
    final followsPlan =
        customer.active && customer.assignedDeliveryBoyId != null;
    for (final s in followsPlan ? subs : const <SubscriptionModel>[]) {
      final start = PriceModel.dateOnly(s.startDate);
      if (start.isBefore(from)) from = start;
    }
    await syncDeliveries(
      from: from,
      to: PriceModel.dateOnly(DateTime(now.year + 1, now.month, now.day)),
      customer: customer,
      today: now,
      includePast: true,
    );
    // Just given the default delivery boy: fill in the last few days too.
    await generateDeliveries(
        from: assigned.reassigned.isEmpty
            ? now
            : _daysBefore(now, backfillDays - 1),
        to: now,
        customer: customer,
        today: now);
  }

  /// Brings rows that already exist in line with each customer's current
  /// setup. Without this, a row made earlier in the day kept the old quantity,
  /// milk type or delivery boy, and a deactivated customer stayed on the list.
  ///
  /// Only rows from [today] onward (within [from]–[to]; with [includePast],
  /// from [from] itself) that still follow the plan are touched: status
  /// pending or skipped, never marked by anyone (`markedAt` empty) and not
  /// corrected by Admin (`adminEdited`, see [FirestoreService.saveDelivery]).
  /// Delivered / not-delivered rows are history and stay exactly as they are.
  /// [refreshCustomer] passes [includePast] from the subscription start date,
  /// so a quantity edit also reaches earlier days nobody has marked yet.
  ///
  /// Nothing is deleted. A row that no longer belongs on the list (customer
  /// deactivated, deleted or without a delivery boy, or the milk line is no
  /// longer subscribed) is flagged `removed` (status skipped, quantity 0, a
  /// remark saying why), which hides it from every list. If the customer is
  /// set up again, the same row is restored. Returns how many rows changed.
  Future<int> syncDeliveries({
    required DateTime from,
    required DateTime to,
    CustomerModel? customer,
    DateTime? today,
    bool includePast = false,
  }) async {
    final now = PriceModel.dateOnly(today ?? DateTime.now());
    var first = PriceModel.dateOnly(from);
    if (!includePast && first.isBefore(now)) first = now;
    final last = PriceModel.dateOnly(to);
    if (first.isAfter(last)) return 0;

    // One customer: all their rows (single-field query, matches the rules).
    // Everyone: a single date-range query. Neither needs a composite index.
    Query<Map<String, dynamic>> query = _db.collection(_deliveries);
    query = customer != null
        ? query.where('customerId', isEqualTo: customer.id)
        : query
            .where('date',
                isGreaterThanOrEqualTo: PriceModel.dayToTimestamp(first))
            .where('date',
                isLessThanOrEqualTo: PriceModel.dayToTimestamp(last));
    final snap = await query.get();
    final rows = [
      for (final doc in snap.docs)
        if (_followsPlan(doc.data(), first, last)) doc,
    ];
    if (rows.isEmpty) return 0;

    final customers = customer != null
        ? {customer.id: customer}
        : {for (final c in await firestoreService.getAllCustomers()) c.id: c};
    final subsCache = <String, List<SubscriptionModel>>{};
    final exceptionsCache = <String, List<DeliveryExceptionModel>>{};
    final priceCache = <String, List<PriceModel>>{};
    final updates =
        <DocumentReference<Map<String, dynamic>>, Map<String, dynamic>>{};

    for (final doc in rows) {
      final row = DeliveryModel.fromFirestore(doc);
      final c = customers[row.customerId];
      String? removedBecause;
      PlannedDelivery? item;
      if (c == null) {
        removedBecause = 'customer deleted';
      } else if (!c.active) {
        removedBecause = 'customer deactivated';
      } else if (c.assignedDeliveryBoyId == null) {
        removedBecause = 'no delivery boy assigned';
      } else {
        final subs =
            subsCache[c.id] ??= await firestoreService.getSubscriptions(c.id);
        final exceptions = exceptionsCache[c.id] ??=
            await firestoreService.watchExceptions(c.id).first;
        item = plannedDeliveriesForDate(
          subscriptions: subs,
          exceptions: exceptions,
          date: row.date,
        )
            .where((p) => p.milkType == row.milkType && p.slot == row.timeSlot)
            .firstOrNull;
      }

      final Map<String, dynamic> want;
      if (c == null || item == null) {
        want = {
          'status': DeliveryStatus.skipped.name,
          'quantityLitres': 0,
          'removed': true,
          'remark': 'Removed from list: ${removedBecause ?? 'milk changed'}',
        };
      } else {
        final cacheKey = '${item.milkType.name}|${item.grade}';
        final prices = priceCache[cacheKey] ??=
            await pricingService.pricesFor(item.milkType, grade: item.grade);
        want = {
          'status':
              (item.skipped ? DeliveryStatus.skipped : DeliveryStatus.pending)
                  .name,
          'quantityLitres': item.skipped ? 0 : item.quantityLitres,
          'grade': item.grade,
          'rateApplied':
              PricingService.rateFor(prices, row.date)?.ratePerLitre ?? 0,
          'deliveryBoyId': c.assignedDeliveryBoyId,
          'removed': false,
          'remark': null,
        };
      }
      final data = doc.data();
      if (want.entries.any((e) => !_same(data[e.key], e.value))) {
        updates[doc.reference] = want;
      }
    }

    final refs = updates.keys.toList();
    for (var i = 0; i < refs.length; i += _batchSize) {
      final batch = _db.batch();
      for (final ref in refs.skip(i).take(_batchSize)) {
        batch.update(ref, updates[ref]!);
      }
      await batch.commit();
    }
    return refs.length;
  }

  /// A row the sync may update: dated within [first]–[last], not yet marked
  /// by anyone, and not corrected by Admin.
  static bool _followsPlan(
      Map<String, dynamic> data, DateTime first, DateTime last) {
    final date = data['date'] as Timestamp?;
    if (date == null) return false;
    final day = PriceModel.dayFromTimestamp(date);
    if (day.isBefore(first) || day.isAfter(last)) return false;
    final status = data['status'] as String?;
    return data['markedAt'] == null &&
        data['adminEdited'] != true &&
        (status == null ||
            status == DeliveryStatus.pending.name ||
            status == DeliveryStatus.skipped.name);
  }

  /// Field equality that treats 1 and 1.0 as equal, and a missing `removed`
  /// as false.
  static bool _same(Object? stored, Object? wanted) {
    if (stored is num && wanted is num) {
      return stored.toDouble() == wanted.toDouble();
    }
    if (wanted == false && stored == null) return true;
    return stored == wanted;
  }
}
