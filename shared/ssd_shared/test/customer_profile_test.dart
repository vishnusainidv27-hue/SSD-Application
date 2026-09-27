import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  CustomerModel customer({String? photo}) => CustomerModel(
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
        profilePhotoBase64: photo,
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

    test('a null profilePhotoBase64 must be passed explicitly to clear it', () {
      final withPhoto = customer(photo: 'abc123');
      final untouched = withPhoto.copyWith(name: 'New name');
      expect(untouched.profilePhotoBase64, 'abc123');

      final cleared = withPhoto.copyWith(profilePhotoBase64: null);
      expect(cleared.profilePhotoBase64, isNull);
    });
  });

  group('FirestoreService.updateOwnProfile', () {
    test('persists editable fields and round-trips the photo', () async {
      final db = FakeFirebaseFirestore();
      final service = FirestoreService(firestore: db);
      await db.collection('customers').doc('c1').set(customer().toMap());

      final updated = customer(photo: 'base64photo').copyWith(
        name: 'Asha K. Rao',
        alternateMobile: '9999999999',
        societyName: 'Lake View',
      );
      await service.updateOwnProfile(updated);

      final saved = await service.getCustomer('c1');
      expect(saved!.name, 'Asha K. Rao');
      expect(saved.alternateMobile, '9999999999');
      expect(saved.societyName, 'Lake View');
      expect(saved.profilePhotoBase64, 'base64photo');
      expect(saved.mobile, '9876543210'); // unchanged
    });
  });
}
