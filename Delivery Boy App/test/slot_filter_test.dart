import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';
import 'package:delivery_boy_app/utils/delivery_list_entry.dart';

void main() {
  DeliveryListEntry entry(String name, DeliverySlot slot) => DeliveryListEntry(
        delivery: DeliveryModel(
          customerId: name,
          date: DateTime(2026, 9, 25),
          milkType: MilkType.cow,
          quantityLitres: 1,
          rateApplied: 60,
          status: DeliveryStatus.pending,
          timeSlot: slot,
        ),
        customer: CustomerModel(
          id: name,
          name: name,
          mobile: '9999999999',
          societyName: 'Green Valley',
          blockName: 'A',
          floor: '1',
          flatNumber: '101',
          landmark: '',
          finalAddress: '',
        ),
      );

  final entries = [
    entry('Asha', DeliverySlot.morning),
    entry('Ravi', DeliverySlot.evening),
  ];

  test('no slot filter shows both slots', () {
    expect(filterDeliveryEntries(entries), hasLength(2));
  });

  test('slot filter keeps only that slot', () {
    final evening = filterDeliveryEntries(entries, slot: DeliverySlot.evening);
    expect(evening.map((e) => e.customer.name), ['Ravi']);
  });

  test('slot and search combine', () {
    expect(
      filterDeliveryEntries(entries,
          query: 'asha', slot: DeliverySlot.evening),
      isEmpty,
    );
  });
}
