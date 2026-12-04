import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// A login left without a profile (interrupted create, or a delete whose Auth
/// step failed) is turned back into an active customer login.
void main() {
  late FakeFirebaseFirestore db;
  late FirestoreService fs;

  setUp(() {
    db = FakeFirebaseFirestore();
    fs = FirestoreService(firestore: db);
  });

  test('no profile: role is null, restore makes an active customer', () async {
    expect(await fs.getUserRole('u1'), isNull);

    await fs.restoreCustomerLogin(
        uid: 'u1', name: 'Ramesh', mobile: '9983792917');

    final data = (await db.collection('users').doc('u1').get()).data()!;
    expect(data['role'], 'customer');
    expect(data['active'], true);
    expect(data['mobile'], '9983792917');
    expect(await fs.getUserRole('u1'), 'customer');
  });

  test('a deactivated leftover profile is re-activated', () async {
    await db.collection('users').doc('u1').set({
      'name': 'Old',
      'mobile': '9983792917',
      'role': 'customer',
      'active': false,
    });

    await fs.restoreCustomerLogin(
        uid: 'u1', name: 'Ramesh', mobile: '9983792917');

    final data = (await db.collection('users').doc('u1').get()).data()!;
    expect(data['active'], true);
    expect(data['name'], 'Ramesh');
  });

  test('a delivery boy profile reports its role', () async {
    await db.collection('users').doc('b1').set({'role': 'deliveryBoy'});
    expect(await fs.getUserRole('b1'), 'deliveryBoy');
  });
}
