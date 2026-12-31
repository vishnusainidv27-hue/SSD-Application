import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/delivery_planner.dart';
import '../models/bill_model.dart';
import '../models/customer_model.dart';
import '../models/delivery_boy_model.dart';
import '../models/delivery_exception_model.dart';
import '../models/delivery_model.dart';
import '../models/delivery_slot.dart';
import '../models/notification_model.dart';
import '../models/payment_model.dart';
import '../models/price_model.dart';
import '../models/shift_request_model.dart';
import '../models/subscription_model.dart';
import '../models/user_account_model.dart';

/// Generic Firestore read/write helpers shared by all apps.
/// Extended in every phase as new collections are introduced.
///
/// Phase 2 adds customer + subscription CRUD (Admin only — enforced by the
/// Firestore rules).
class FirestoreService {
  FirestoreService({FirebaseFirestore? firestore})
      : _firestoreOverride = firestore;

  static const String _customers = 'customers';
  static const String _subscriptions = 'subscriptions';
  static const String _users = 'users';
  static const String _exceptions = 'deliveryExceptions';
  static const String _deliveries = 'deliveries';
  static const String _bills = 'bills';
  static const String _notifications = 'notifications';
  static const String _deliveryBoyRole = 'deliveryBoy';
  static const String _payments = 'payments';
  static const String _shiftRequests = 'shiftRequests';

  final FirebaseFirestore? _firestoreOverride;

  // Resolved lazily so constructing the service never requires Firebase to be
  // initialised yet.
  FirebaseFirestore get _db => _firestoreOverride ?? FirebaseFirestore.instance;

  // ---------------------------------------------------------------- customers

  /// Live list of all customers, ordered by name. Search/filters are applied
  /// client-side (the customer base is hundreds, not millions, and Firestore
  /// has no substring search).
  Stream<List<CustomerModel>> watchCustomers() {
    return _db.collection(_customers).orderBy('name').snapshots().map(
          (snap) =>
              [for (final doc in snap.docs) CustomerModel.fromFirestore(doc)],
        );
  }

  Future<CustomerModel?> getCustomer(String id) async {
    final doc = await _db.collection(_customers).doc(id).get();
    return doc.exists ? CustomerModel.fromFirestore(doc) : null;
  }

  /// Customers assigned to [deliveryBoyId]. A single equality filter on
  /// `assignedDeliveryBoyId`, which is exactly what the Firestore rule lets a
  /// delivery boy list.
  Query<Map<String, dynamic>> _customersForDeliveryBoyQuery(
          String deliveryBoyId) =>
      _db
          .collection(_customers)
          .where('assignedDeliveryBoyId', isEqualTo: deliveryBoyId);

  /// One-shot read of [_customersForDeliveryBoyQuery] — used to build the
  /// delivery boy's day and the Bottle packing sheet. Asks the server
  /// explicitly: the Delivery Boy App keeps a live listener on this same
  /// query, and a plain get() can then be answered from that listener's
  /// local copy, which was seen to lag (a customer added or switched off did
  /// not show on refresh). Falls back to the local copy when offline.
  Future<List<CustomerModel>> getCustomersForDeliveryBoy(
      String deliveryBoyId) async {
    final query = _customersForDeliveryBoyQuery(deliveryBoyId);
    QuerySnapshot<Map<String, dynamic>> snap;
    try {
      snap = await query.get(const GetOptions(source: Source.server));
    } on FirebaseException catch (e) {
      if (e.code != 'unavailable') rethrow;
      snap = await query.get(const GetOptions(source: Source.cache));
    }
    return [for (final doc in snap.docs) CustomerModel.fromFirestore(doc)];
  }

  /// Live version of [getCustomersForDeliveryBoy], so the Delivery Boy App's
  /// list shows a changed address or name straight away.
  Stream<List<CustomerModel>> watchCustomersForDeliveryBoy(
          String deliveryBoyId) =>
      _customersForDeliveryBoyQuery(deliveryBoyId).snapshots().map((snap) =>
          [for (final doc in snap.docs) CustomerModel.fromFirestore(doc)]);

  /// Live view of one customer, e.g. so the Customer App shows a new shift
  /// as soon as Admin approves it.
  Stream<CustomerModel?> watchCustomer(String id) => _db
      .collection(_customers)
      .doc(id)
      .snapshots()
      .map((doc) => doc.exists ? CustomerModel.fromFirestore(doc) : null);

  /// One-shot read of every customer — used by [DeliveryPlanningService],
  /// which needs the whole list rather than a live view.
  Future<List<CustomerModel>> getAllCustomers() async {
    final snap = await _db.collection(_customers).get();
    return [for (final doc in snap.docs) CustomerModel.fromFirestore(doc)];
  }

  /// Subscriptions for one customer (one doc per milk type).
  Future<List<SubscriptionModel>> getSubscriptions(String customerId) async {
    final snap = await _db
        .collection(_subscriptions)
        .where('customerId', isEqualTo: customerId)
        .get();
    return [for (final doc in snap.docs) SubscriptionModel.fromFirestore(doc)];
  }

  /// Ids of customers with an active subscription for [milkType] at [grade]
  /// (Admin-only pricing concept — see [PriceModel.grade]). Used to target a
  /// price-change notification precisely, since two customers on the same
  /// milk type can now be on different grades paying different rates.
  Future<List<String>> customerIdsForGrade(
      MilkType milkType, String grade) async {
    final snap = await _db
        .collection(_subscriptions)
        .where('milkType', isEqualTo: milkType.name)
        .where('grade', isEqualTo: grade)
        .where('active', isEqualTo: true)
        .get();
    return [
      for (final doc in snap.docs)
        SubscriptionModel.fromFirestore(doc).customerId,
    ];
  }

