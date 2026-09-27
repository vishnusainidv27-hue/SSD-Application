import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  CustomerModel customer() => CustomerModel(
        id: 'c1',
        name: 'Asha Rao',
        mobile: '9876543210',
        alternateMobile: '9876500000',
        societyName: 'Green Valley',
        blockName: 'A',
        floor: '2',
        flatNumber: '201',
        landmark: 'Near park',
        finalAddress: 'Flat 201, Floor 2, Block A, Green Valley, Near park',
        milkTypes: [MilkType.cow],
      );

  group('CustomerModel.copyWith', () {
    test('changes only the given fields', () {
      final original = customer();
      final updated = original.copyWith(name: 'Asha K. Rao', landmark: 'Near mall');
      expect(updated.name, 'Asha K. Rao');
      expect(updated.landmark, 'Near mall');
      expect(updated.alternateMobile, original.alternateMobile);
      expect(updated.mobile, original.mobile); // never changeable
      expect(updated.milkTypes, original.milkTypes);
    });
  });

  group('FirestoreService.updateOwnProfile', () {
    test('persists editable fields without touching locked ones', () async {
      final db = FakeFirebaseFirestore();
      final service = FirestoreService(firestore: db);
      await db.collection('customers').doc('c1').set(customer().toMap());

      final updated = customer().copyWith(
        name: 'Asha K. Rao',
        alternateMobile: '9999999999',
        societyName: 'Lake View',
      );
      await service.updateOwnProfile(updated);

      final saved = await service.getCustomer('c1');
      expect(saved!.name, 'Asha K. Rao');
      expect(saved.alternateMobile, '9999999999');
      expect(saved.societyName, 'Lake View');
      expect(saved.mobile, '9876543210'); // unchanged
    });
  });
}
