import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  group('FirestoreService.deleteUserProfile', () {
    test('removes users, customers and both subscriptions for that uid',
        () async {
      final db = FakeFirebaseFirestore();
      final service = FirestoreService(firestore: db);
      await db.collection('users').doc('u1').set({'name': 'Asha', 'role': 'customer'});
      await db.collection('customers').doc('u1').set({'name': 'Asha'});
      await db.collection('subscriptions').doc('u1_cow').set({'quantity': 1});
      await db.collection('subscriptions').doc('u1_buffalo').set({'quantity': 1});
      // Another customer must survive untouched.
      await db.collection('users').doc('u2').set({'name': 'Ravi', 'role': 'customer'});
      await db.collection('customers').doc('u2').set({'name': 'Ravi'});
      await db.collection('subscriptions').doc('u2_cow').set({'quantity': 2});

      await service.deleteUserProfile('u1');

      expect((await db.collection('users').doc('u1').get()).exists, isFalse);
      expect((await db.collection('customers').doc('u1').get()).exists, isFalse);
      expect((await db.collection('subscriptions').doc('u1_cow').get()).exists, isFalse);
      expect((await db.collection('subscriptions').doc('u1_buffalo').get()).exists, isFalse);
      expect((await db.collection('users').doc('u2').get()).exists, isTrue);
      expect((await db.collection('customers').doc('u2').get()).exists, isTrue);
      expect((await db.collection('subscriptions').doc('u2_cow').get()).exists, isTrue);
    });

    test('keeps delivery, bill and payment history', () async {
      final db = FakeFirebaseFirestore();
      final service = FirestoreService(firestore: db);
      await db.collection('users').doc('u1').set({'name': 'Asha', 'role': 'customer'});
      await db.collection('deliveries').doc('d1').set({'customerId': 'u1'});
      await db.collection('bills').doc('b1').set({'customerId': 'u1'});
      await db.collection('payments').doc('p1').set({'customerId': 'u1'});

      await service.deleteUserProfile('u1');

      expect((await db.collection('deliveries').doc('d1').get()).exists, isTrue);
      expect((await db.collection('bills').doc('b1').get()).exists, isTrue);
      expect((await db.collection('payments').doc('p1').get()).exists, isTrue);
    });
  });

  group('FirestoreService.updateUserName / setUserActive', () {
    test('renames and trims the name, leaving role and mobile alone', () async {
      final db = FakeFirebaseFirestore();
      final service = FirestoreService(firestore: db);
      await db.collection('users').doc('b1').set({
        'name': 'Ravi', 'mobile': '9000000009', 'role': 'deliveryBoy', 'active': true,
      });

      await service.updateUserName('b1', '  Ravi Kumar ');

      final doc = (await db.collection('users').doc('b1').get()).data()!;
      expect(doc['name'], 'Ravi Kumar');
      expect(doc['role'], 'deliveryBoy');
      expect(doc['mobile'], '9000000009');
    });

    test('deactivates and reactivates a login', () async {
      final db = FakeFirebaseFirestore();
      final service = FirestoreService(firestore: db);
      await db.collection('users').doc('b1').set({'name': 'Ravi', 'role': 'deliveryBoy', 'active': true});

      await service.setUserActive('b1', false);
      expect((await db.collection('users').doc('b1').get()).data()!['active'], isFalse);

      await service.setUserActive('b1', true);
      expect((await db.collection('users').doc('b1').get()).data()!['active'], isTrue);
    });
  });

  group('FirestoreService.watchAllUsers', () {
    test('lists every role, sorted by name, with active status', () async {
      final db = FakeFirebaseFirestore();
      final service = FirestoreService(firestore: db);
      await db.collection('users').doc('a').set({
        'name': 'Zoya', 'mobile': '9000000003', 'role': 'customer', 'active': false,
      });
      await db.collection('users').doc('b').set({
        'name': 'arjun', 'mobile': '9000000002', 'role': 'deliveryBoy',
      });
      await db.collection('users').doc('c').set({
        'name': 'Meena', 'mobile': '9000000001', 'role': 'admin', 'active': true,
      });

      final users = await service.watchAllUsers().first;

      expect(users.map((u) => u.name), ['arjun', 'Meena', 'Zoya']);
      expect(users.map((u) => u.role), ['deliveryBoy', 'admin', 'customer']);
      expect(users.last.active, isFalse);
      expect(users.first.active, isTrue); // missing field defaults to active
    });
  });
}