  /// Live version of [getSubscriptions], for the Customer App's own dashboard
  /// (so a plan change Admin makes shows up without a manual refresh).
  Stream<List<SubscriptionModel>> watchSubscriptions(String customerId) {
    return _db
        .collection(_subscriptions)
        .where('customerId', isEqualTo: customerId)
        .snapshots()
        .map((snap) => [
              for (final doc in snap.docs) SubscriptionModel.fromFirestore(doc)
            ]);
  }

  /// Writes the customer profile (id = the customer's Auth uid, from
  /// `AuthService.createUserAccount`) and its subscriptions in one batch.
  Future<void> createCustomer(
    CustomerModel customer,
    List<SubscriptionModel> subscriptions,
  ) {
    final batch = _db.batch();
    batch.set(_db.collection(_customers).doc(customer.id), {
      ...customer.toMap(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    for (final sub in subscriptions) {
      batch.set(_db.collection(_subscriptions).doc(sub.id), sub.toMap());
    }
    return batch.commit();
  }

  /// Updates the customer profile and syncs subscriptions: each subscription
  /// in [subscriptions] is written, and any saved subscription (milk type +
  /// slot) that is no longer in the list is removed. The name is also mirrored
  /// to `users/{id}` so both docs stay consistent.
  Future<void> updateCustomer(
    CustomerModel customer,
    List<SubscriptionModel> subscriptions,
  ) async {
    final keep = {for (final s in subscriptions) s.id};
    final saved = await getSubscriptions(customer.id);
    final batch = _db.batch();
    batch.update(_db.collection(_customers).doc(customer.id), customer.toMap());
    batch.update(
        _db.collection(_users).doc(customer.id), {'name': customer.name});
    for (final sub in subscriptions) {
      batch.set(_db.collection(_subscriptions).doc(sub.id), sub.toMap());
    }
    for (final old in saved.where((s) => !keep.contains(s.id))) {
      batch.delete(_db.collection(_subscriptions).doc(old.id));
    }
    await batch.commit();
  }

  /// A customer edits their own profile (Requirements §5.6): name, alternate
  /// number, address fields and map pin — never `mobile` (the login
  /// id), `active`, `assignedDeliveryBoyId` or `milkTypes` (subscription
  /// changes go through the Phase 5 request/approval flow, not a raw profile
  /// edit). This is a plain single-document update — unlike Admin's
  /// [updateCustomer], it doesn't touch `subscriptions` or mirror the name
  /// into `users/{id}`, since the customer can't write there and nothing
  /// customer-facing reads that mirror.
  ///
  /// The Firestore rule for `customers` independently enforces the same
  /// restriction server-side, so this is a real security boundary, not just
  /// a UI one.
  ///
  /// `shift` is left out of the write: only Admin sets a customer's shift
  /// (the Firestore rules enforce this too).
  Future<void> updateOwnProfile(CustomerModel customer) => _db
      .collection(_customers)
      .doc(customer.id)
      .update(customer.toMap()..remove('shift'));

  /// Deactivates / reactivates a customer. Writes both `customers/{id}` and
  /// `users/{id}` — the latter is what actually blocks login (client-side in
  /// AuthService and server-side in the Firestore rules' isActiveUser()).
  Future<void> setCustomerActive(String id, bool active) {
    final batch = _db.batch();
    batch.update(_db.collection(_customers).doc(id), {'active': active});
    batch.update(_db.collection(_users).doc(id), {'active': active});
    return batch.commit();
  }

  /// Live list of every login (customers, delivery boys, admins) from `users`,
  /// ordered by name, for Admin's Users screen.
  Stream<List<UserAccountModel>> watchAllUsers() {
    return _db.collection(_users).snapshots().map((snap) {
      final list = [
        for (final doc in snap.docs) UserAccountModel.fromFirestore(doc),
      ];
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    });
  }

  /// Admin-only. Changes a login's display name in `users/{uid}`. The mobile
  /// number is not editable here: it is the login id and is baked into the
  /// Firebase Auth address, so changing it means recreating the account.
  Future<void> updateUserName(String uid, String name) =>
      _db.collection(_users).doc(uid).update({'name': name.trim()});

  /// Admin-only. Activates / deactivates any login by writing `users/{uid}`
  /// (the field that blocks sign-in via the Firestore rules). For customers
  /// use [setCustomerActive], which also updates `customers/{uid}`.
  Future<void> setUserActive(String uid, bool active) =>
      _db.collection(_users).doc(uid).update({'active': active});

  /// Admin-only. The `role` on `users/{uid}`, or null if there's no profile.
  Future<String?> getUserRole(String uid) async =>
      (await _db.collection(_users).doc(uid).get()).data()?['role'] as String?;

  /// Admin-only. (Re)writes `users/{uid}` as an active customer, for a login
  /// left without a profile (see `AuthService.uidForExistingLogin`), so the
  /// customer can sign in once their customer profile is saved.
  Future<void> restoreCustomerLogin({
    required String uid,
    required String name,
    required String mobile,
  }) =>
      _db.collection(_users).doc(uid).set({
        'name': name,
        'mobile': mobile,
        'role': 'customer',
        'active': true,
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  /// Admin-only. Removes everything that identifies a user in the app: their
  /// `users` profile, `customers` profile and `subscriptions` (both milk
  /// types), in one batch. Delivery, bill and payment history is deliberately
  /// kept as financial records. Does not touch Firebase Auth — see
  /// `AuthService.deleteUserAccount`.
  Future<void> deleteUserProfile(String uid) {
    final batch = _db.batch();
    batch.delete(_db.collection(_users).doc(uid));
    batch.delete(_db.collection(_customers).doc(uid));
    for (final type in MilkType.values) {
      for (final slot in DeliverySlot.values) {
        batch.delete(_db
            .collection(_subscriptions)
            .doc(SubscriptionModel.idFor(uid, type, slot)));
      }
    }
    return batch.commit();
  }

  // ------------------------------------------------------ delivery exceptions

  /// One-shot read of [customerId]'s requests, from the server when online
  /// (a live listener's first event can be an old cached copy).
  Future<List<DeliveryExceptionModel>> getExceptions(String customerId) async {
    final snap = await _db
        .collection(_exceptions)
        .where('customerId', isEqualTo: customerId)
        .get();
    return [
      for (final doc in snap.docs) DeliveryExceptionModel.fromFirestore(doc),
    ]..sort((a, b) => a.date.compareTo(b.date));
  }

  /// Live list of one customer's delivery exceptions, soonest first. Filtered
  /// by customer only and sorted here, so no composite index is needed.
  Stream<List<DeliveryExceptionModel>> watchExceptions(String customerId) {
    return _db
        .collection(_exceptions)
        .where('customerId', isEqualTo: customerId)
        .snapshots()
        .map((snap) {
      final list = [
        for (final doc in snap.docs) DeliveryExceptionModel.fromFirestore(doc),
      ];
      list.sort((a, b) => a.date.compareTo(b.date));
      return list;
    });
  }

  /// Saves exceptions in one batch. Ids are deterministic, so saving the same
  /// customer + date + milk type + kind again overwrites the earlier one.
  Future<void> saveExceptions(List<DeliveryExceptionModel> exceptions) {
    final batch = _db.batch();
    for (final e in exceptions) {
      batch.set(_db.collection(_exceptions).doc(e.id), {
        ...e.toMap(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    return batch.commit();
  }

  Future<void> deleteException(String id) =>
      _db.collection(_exceptions).doc(id).delete();

  /// Customer-submitted change/skip request (Requirements §5.5): always
  /// starts `pending`, under an auto-generated id so a resubmission (e.g.
  /// after a rejection) keeps its own row in the customer's history instead
  /// of overwriting the earlier one. Only Admin can move it to
  /// approved/rejected — see [respondToRequest].
  Future<void> submitRequest(DeliveryExceptionModel request) {
    assert(request.status == ExceptionStatus.pending);
    return _db.collection(_exceptions).add({
      ...request.toMap(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Sends several requests at once (one per day of a multi-day request) under a
  /// shared `groupId`, all in one write, so they arrive together or not at
  /// all. A single request is sent without a group.
  Future<void> submitRequests(List<DeliveryExceptionModel> requests) {
    assert(requests.isNotEmpty &&
        requests.every((r) => r.status == ExceptionStatus.pending));
    final batch = _db.batch();
    final groupId =
        requests.length > 1 ? _db.collection(_exceptions).doc().id : null;
    for (final r in requests) {
      batch.set(_db.collection(_exceptions).doc(), {
        ...r.toMap(),
        if (groupId != null) 'groupId': groupId,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    return batch.commit();
  }

  /// The customer withdraws requests Admin hasn't answered yet (sent by
  /// mistake). Deleted, not kept: an unanswered request has no effect on any
  /// delivery. Fails (permission denied) if Admin already answered one.
  Future<void> cancelRequests(List<DeliveryExceptionModel> requests) {
    assert(requests.every((r) => r.status == ExceptionStatus.pending));
    final batch = _db.batch();
    for (final r in requests) {
      batch.delete(_db.collection(_exceptions).doc(r.id));
    }
    return batch.commit();
  }

  /// The customer edits unanswered requests: the old ones are withdrawn and
  /// the new ones sent, in one write.
  Future<void> replaceRequests(List<DeliveryExceptionModel> old,
      List<DeliveryExceptionModel> replacement) {
    assert(old.every((r) => r.status == ExceptionStatus.pending) &&
        replacement.isNotEmpty);
    final batch = _db.batch();
    for (final r in old) {
      batch.delete(_db.collection(_exceptions).doc(r.id));
    }
    final groupId =
        replacement.length > 1 ? _db.collection(_exceptions).doc().id : null;
    for (final r in replacement) {
      batch.set(_db.collection(_exceptions).doc(), {
        ...r.toMap(),
        if (groupId != null) 'groupId': groupId,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    return batch.commit();
  }

  /// Live queue of every customer's pending requests, oldest first — Admin's
  /// Approval Queue (Requirements §4.7).
  Stream<List<DeliveryExceptionModel>> watchPendingRequests() {
    return _db
        .collection(_exceptions)
        .where('status', isEqualTo: ExceptionStatus.pending.name)
        .snapshots()
        .map((snap) {
      final list = [
        for (final doc in snap.docs) DeliveryExceptionModel.fromFirestore(doc),
      ];
      list.sort((a, b) {
        final aCreated = a.createdAt;
        final bCreated = b.createdAt;
        if (aCreated == null || bCreated == null) return 0;
        return aCreated.compareTo(bCreated);
      });
      return list;
    });
  }

  /// Admin approves or rejects a pending request, and drops a notification
  /// for the customer either way (Requirements §4.7: "notify the customer").
  /// Once approved, [plannedDeliveriesForDate] picks it up automatically —
  /// nothing else needs to change, since exceptions are already the
  /// date-effective source of truth the dashboard/history read live.
  ///
  /// The notification is written now so Phase 8's notification centre has
  /// data to show as soon as it's built; there is no in-app place to read it
  /// yet.
  Future<void> respondToRequest({
    required DeliveryExceptionModel request,
    required bool approve,
    required String adminUid,
    String? note,
  }) =>
      respondToRequests(
          requests: [request],
          approve: approve,
          adminUid: adminUid,
          note: note);

  /// "your request to skip delivery on 2027-01-05", for the notification that
  /// answers it. Covers one day, a range, and "until changed".
  static String _requestSummary(List<DeliveryExceptionModel> requests) {
    final first = requests.first;
    final dates = [for (final r in requests) r.date]..sort();
    final from = _ymd(dates.first);
    if (first.isResume) return 'your request to start milk again from $from';
    final skip = first.type == ExceptionType.skip;
    final String when;
    if (dates.length > 1) {
      when = 'from $from to ${_ymd(dates.last)} (${dates.length} days)';
    } else if (first.appliesFrom == ExceptionScope.onward) {
      when = 'from $from until you change it';
    } else {
      when = '${skip ? 'on' : 'for'} $from';
    }
    return skip
        ? 'your request to skip delivery $when'
        : 'your quantity-change request $when';
  }

  /// Admin answers a group of requests (several days in a row) at once: every
  /// request gets the same decision, and the customer gets one notification
  /// for the whole group instead of one per day.
  Future<void> respondToRequests({
    required List<DeliveryExceptionModel> requests,
    required bool approve,
    required String adminUid,
    String? note,
  }) {
    assert(requests.every((r) => r.status == ExceptionStatus.pending));
    return _answer(requests, approve: approve, adminUid: adminUid, note: note);
  }

  /// Saves one decision for [requests] and one notification. With
  /// [onwardFrom], an open-ended one that began earlier starts then instead.
  Future<void> _answer(
    List<DeliveryExceptionModel> requests, {
    required bool approve,
    required String adminUid,
    String? note,
    DateTime? onwardFrom,
  }) {
    final batch = _db.batch();
    for (final r in requests) {
      batch.update(_db.collection(_exceptions).doc(r.id), {
        if (onwardFrom != null &&
            r.appliesFrom == ExceptionScope.onward &&
            r.date.isBefore(onwardFrom))
          'date': PriceModel.dayToTimestamp(onwardFrom),
        'status':
            (approve ? ExceptionStatus.approved : ExceptionStatus.rejected)
                .name,
        'approvedBy': adminUid,
        'note': note,
        'answeredAt': FieldValue.serverTimestamp(),
      });
    }
    final what = _requestSummary(requests);
    _addNotification(
      batch: batch,
      targetUserRef: requests.first.customerId,
      type: approve ? 'requestApproved' : 'requestRejected',
      message: approve
          ? 'Admin approved $what.'
          : 'Admin rejected $what.${note == null || note.isEmpty ? '' : ' Note: $note'}',
    );
    return batch.commit();
  }

  // --------------------------------------------- request history (Admin)

  /// Every skip / quantity change that concerns delivery day [day], whatever
  /// its status: dated that day, or an open-ended one running then. Whole
  /// groups, so a range shows all its days. Newest first.
  Future<List<List<DeliveryExceptionModel>>> getRequestsForDay(
      DateTime day) async {
    final on = PriceModel.dateOnly(day);
    final col = _db.collection(_exceptions);
    final results = await Future.wait([
      col.where('date', isEqualTo: PriceModel.dayToTimestamp(on)).get(),
      col.where('appliesFrom', isEqualTo: ExceptionScope.onward.name).get(),
    ]);
    final onward = [
      for (final d in results[1].docs) DeliveryExceptionModel.fromFirestore(d),
    ];
    return _wholeGroups([
      for (final d in results[0].docs) DeliveryExceptionModel.fromFirestore(d),
      for (final e in onward)
        if (e.date.isBefore(on) &&
            e.status != ExceptionStatus.rejected &&
            !e.isResume &&
            !isReplacedBy(
                e,
                [
                  for (final o in onward)
                    if (o.customerId == e.customerId) o
                ],
                on))
          e,
    ]);
  }

  /// Every skip / quantity change asked for, answered or modified on the
  /// calendar day [day], whatever days it is for. Newest first.
  Future<List<List<DeliveryExceptionModel>>> getRequestsHandledOn(
      DateTime day) async {
    final results = await _handledOn(_exceptions, day);
    return _wholeGroups([
      for (final d in results) DeliveryExceptionModel.fromFirestore(d),
    ]);
  }

  /// Shift-change requests asked for or answered on [day], newest first.
  Future<List<ShiftRequestModel>> getShiftRequestsHandledOn(
      DateTime day) async {
    final byId = {
      for (final d in await _handledOn(_shiftRequests, day))
        d.id: ShiftRequestModel.fromFirestore(d),
    };
    return byId.values.toList()
      ..sort((a, b) => _newestFirst(a.createdAt, b.createdAt));
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _handledOn(
      String collection, DateTime day) async {
    final from = Timestamp.fromDate(DateTime(day.year, day.month, day.day));
    final to = Timestamp.fromDate(DateTime(day.year, day.month, day.day + 1));
    final results = await Future.wait([
      for (final field in ['createdAt', 'answeredAt'])
        _db
            .collection(collection)
            .where(field, isGreaterThanOrEqualTo: from)
            .where(field, isLessThan: to)
            .get(),
    ]);
    return [for (final r in results) ...r.docs];
  }

  static int _newestFirst(DateTime? a, DateTime? b) =>
      (b ?? DateTime(0)).compareTo(a ?? DateTime(0));

  /// [found] with the other days of their groups added, as display entries
  /// ([groupRequests]) that contain at least one of the found requests.
  Future<List<List<DeliveryExceptionModel>>> _wholeGroups(
      List<DeliveryExceptionModel> found) async {
    final all = {for (final e in found) e.id: e};
    final foundIds = all.keys.toSet();
    final groupIds = {
      for (final e in found)
        if (e.groupId != null) e.groupId!,
    }.toList();
    for (var i = 0; i < groupIds.length; i += 30) {
      final snap = await _db
          .collection(_exceptions)
          .where('groupId', whereIn: groupIds.skip(i).take(30).toList())
          .get();
      for (final d in snap.docs) {
        all[d.id] = DeliveryExceptionModel.fromFirestore(d);
      }
    }
    return [
      for (final g in groupRequests(all.values.toList()))
        if (g.any((e) => foundIds.contains(e.id))) g,
    ]..sort((a, b) => _newestFirst(a.first.createdAt, b.first.createdAt));
  }

  /// The days of [group] a modification applies to: today and later. Days gone
  /// by stay as they were, so a skip that is already running never turns past
  /// "no milk" days back into milk due. Only a request that is entirely in the
  /// past is modified as a whole (Admin correcting it on purpose).
  static List<DeliveryExceptionModel> _fromToday(
      List<DeliveryExceptionModel> group, DateTime today) {
    final later = [
      for (final e in group)
        if (!e.date.isBefore(today)) e,
    ];
    return later.isEmpty ? group : later;
  }

  /// An open-ended change that began before [today] and is still running.
  static bool _isRunning(DeliveryExceptionModel e, DateTime today) =>
      e.appliesFrom == ExceptionScope.onward &&
      e.date.isBefore(today) &&
      (e.endDate == null || !e.endDate!.isBefore(today));

  static DateTime _dayBefore(DateTime d) =>
      DateTime(d.year, d.month, d.day - 1);

  /// Admin takes back approved requests, from today on (see [_fromToday]): a
  /// running open-ended one is stopped after yesterday, other days become
  /// rejected with [note]. A change Admin made directly is simply removed. The
  /// customer is told.
  Future<void> cancelApprovedRequests({
    required List<DeliveryExceptionModel> group,
    required String adminUid,
    String? note,
    DateTime? today,
  }) {
    assert(group.every((e) => e.status == ExceptionStatus.approved));
    final now = PriceModel.dateOnly(today ?? DateTime.now());
    final batch = _db.batch();
    final targets = _fromToday(group, now);
    for (final e in targets) {
      final ref = _db.collection(_exceptions).doc(e.id);
      if (_isRunning(e, now)) {
        batch.update(ref, {
          'endDate': PriceModel.dayToTimestamp(_dayBefore(now)),
          'approvedBy': adminUid,
          'note': note,
          'answeredAt': FieldValue.serverTimestamp(),
        });
      } else if (e.isAdminMade) {
        batch.delete(ref);
      } else {
        batch.update(ref, {
          'status': ExceptionStatus.rejected.name,
          'approvedBy': adminUid,
          'note': note,
          'answeredAt': FieldValue.serverTimestamp(),
        });
      }
    }
    final running = _isRunning(targets.first, now);
    _addNotification(
      batch: batch,
      targetUserRef: group.first.customerId,
      type: 'requestRejected',
      message: 'Admin cancelled ${_requestSummary(targets)}'
          '${running ? ', from today' : ''}.'
          '${note == null || note.isEmpty ? '' : ' Note: $note'}',
    );
    return batch.commit();
  }

  /// Admin changes the litres of an approved quantity change, from today on
  /// (see [_fromToday]). It keeps its place among the customer's other
  /// requests (`createdAt`), so a newer request still wins over it.
  Future<void> changeApprovedQuantity({
    required List<DeliveryExceptionModel> group,
    required double litres,
    required String adminUid,
    DateTime? today,
  }) {
    assert(group.every((e) =>
        e.status == ExceptionStatus.approved &&
        e.type == ExceptionType.quantityChange &&
        !e.isResume));
    final now = PriceModel.dateOnly(today ?? DateTime.now());
    final batch = _db.batch();
    final targets = _fromToday(group, now);
    for (final e in targets) {
      final ref = _db.collection(_exceptions).doc(e.id);
      if (_isRunning(e, now)) {
        // Past days keep the old litres: end it and carry on from today.
        batch.update(ref, {
          'endDate': PriceModel.dayToTimestamp(_dayBefore(now)),
          'answeredAt': FieldValue.serverTimestamp(),
        });
        batch.set(_db.collection(_exceptions).doc(), {
          ...e.toMap(),
          'date': PriceModel.dayToTimestamp(now),
          'requestedQty': litres,
          'approvedBy': adminUid,
          'createdAt': e.createdAt == null
              ? FieldValue.serverTimestamp()
              : Timestamp.fromDate(e.createdAt!),
          'answeredAt': FieldValue.serverTimestamp(),
        });
      } else {
        batch.update(ref, {
          'requestedQty': litres,
          'approvedBy': adminUid,
          'answeredAt': FieldValue.serverTimestamp(),
        });
      }
    }
    final running = _isRunning(targets.first, now);
    final qty = litres < 1 ? '${(litres * 1000).round()} ml' : '$litres L';
    _addNotification(
      batch: batch,
      targetUserRef: group.first.customerId,
      type: 'requestApproved',
      message: 'Admin changed ${_requestSummary(targets)} to $qty'
          '${running ? ', from today' : ''}.',
    );
    return batch.commit();
  }

  /// Admin approves a request they rejected before, from today on (see
  /// [_fromToday]).
  Future<void> approveRejectedRequests({
    required List<DeliveryExceptionModel> group,
    required String adminUid,
    DateTime? today,
  }) {
    assert(group.every((e) => e.status == ExceptionStatus.rejected));
    final now = PriceModel.dateOnly(today ?? DateTime.now());
    return _answer(_fromToday(group, now),
        approve: true, adminUid: adminUid, onwardFrom: now);
  }

  // ---------------------------------------------------------- shift requests

  /// A customer asks to change their delivery shift. Starts `pending`; their
  /// shift stays as it is until Admin approves ([respondToShiftRequest]).
  /// Refused (returns false) if they already have a pending shift request,
  /// or ask for the shift they already have.
  Future<bool> submitShiftRequest({
    required String customerId,
    required DeliverySlot fromShift,
    required DeliverySlot toShift,
  }) async {
    if (fromShift == toShift) return false;
    final pending = await _db
        .collection(_shiftRequests)
        .where('customerId', isEqualTo: customerId)
        .get();
    if (pending.docs.any((d) => d.data()['status'] == 'pending')) return false;
    await _db.collection(_shiftRequests).add({
      ...ShiftRequestModel(
        customerId: customerId,
        fromShift: fromShift,
        toShift: toShift,
      ).toMap(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    return true;
  }

  /// One customer's shift requests, newest first (Customer App).
  Stream<List<ShiftRequestModel>> watchShiftRequests(String customerId) {
    return _db
        .collection(_shiftRequests)
        .where('customerId', isEqualTo: customerId)
        .snapshots()
        .map((snap) {
      final list = [
        for (final doc in snap.docs) ShiftRequestModel.fromFirestore(doc),
      ];
      list.sort((a, b) => (b.createdAt ?? DateTime(9999))
          .compareTo(a.createdAt ?? DateTime(9999)));
      return list;
    });
  }

  /// Every customer's pending shift requests, oldest first (Admin's Approval
  /// Queue).
  Stream<List<ShiftRequestModel>> watchPendingShiftRequests() {
    return _db
        .collection(_shiftRequests)
        .where('status', isEqualTo: ShiftRequestStatus.pending.name)
        .snapshots()
        .map((snap) {
      final list = [
        for (final doc in snap.docs) ShiftRequestModel.fromFirestore(doc),
      ];
      list.sort((a, b) =>
          (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0)));
      return list;
    });
  }

  /// Admin approves or rejects a shift request, and the customer gets a
  /// notification either way. Approving sets the customer's shift and moves
  /// their milk lines into it, the same rule as Admin's Edit customer: each
  /// line in the other slot moves (quantity, grade, start date kept) unless
  /// that milk is already taken in the new shift. All in one batch, so it's
  /// all or nothing. Rejecting changes nothing on the customer. Afterwards
  /// call [DeliveryPlanningService.refreshCustomer] so today's and later
  /// planned deliveries follow.
  Future<void> respondToShiftRequest({
    required ShiftRequestModel request,
    required bool approve,
    required String adminUid,
    String? note,
  }) async {
    final batch = _db.batch();
    batch.update(_db.collection(_shiftRequests).doc(request.id), {
      'status':
          (approve ? ShiftRequestStatus.approved : ShiftRequestStatus.rejected)
              .name,
      'decidedBy': adminUid,
      'note': note,
      'answeredAt': FieldValue.serverTimestamp(),
    });
    if (approve) {
      await _addShiftMove(batch, request.customerId, request.toShift);
    }
    final to = request.toShift.label;
    _addNotification(
      batch: batch,
      targetUserRef: request.customerId,
      type: approve ? 'requestApproved' : 'requestRejected',
      message: approve
          ? 'Admin approved your request: your milk now comes in the $to '
              'shift.'
          : 'Admin rejected your request to change to the $to shift.'
              '${note == null || note.isEmpty ? '' : ' Note: $note'}',
    );
    await batch.commit();
  }

  /// Adds to [batch]: the customer's `shift` set to [to], and every
  /// subscription in the other slot moved into [to] (new id for the new slot,
  /// old one deleted), unless that milk already has a line in [to].
  Future<void> _addShiftMove(
      WriteBatch batch, String customerId, DeliverySlot to) async {
    final subs = await getSubscriptions(customerId);
    final inTarget = {
      for (final s in subs)
        if (s.slot == to) s.milkType
    };
    for (final s in subs) {
      if (s.slot == to || inTarget.contains(s.milkType)) continue;
      final moved = SubscriptionModel(
        id: SubscriptionModel.idFor(customerId, s.milkType, to),
        customerId: customerId,
        milkType: s.milkType,
        grade: s.grade,
        quantityLitres: s.quantityLitres,
        frequency: s.frequency,
        startDate: s.startDate,
        active: s.active,
        timeSlot: to.name,
      );
      batch.set(_db.collection(_subscriptions).doc(moved.id), moved.toMap());
      batch.delete(_db.collection(_subscriptions).doc(s.id));
    }
    batch.update(_db.collection(_customers).doc(customerId), {
      'shift': to.name,
    });
  }

  static String _ymd(DateTime d) => '${d.year}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  // --------------------------------------------------------- notifications

  /// Live, newest-first notifications for [userId] — the in-app substitute
  /// for real push on Spark (Requirements §2.4, §7).
  Stream<List<NotificationModel>> watchNotifications(String userId) {
    return _db
        .collection(_notifications)
        .where('targetUserRef', isEqualTo: userId)
        .snapshots()
        .map((snap) {
      final list = [
        for (final doc in snap.docs) NotificationModel.fromFirestore(doc),
      ];
      list.sort((a, b) {
        final aAt = a.createdAt;
        final bAt = b.createdAt;
        if (aAt == null || bAt == null) return 0;
        return bAt.compareTo(aAt);
      });
      return list;
    });
  }

  Future<void> markNotificationRead(String id) =>
      _db.collection(_notifications).doc(id).update({'read': true});

  /// Writes one notification directly (outside a batch already in progress
  /// elsewhere) — used by Admin actions like generating a bill or recording a
  /// payment.
  Future<void> notify({
    required String targetUserRef,
    required String type,
    required String message,
  }) {
    final batch = _db.batch();
    _addNotification(
        batch: batch,
        targetUserRef: targetUserRef,
        type: type,
        message: message);
    return batch.commit();
  }

  /// Same as [notify], for several recipients at once (e.g. a price change
  /// that goes out to every active customer) — batched together.
  Future<void> notifyMany({
    required List<String> targetUserRefs,
    required String type,
    required String message,
  }) {
    final batch = _db.batch();
    for (final ref in targetUserRefs) {
      _addNotification(
          batch: batch, targetUserRef: ref, type: type, message: message);
    }
    return batch.commit();
  }

  void _addNotification({
    required WriteBatch batch,
    required String targetUserRef,
    required String type,
    required String message,
  }) {
    batch.set(_db.collection(_notifications).doc(), {
      'targetUserRef': targetUserRef,
      'type': type,
      'message': message,
      'read': false,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  // ------------------------------------------------------------- deliveries

  /// Live list of one customer's delivery records, soonest first. Filtered by
  /// customer only (matches the Firestore rule) and sorted here; date-range,
  /// milk-type and status filters are applied client-side by the caller (see
  /// `filterDeliveries` in the Customer App), same pattern as the customer
  /// list's search/filters.
  Stream<List<DeliveryModel>> watchDeliveries(String customerId) {
    return _db
        .collection(_deliveries)
        .where('customerId', isEqualTo: customerId)
        .snapshots()
        .map((snap) {
      final list = _visibleDeliveries(snap);
      list.sort((a, b) => a.date.compareTo(b.date));
      return list;
    });
  }

  /// One customer's `deliveries` rows, oldest first, read once from the server
  /// (the phone's saved copy only when offline). Use this for a one-time read,
  /// not `watchDeliveries(...).first`: a stream's first result is the saved
  /// copy, so a delivery boy's newer mark would be missed, and overwritten by
  /// an Admin edit.
  Future<List<DeliveryModel>> getDeliveries(String customerId) async {
    final snap = await _db
        .collection(_deliveries)
        .where('customerId', isEqualTo: customerId)
        .get();
    return _visibleDeliveries(snap)..sort((a, b) => a.date.compareTo(b.date));
  }

  /// Delivery rows from [snap], without rows taken off the list by
  /// [DeliveryPlanningService.syncDeliveries] (`removed`, e.g. a deactivated
  /// customer). Every delivery read goes through this, so a removed row never
  /// shows on the delivery boy's list, Admin tracking, history or reports, yet
  /// stays in Firestore. Filtered here, not in the query, because older rows
  /// have no `removed` field and an equality filter would skip them.
  static List<DeliveryModel> _visibleDeliveries(
          QuerySnapshot<Map<String, dynamic>> snap) =>
      [
        for (final doc in snap.docs)
          if (doc.data()['removed'] != true) DeliveryModel.fromFirestore(doc),
      ];

  // ------------------------------------------------------------------ bills

  /// Live list of one customer's generated bills, newest first.
  Stream<List<BillModel>> watchBills(String customerId) {
    return _db
        .collection(_bills)
        .where('customerId', isEqualTo: customerId)
        .snapshots()
        .map((snap) {
      final list = [for (final doc in snap.docs) BillModel.fromFirestore(doc)];
      list.sort((a, b) => b.periodTo.compareTo(a.periodTo));
      return list;
    });
  }

  // ----------------------------------------------------------- delivery boys

  /// Live list of delivery boy accounts (`users` where `role == 'deliveryBoy'`),
  /// ordered by name. There's no separate `deliveryBoys` collection yet —
  /// see [DeliveryBoyModel].
  Stream<List<DeliveryBoyModel>> watchDeliveryBoys() {
    return _db
        .collection(_users)
        .where('role', isEqualTo: _deliveryBoyRole)
        .snapshots()
        .map((snap) {
      final list = [
        for (final doc in snap.docs) DeliveryBoyModel.fromFirestore(doc),
      ];
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    });
  }

  /// The delivery boy customers go to by default: the only active delivery
  /// boy, when there is exactly one. Null when there are none or several (then
  /// Admin picks one per customer on Add/Edit customer).
  Future<String?> defaultDeliveryBoyId() async {
    final active = [
      for (final b in await watchDeliveryBoys().first)
        if (b.active) b.id,
    ];
    return active.length == 1 ? active.single : null;
  }

  // ------------------------------------------------ delivery boy daily list

  /// Live list of [deliveryBoyId]'s `deliveries` rows for one [date] — the
  /// Delivery Boy App's daily worklist. Both fields are exact matches, so
  /// this needs no composite index.
  Stream<List<DeliveryModel>> watchDeliveriesForDate(
      String deliveryBoyId, DateTime date) {
    return _deliveriesForDateQuery(deliveryBoyId, date)
        .snapshots()
        .map(_visibleDeliveries);
  }

  /// One-shot version of [watchDeliveriesForDate], for the delivery boy's
  /// end-of-day summary and short history — those look at several past days
  /// at once, where a live listener per day isn't worth keeping open.
  Future<List<DeliveryModel>> getDeliveriesForDate(
      String deliveryBoyId, DateTime date) async {
    final snap = await _deliveriesForDateQuery(deliveryBoyId, date).get();
    return _visibleDeliveries(snap);
  }

  Query<Map<String, dynamic>> _deliveriesForDateQuery(
          String deliveryBoyId, DateTime date) =>
      _db
          .collection(_deliveries)
          .where('deliveryBoyId', isEqualTo: deliveryBoyId)
          .where('date',
              isEqualTo: PriceModel.dayToTimestamp(PriceModel.dateOnly(date)));

  /// Live list of every customer's `deliveries` rows for one [date] — Admin's
  /// tracking dashboard (Requirements §4.4); society/boy/milk-type/status
  /// filters are applied client-side, same pattern as the customer list.
  Stream<List<DeliveryModel>> watchAllDeliveriesForDate(DateTime date) {
    return _db
        .collection(_deliveries)
        .where('date',
            isEqualTo: PriceModel.dayToTimestamp(PriceModel.dateOnly(date)))
        .snapshots()
        .map(_visibleDeliveries);
  }

  /// Delivery boy marks one entry delivered/not-delivered (with an optional
  /// remark — the mandatory "not delivered" reason is folded into it by the
  /// caller). Sets `markedAt` to the server time.
  /// Admin correction of one delivery row, for any date: status (including
  /// back to pending or skipped), quantity and remark. Unlike [markDelivery],
  /// which is the delivery boy's "done / not done" tap, this is not restricted
  /// to those two statuses. `markedAt` is stamped only when the status is a
  /// real mark (not pending).
  ///
  /// The row is stamped `adminEdited`, so
  /// [DeliveryPlanningService.syncDeliveries] never overwrites Admin's own
  /// correction with the subscription's plan.
  Future<void> saveDelivery(DeliveryModel delivery) =>
      _db.collection(_deliveries).doc(delivery.id).set({
        ...delivery.toMap(
            markStatus: delivery.status != DeliveryStatus.pending),
        'adminEdited': true,
      });

  /// Saves a delivered / not delivered mark. Merged, so Admin's `adminEdited`
  /// flag survives: without it, undoing the mark would let
  /// [DeliveryPlanningService.syncDeliveries] reset a quantity or an extra
  /// delivery Admin had set for that day.
  Future<void> markDelivery(DeliveryModel delivery) {
    assert(delivery.status == DeliveryStatus.delivered ||
        delivery.status == DeliveryStatus.notDelivered);
    return _db
        .collection(_deliveries)
        .doc(delivery.id)
        .set({
      'quantityBeforeSkip': FieldValue.delete(),
      'plannedLitres': FieldValue.delete(),
      ...delivery.toMap(markStatus: true),
    }, SetOptions(merge: true));
  }

  /// Undoes a delivery boy's mark: the row goes back to `pending` (buttons
  /// show again), its remark and `markedAt` are cleared. Merged, so every
  /// other field on the row (grade, adminEdited, ...) is kept. If a different
  /// quantity was given at the door, the planned one comes back.
  Future<void> unmarkDelivery(DeliveryModel delivery) =>
      _db.collection(_deliveries).doc(delivery.id).set({
        'status': DeliveryStatus.pending.name,
        'remark': null,
        'markedAt': FieldValue.delete(),
        if (delivery.plannedLitres != null) ...{
          'quantityLitres': delivery.plannedLitres,
          'plannedLitres': FieldValue.delete(),
        },
      }, SetOptions(merge: true));

  // -------------------------------------------------------------- payments

  /// Live payment history for one customer, newest first — Customer App's
  /// bill view (Requirements §5.4) and Admin's bill screen both use this.
  Stream<List<PaymentModel>> watchPayments(String customerId) {
    return _db
        .collection(_payments)
        .where('customerId', isEqualTo: customerId)
        .snapshots()
        .map((snap) {
      final list = [
        for (final doc in snap.docs) PaymentModel.fromFirestore(doc)
      ];
      list.sort((a, b) => b.date.compareTo(a.date));
      return list;
    });
  }

  /// Records a payment against [bill] and updates its `amountPaid`/
  /// `netPayable` atomically via [FieldValue.increment] — safe even if two
  /// payments are recorded around the same time, since it never reads the
  /// bill's current totals first. `recordedBy` is the Admin's uid.
  Future<void> recordPayment({
    required BillModel bill,
    required double amount,
    required PaymentMode mode,
    required DateTime date,
    required String recordedBy,
  }) {
    final batch = _db.batch();
    batch.set(
      _db.collection(_payments).doc(),
      PaymentModel(
        id: '',
        customerId: bill.customerId,
        billId: bill.id,
        amount: amount,
        mode: mode,
        date: date,
        recordedBy: recordedBy,
      ).toMap(),
    );
    batch.update(_db.collection(_bills).doc(bill.id), {
      'amountPaid': FieldValue.increment(amount),
      'netPayable': FieldValue.increment(-amount),
    });
    return batch.commit();
  }

  // --------------------------------------------------- range reports (Admin)

  /// Every delivery across all customers whose date falls in
  /// [from]–[to] (inclusive) — a single range filter on one field, so no
  /// composite index is needed. Powers the delivery / consumption /
  /// delivery-boy-performance reports, each aggregating this client-side.
  Future<List<DeliveryModel>> getAllDeliveriesInRange(
      DateTime from, DateTime to) async {
    final snap = await _db
        .collection(_deliveries)
        .where('date',
            isGreaterThanOrEqualTo:
                PriceModel.dayToTimestamp(PriceModel.dateOnly(from)))
        .where('date',
            isLessThanOrEqualTo:
                PriceModel.dayToTimestamp(PriceModel.dateOnly(to)))
        .get();
    return _visibleDeliveries(snap);
  }

  /// Every entry marked delivered with 0 L, newest first. These come from
  /// skipped entries marked delivered before the quantity was restored
  /// automatically, and are billed as ₹0. Two equality filters, so no
  /// composite index is needed and only the matching rows are read.
  Future<List<DeliveryModel>> getZeroLitreDelivered() async {
    final snap = await _db
        .collection(_deliveries)
        .where('status', isEqualTo: DeliveryStatus.delivered.name)
        .where('quantityLitres', isEqualTo: 0)
        .get();
    return _visibleDeliveries(snap)..sort((a, b) => b.date.compareTo(a.date));
  }

  /// Every payment across all customers whose date falls in [from]–[to]
  /// (inclusive) — powers the collection/payment report.
  Future<List<PaymentModel>> getAllPaymentsInRange(
      DateTime from, DateTime to) async {
    final snap = await _db
        .collection(_payments)
        .where('date',
            isGreaterThanOrEqualTo:
                PriceModel.dayToTimestamp(PriceModel.dateOnly(from)))
        .where('date',
            isLessThanOrEqualTo:
                PriceModel.dayToTimestamp(PriceModel.dateOnly(to)))
        .get();
    return [for (final doc in snap.docs) PaymentModel.fromFirestore(doc)];
  }

  /// One bill by id, or null — used to tell a brand-new bill apart from a
  /// refresh of one that already existed, so Admin generating/refreshing a
  /// bill only notifies the customer the first time (see [notify] call
  /// sites in the Admin app).
  Future<BillModel?> getBill(String id) async {
    final doc = await _db.collection(_bills).doc(id).get();
    return doc.exists ? BillModel.fromFirestore(doc) : null;
  }

  /// Every bill across all customers — used by the Outstanding Dues report
  /// to find each customer's latest bill. Bounded by the customer count, so a
  /// one-shot full read is fine at this project's scale.
  Future<List<BillModel>> getAllBills() async {
    final snap = await _db.collection(_bills).get();
    return [for (final doc in snap.docs) BillModel.fromFirestore(doc)];
  }
}
