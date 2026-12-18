/// How a customer's milk is packed: in bottles (1 L and 0.5 L) or in one
/// bucket of exactly their quantity, per milk (stored on the customer as
/// `packing`: 'bottle' or 'bucket').
///
/// Customers saved before this existed have no `packing` field and read as
/// [bottle], so their packing count is unchanged. Only Admin can change it.
enum PackingType {
  bottle,
  bucket;

  String get label => switch (this) {
        PackingType.bottle => 'Bottle',
        PackingType.bucket => 'Bucket',
      };

  static PackingType fromName(String? name) =>
      name == 'bucket' ? PackingType.bucket : PackingType.bottle;
}
