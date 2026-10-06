/// When in the day a milk delivery happens: morning or evening.
///
/// Each subscription (one milk type) has one slot, stored as its `timeSlot`
/// ('morning' or 'evening', see [SubscriptionModel.timeSlot]). A customer can
/// have several, e.g. cow in the morning and buffalo in the evening. Morning is
/// the default everywhere, including for records written before this existed.
enum DeliverySlot {
  morning,
  evening;

  String get label => switch (this) {
        DeliverySlot.morning => 'Morning',
        DeliverySlot.evening => 'Evening',
      };

  static DeliverySlot fromName(String? name) =>
      name == 'evening' ? DeliverySlot.evening : DeliverySlot.morning;
}
