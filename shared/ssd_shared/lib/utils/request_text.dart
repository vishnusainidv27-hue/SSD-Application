import 'package:intl/intl.dart';

import '../models/delivery_exception_model.dart';
import '../models/subscription_model.dart';

final DateFormat _full = DateFormat('EEE, dd-MMM-yyyy');
final DateFormat _short = DateFormat('EEE dd-MMM');

/// What a request asks for, e.g. "Cow · Morning: 2 L", "Skip all milk · both
/// slots". The dates are separate: see [requestDates].
String describeRequest(DeliveryExceptionModel e) {
  final milk = switch (e.milkType) {
    null => 'all milk',
    MilkType.cow => 'Cow',
    MilkType.buffalo => 'Buffalo',
  };
  final slot = e.slot?.label ?? 'both slots';
  if (e.type == ExceptionType.skip) return 'Skip $milk · $slot';
  if (e.isResume) return 'Start milk again: $milk · $slot';
  final q = e.requestedQty ?? 0;
  final qty = q < 1 ? '${(q * 1000).round()} ml' : '$q L';
  return '$milk · $slot: $qty';
}

/// When a request applies, for one entry of [groupRequests]: a day
/// ("Tue, 05-Jan-2027"), a range with its number of days, or "From … until
/// changed" (just "From …" for starting milk again).
String requestDates(List<DeliveryExceptionModel> group) {
  final first = group.first;
  if (group.length > 1) {
    return '${_short.format(first.date)} to '
        '${_full.format(group.last.date)} (${group.length} days)';
  }
  if (first.endDate != null) {
    return first.endDate == first.date
        ? '${_full.format(first.date)} (stopped)'
        : '${_short.format(first.date)} to ${_full.format(first.endDate!)} '
            '(stopped)';
  }
  if (first.appliesFrom == ExceptionScope.onward) {
    return 'From ${_full.format(first.date)}'
        '${first.isResume ? '' : ' until changed'}';
  }
  return _full.format(first.date);
}
