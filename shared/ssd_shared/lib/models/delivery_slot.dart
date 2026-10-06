/// When in the day a milk delivery happens: morning or evening.
///
/// A subscription's `timeSlot` is one of 'morning', 'evening' or 'both' (see
/// [SubscriptionModel.timeSlot]); 'both' means two deliveries a day. Morning is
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
