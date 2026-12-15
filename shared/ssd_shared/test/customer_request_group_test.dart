import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// A customer skipping several days sends them as one group; unanswered
/// requests can be edited or cancelled; Admin answers a group in one go.
void main() {
  late FakeFirebaseFirestore db;
  late FirestoreService fs;

  setUp(() {
    db = FakeFirebaseFirestore();
    fs = FirestoreService(firestore: db);
  });

  List<DeliveryExceptionModel> skips(int fromDay, int days) => [
        for (var i = 0; i < days; i++)
          DeliveryExceptionModel(
            customerId: 'c1',
            date: DateTime(2026, 12, fromDay + i),
            type: ExceptionType.skip,
            status: ExceptionStatus.pending,
          ),
      ];

  Future<List<DeliveryExceptionModel>> all() async {
    final snap = await db.collection('deliveryExceptions').get();
    return [for (final d in snap.docs) DeliveryExceptionModel.fromFirestore(d)];
  }

  test('a 3-day skip is sent as one group of 3 pending requests', () async {
    await fs.submitRequests(skips(16, 3));
    final saved = await all();
    expect(saved, hasLength(3));
    expect(saved.map((r) => r.groupId).toSet(), hasLength(1));
    expect(saved.first.groupId, isNotNull);
    expect(groupRequests(saved), hasLength(1));
    expect(groupRequests(saved).single.map((r) => r.date.day), [16, 17, 18]);
  });

  test('a single request has no group', () async {
    await fs.submitRequests(skips(16, 1));
    expect((await all()).single.groupId, isNull);
  });

  test('cancel removes the whole group', () async {
    await fs.submitRequests(skips(16, 3));
    await fs.submitRequests(skips(25, 1));
    final groups = groupRequests(await all());
    final three = groups.firstWhere((g) => g.length == 3);
    await fs.cancelRequests(three);
    final left = await all();
    expect(left.single.date.day, 25);
  });

  test('edit replaces the old requests with the new dates', () async {
    await fs.submitRequests(skips(16, 3));
    await fs.replaceRequests(await all(), skips(20, 2));
    final saved = await all();
    expect(saved.map((r) => r.date.day).toList()..sort(), [20, 21]);
    expect(saved.map((r) => r.groupId).toSet(), hasLength(1));
  });

  test('Admin approves a group in one go with one notification', () async {
    await fs.submitRequests(skips(16, 3));
    await fs.respondToRequests(
        requests: await all(), approve: true, adminUid: 'admin1');
    final saved = await all();
    expect(saved.every((r) => r.status == ExceptionStatus.approved), isTrue);
    final notes = await db.collection('notifications').get();
    expect(notes.docs, hasLength(1));
    expect(notes.docs.single.data()['message'], contains('3 days'));
  });
}
