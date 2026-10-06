import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ssd_shared/ssd_shared.dart';

import '../widgets/credentials_share_dialog.dart';
import 'map_picker_screen.dart';

/// Admin form to onboard a new customer (login + profile + address + milk
/// subscription) or, when [customer] is given, edit an existing one
/// (Requirements §4.2, §4.3). Pops with `true` when something was saved.
class AddEditCustomerScreen extends StatefulWidget {
  const AddEditCustomerScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
    required this.pricingService,
    this.customer,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
  final PricingService pricingService;
  final CustomerModel? customer;

  @override
  State<AddEditCustomerScreen> createState() => _AddEditCustomerScreenState();
}

class _AddEditCustomerScreenState extends State<AddEditCustomerScreen> {
  static const int _minPasswordLength = 6; // Firebase Auth minimum
  static const List<double> _quantityPresets = [0.5, 1.0, 1.5, 2.0];
  static const double _customQuantity = -1; // dropdown sentinel
  static const String _passwordChars =
      'abcdefghjkmnpqrstuvwxyz23456789'; // no look-alikes (i, l, o, 0, 1)

  late final Stream<List<PriceModel>> _prices =
      widget.pricingService.watchPrices();

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _mobileController = TextEditingController();
  final _altMobileController = TextEditingController();
  final _passwordController = TextEditingController();
  final _societyController = TextEditingController();
  final _blockController = TextEditingController();
  final _floorController = TextEditingController();
  final _flatController = TextEditingController();
  final _landmarkController = TextEditingController();
  final _addressController = TextEditingController();

  // Per milk type: whether subscribed, the dropdown choice, and a custom value.
  final Map<MilkType, bool> _subscribed = {
    for (final t in MilkType.values) t: false,
  };
  final Map<MilkType, double> _quantityChoice = {
    for (final t in MilkType.values) t: 1.0,
  };
  final Map<MilkType, TextEditingController> _customQuantityControllers = {
    for (final t in MilkType.values) t: TextEditingController(),
  };
  // Which price grade (Admin-only concept — never shown to the customer;
  // see PriceModel.grade) this customer is billed at, per milk type.
  final Map<MilkType, String> _gradeChoice = {
    for (final t in MilkType.values) t: PriceModel.defaultGrade,
  };

  /// Existing subscriptions when editing, so frequency/start date are kept.
  final Map<MilkType, SubscriptionModel> _existingSubscriptions = {};

  double? _latitude;
  double? _longitude;
  late String? _assignedDeliveryBoyId = widget.customer?.assignedDeliveryBoyId;

  bool _loading = false;
  bool _loadingExisting = false;

  /// The day milk starts for this customer. Any date is allowed, including
  /// past ones (up to [_maxBackfillDays] back): saving a past start creates
  /// that customer's earlier delivery entries so they can be marked and billed.
  DateTime _startDate = DateUtils.dateOnly(DateTime.now());
  DateTime? _savedStartDate; // the start the customer already had, if editing

  /// Morning (default), evening or both — applies to every milk type the
  /// customer takes. 'both' means one delivery per slot each day.
  String _timeSlot = SubscriptionModel.defaultTimeSlot;
  static const int _maxBackfillDays = 366;

  DateTime get _earliestStartDate => DateUtils.dateOnly(DateTime.now())
      .subtract(const Duration(days: _maxBackfillDays));
  bool _loadFailed = false;
  String? _error;

  /// Set once the Auth login + profile exist but the customer write failed, so
  /// a retry doesn't try to create the (now existing) login again.
  String? _createdUid;
  String? _createdPassword;

  bool get _isEdit => widget.customer != null;

  @override
  void initState() {
    super.initState();
    final c = widget.customer;
    if (c != null) {
      _nameController.text = c.name;
      _mobileController.text = c.mobile;
      _altMobileController.text = c.alternateMobile;
      _societyController.text = c.societyName;
      _blockController.text = c.blockName;
      _floorController.text = c.floor;
      _flatController.text = c.flatNumber;
      _landmarkController.text = c.landmark;
      _addressController.text = c.finalAddress;
      _latitude = c.latitude;
      _longitude = c.longitude;
      _loadExistingSubscriptions(c.id);
    } else {
      _passwordController.text = _generatePassword();
    }
  }

  @override
  void dispose() {
    for (final c in [
      _nameController,
      _mobileController,
      _altMobileController,
      _passwordController,
      _societyController,
      _blockController,
      _floorController,
      _flatController,
      _landmarkController,
      _addressController,
      ..._customQuantityControllers.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadExistingSubscriptions(String customerId) async {
    setState(() => _loadingExisting = true);
    try {
      final subs = await widget.firestoreService.getSubscriptions(customerId);
      if (!mounted) return;
      setState(() {
        for (final sub in subs) {
          _existingSubscriptions[sub.milkType] = sub;
          _subscribed[sub.milkType] = true;
          _gradeChoice[sub.milkType] = sub.grade;
          if (_quantityPresets.contains(sub.quantityLitres)) {
            _quantityChoice[sub.milkType] = sub.quantityLitres;
          } else {
            _quantityChoice[sub.milkType] = _customQuantity;
            _customQuantityControllers[sub.milkType]!.text =
                sub.quantityLitres.toString();
          }
        }
        if (subs.isNotEmpty) {
          _savedStartDate = subs
              .map((sub) => sub.startDate)
              .reduce((a, b) => a.isBefore(b) ? a : b);
          _startDate = _savedStartDate!;
          _timeSlot = subs.first.timeSlot;
        }
        _loadingExisting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingExisting = false;
        _loadFailed = true;
        _error = 'Could not load the current milk subscription. '
            'Saving now would overwrite it — go back and try again.';
      });
    }
  }

  String _generatePassword() {
    final random = Random.secure();
    return String.fromCharCodes([
      for (var i = 0; i < 8; i++)
        _passwordChars.codeUnitAt(random.nextInt(_passwordChars.length)),
    ]);
  }

  String _computeFinalAddress() => CustomerModel.buildFinalAddress(
        societyName: _societyController.text,
        blockName: _blockController.text,
        floor: _floorController.text,
        flatNumber: _flatController.text,
        landmark: _landmarkController.text,
      );

  void _autoFillAddress() {
    setState(() => _addressController.text = _computeFinalAddress());
  }

  Future<void> _pickLocation() async {
    final current = (_latitude != null && _longitude != null)
        ? LatLng(_latitude!, _longitude!)
        : null;
    final picked = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(initialPosition: current),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _latitude = picked.latitude;
      _longitude = picked.longitude;
    });
  }

  double? _quantityFor(MilkType type) {
    final choice = _quantityChoice[type]!;
    if (choice != _customQuantity) return choice;
    return double.tryParse(_customQuantityControllers[type]!.text.trim());
  }

  List<SubscriptionModel> _buildSubscriptions(String customerId) {
    return [
      for (final type in MilkType.values)
        if (_subscribed[type]!)
          SubscriptionModel(
            id: '${customerId}_${type.name}',
            customerId: customerId,
            milkType: type,
            grade: _gradeChoice[type]!,
            quantityLitres: _quantityFor(type)!,
            frequency: _existingSubscriptions[type]?.frequency ?? 'daily',
            startDate: _startDate,
            timeSlot: _timeSlot,
          ),
    ];
  }

  Future<void> _submit() async {
    if (_loading || _loadingExisting || _loadFailed) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (!_subscribed.values.any((v) => v)) {
      setState(() => _error = 'Select at least one milk type.');
      return;
    }
    if (_startDate.isBefore(_earliestStartDate)) {
      setState(() => _error =
          'Milk can start up to a year back. Pick a later start date.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    if (_addressController.text.trim().isEmpty) {
      _addressController.text = _computeFinalAddress();
    }
    final name = _nameController.text.trim();
    final mobile = AuthService.normalizeMobile(_mobileController.text.trim());

    try {
      final String customerId;
      final String? passwordToShare;
      if (_isEdit) {
        customerId = widget.customer!.id;
        passwordToShare = null;
      } else if (_createdUid != null) {
        customerId = _createdUid!;
        passwordToShare = _createdPassword;
      } else {
        passwordToShare = _passwordController.text;
        customerId = await widget.authService.createUserAccount(
          mobile: mobile,
          password: passwordToShare,
          name: name,
          role: 'customer',
        );
        _createdUid = customerId;
        _createdPassword = passwordToShare;
      }

      final subscriptions = _buildSubscriptions(customerId);
      final customer = CustomerModel(
        id: customerId,
        name: name,
        mobile: mobile,
        alternateMobile: _altMobileController.text.trim(),
        societyName: _societyController.text.trim(),
        blockName: _blockController.text.trim(),
        floor: _floorController.text.trim(),
        flatNumber: _flatController.text.trim(),
        landmark: _landmarkController.text.trim(),
        finalAddress: _addressController.text.trim(),
        latitude: _latitude,
        longitude: _longitude,
        assignedDeliveryBoyId: _assignedDeliveryBoyId,
        milkTypes: [for (final s in subscriptions) s.milkType],
        active: widget.customer?.active ?? true,
      );

      if (_isEdit) {
        await widget.firestoreService.updateCustomer(customer, subscriptions);
      } else {
        await widget.firestoreService.createCustomer(customer, subscriptions);
      }

      // A start date that is today or earlier needs its delivery entries
      // created from that date up to today (idempotent: existing rows, and
      // any marks already made, are left alone).
      final today = DateUtils.dateOnly(DateTime.now());
      final startChanged = _savedStartDate == null || _startDate != _savedStartDate;
      if (startChanged &&
          !_startDate.isAfter(today) &&
          customer.assignedDeliveryBoyId != null) {
        try {
          await DeliveryPlanningService(
            firestoreService: widget.firestoreService,
            pricingService: widget.pricingService,
          ).generateDeliveries(from: _startDate, to: today, customer: customer);
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Saved, but the past delivery entries could not be '
                  'created. Open Delivery tracking for those dates to finish.'),
            ));
          }
        }
      }
      if (!mounted) return;
      setState(() => _loading = false);

      if (!_isEdit) {
        // The password is never stored, so this is Admin's one chance to send
        // it to the customer and keep a record in their own sent messages.
        await showCredentialsShareDialog(
          context,
          title: 'Customer created',
          name: name,
          mobile: mobile,
          password: passwordToShare!,
        );
        if (!mounted) return;
      }
      Navigator.of(context).pop(true);
    } on FirebaseAuthException catch (e) {
      _fail(_messageForAuthError(e));
    } on FirebaseException catch (e) {
      final retryHint = _createdUid != null
          ? ' The login was already created — tap Save again to finish.'
          : '';
      _fail((e.code == 'permission-denied'
              ? 'Permission denied. Check Firestore rules.'
              : 'Could not save the customer (${e.code}).') +
          retryHint);
    } on ArgumentError {
      _fail('Enter a valid 10-digit mobile number.');
    } catch (_) {
      _fail('Something went wrong. Please try again.');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = message;
    });
  }

  String _messageForAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return 'A login for this mobile number already exists.';
      case 'weak-password':
        return 'Password is too weak. Use at least $_minPasswordLength characters.';
      case 'network-request-failed':
        return 'No internet connection. Please try again.';
      case 'operation-not-allowed':
        return 'Email/password sign-in is not enabled in Firebase Auth.';
      default:
        return 'Could not create the login (${e.code}).';
    }
  }

  String _milkLabel(MilkType t) =>
      t == MilkType.cow ? 'Cow milk' : 'Buffalo milk';

  String _quantityLabel(double litres) =>
      litres < 1 ? '${(litres * 1000).round()} ml' : '$litres L';

  static const Map<String, IconData> _sectionIcons = {
    'Customer': Icons.person_outline,
    'Address': Icons.home_outlined,
    'Delivery': Icons.two_wheeler_outlined,
    'Milk subscription': Icons.local_drink_outlined,
  };

  Future<void> _pickStartDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: _startDate.isBefore(_earliestStartDate)
          ? _startDate
          : _earliestStartDate,
      lastDate: DateTime(today.year + 1, today.month, today.day),
      helpText: 'Milk starts from',
    );
    if (picked != null) {
      setState(() => _startDate = DateUtils.dateOnly(picked));
    }
  }

  Widget _sectionTitle(String text) => SectionHeader(
        text,
        icon: _sectionIcons[text],
        topGap: text != 'Customer',
      );

  Widget _gap() => const SizedBox(height: 16);

  /// Grades currently defined for [type] (see [PriceModel.grade]), Standard
  /// first. Always has at least one entry so the dropdown never has nothing
  /// to show, even before Admin has set up any price for this type yet.
  List<String> _gradesFor(MilkType type, List<PriceModel> prices) {
    final grades = PricingService.gradesFromPriceList(type, prices);
    return grades.isEmpty ? [PriceModel.defaultGrade] : grades;
  }

  Widget _milkSection(MilkType type, List<String> grades) {
    final enabled = !_loading && !_loadingExisting;
    // The dropdown's value must be one of `grades`; if the previously chosen
    // one somehow isn't (e.g. still loading), fall back to the first so it
    // never crashes with a missing DropdownMenuItem.
    final gradeValue =
        grades.contains(_gradeChoice[type]) ? _gradeChoice[type] : grades.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(_milkLabel(type)),
          value: _subscribed[type],
          onChanged: enabled
              ? (v) => setState(() => _subscribed[type] = v ?? false)
              : null,
        ),
        if (_subscribed[type]!) ...[
          if (grades.length > 1) ...[
            DropdownButtonFormField<String>(
              initialValue: gradeValue,
              decoration: const InputDecoration(
                labelText: 'Milk grade',
                helperText: 'Admin-only — the customer never sees this.',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final g in grades)
                  DropdownMenuItem(value: g, child: Text(g)),
              ],
              onChanged: enabled
                  ? (v) =>
                      setState(() => _gradeChoice[type] = v ?? grades.first)
                  : null,
            ),
            const SizedBox(height: 12),
          ],
          DropdownButtonFormField<double>(
            initialValue: _quantityChoice[type],
            decoration: const InputDecoration(
              labelText: 'Quantity per day',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final q in _quantityPresets)
                DropdownMenuItem(value: q, child: Text(_quantityLabel(q))),
              const DropdownMenuItem(
                  value: _customQuantity, child: Text('Custom…')),
            ],
            onChanged: enabled
                ? (v) => setState(() => _quantityChoice[type] = v ?? 1.0)
                : null,
          ),
          if (_quantityChoice[type] == _customQuantity) ...[
            const SizedBox(height: 12),
            TextFormField(
              controller: _customQuantityControllers[type],
              enabled: enabled,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Custom quantity (litres)',
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                final q = double.tryParse(v?.trim() ?? '');
                return (q == null || q <= 0)
                    ? 'Enter a quantity above 0'
                    : null;
              },
            ),
          ],
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = !_loading;

    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Edit customer' : 'Add customer')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionTitle('Customer'),
                    TextFormField(
                      controller: _nameController,
                      enabled: enabled,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Full name',
                        prefixIcon: Icon(Icons.person_outline),
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter a name'
                          : null,
                    ),
                    _gap(),
                    TextFormField(
                      controller: _mobileController,
                      // The mobile number is the login ID, so it can't change.
                      enabled: enabled && !_isEdit && _createdUid == null,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(
                            AuthService.mobileNumberLength),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Mobile number (login ID)',
                        helperText:
                            _isEdit ? 'Login ID cannot be changed.' : null,
                        prefixIcon: const Icon(Icons.phone_outlined),
                        border: const OutlineInputBorder(),
                      ),
                      validator: AuthService.validateMobileNumber,
                    ),
                    _gap(),
                    TextFormField(
                      controller: _altMobileController,
                      enabled: enabled,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(
                            AuthService.mobileNumberLength),
                      ],
                      validator: AuthService.validateOptionalMobileNumber,
                      decoration: const InputDecoration(
                        labelText: 'Alternate number (optional)',
                        prefixIcon: Icon(Icons.phone_forwarded_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (!_isEdit) ...[
                      _gap(),
                      TextFormField(
                        controller: _passwordController,
                        enabled: enabled && _createdUid == null,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          helperText: 'Shown again after saving so you can '
                              'send it to the customer.',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: 'Generate a new password',
                            icon: const Icon(Icons.autorenew),
                            onPressed: enabled && _createdUid == null
                                ? () => setState(() => _passwordController
                                    .text = _generatePassword())
                                : null,
                          ),
                        ),
                        validator: (v) =>
                            (v == null || v.length < _minPasswordLength)
                                ? 'Use at least $_minPasswordLength characters'
                                : null,
                      ),
                    ],
                    _sectionTitle('Address'),
                    TextFormField(
                      controller: _societyController,
                      enabled: enabled,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Society / Colony',
                        prefixIcon: Icon(Icons.apartment_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter the society or colony name'
                          : null,
                    ),
                    _gap(),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _blockController,
                            enabled: enabled,
                            textCapitalization: TextCapitalization.characters,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Block',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _floorController,
                            enabled: enabled,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Floor',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    _gap(),
                    TextFormField(
                      controller: _flatController,
                      enabled: enabled,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Flat / House number',
                        prefixIcon: Icon(Icons.home_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter the flat or house number'
                          : null,
                    ),
                    _gap(),
                    TextFormField(
                      controller: _landmarkController,
                      enabled: enabled,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Landmark (optional)',
                        prefixIcon: Icon(Icons.flag_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    _gap(),
                    TextFormField(
                      controller: _addressController,
                      enabled: enabled,
                      minLines: 2,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: 'Final address',
                        helperText: 'Auto-built from the fields above — '
                            'edit if needed.',
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: 'Auto-fill from address fields',
                          icon: const Icon(Icons.auto_fix_high),
                          onPressed: enabled ? _autoFillAddress : null,
                        ),
                      ),
                    ),
                    _gap(),
                    OutlinedButton.icon(
                      onPressed: enabled ? _pickLocation : null,
                      icon: const Icon(Icons.place_outlined),
                      label: Text(_latitude == null
                          ? 'Pick location on map'
                          : 'Pin set: ${_latitude!.toStringAsFixed(5)}, '
                              '${_longitude!.toStringAsFixed(5)} (change)'),
                    ),
                    _sectionTitle('Delivery'),
                    StreamBuilder<List<DeliveryBoyModel>>(
                      stream: widget.firestoreService.watchDeliveryBoys(),
                      builder: (context, snapshot) {
                        final boys =
                            snapshot.data ?? const <DeliveryBoyModel>[];
                        // Firestore rules mean this list starts empty for one
                        // frame while the stream connects — if the currently
                        // assigned boy isn't in [boys] yet (still loading, or
                        // genuinely deactivated/removed since assignment),
                        // add a placeholder item for their id so `initialValue`
                        // always matches exactly one item. Omitting this
                        // crashes DropdownButtonFormField on that first frame.
                        final assignedMissing = _assignedDeliveryBoyId !=
                                null &&
                            !boys.any((b) => b.id == _assignedDeliveryBoyId);
                        return DropdownButtonFormField<String?>(
                          initialValue: _assignedDeliveryBoyId,
                          decoration: const InputDecoration(
                            labelText: 'Assigned delivery boy (optional)',
                            prefixIcon: Icon(Icons.two_wheeler_outlined),
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                                value: null, child: Text('Unassigned')),
                            for (final b in boys)
                              DropdownMenuItem(
                                  value: b.id, child: Text(b.name)),
                            if (assignedMissing)
                              DropdownMenuItem(
                                value: _assignedDeliveryBoyId,
                                child: Text(snapshot.hasData
                                    ? 'Unknown delivery boy'
                                    : 'Loading…'),
                              ),
                          ],
                          onChanged: enabled
                              ? (v) =>
                                  setState(() => _assignedDeliveryBoyId = v)
                              : null,
                        );
                      },
                    ),
                    _sectionTitle('Milk subscription'),
                    Text('Delivery time',
                        style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: AppSpacing.xs),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                            value: SubscriptionModel.morning,
                            label: Text('Morning'),
                            icon: Icon(Icons.wb_sunny_outlined)),
                        ButtonSegment(
                            value: SubscriptionModel.evening,
                            label: Text('Evening'),
                            icon: Icon(Icons.nights_stay_outlined)),
                        ButtonSegment(
                            value: SubscriptionModel.both,
                            label: Text('Both')),
                      ],
                      selected: {_timeSlot},
                      onSelectionChanged: enabled
                          ? (choice) => setState(() => _timeSlot = choice.first)
                          : null,
                    ),
                    _gap(),
                    OutlinedButton.icon(
                      onPressed: enabled ? _pickStartDate : null,
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                          'Milk starts from: ${DateFormat('d MMM yyyy').format(_startDate)} (change)'),
                    ),
                    _gap(),
                    StreamBuilder<List<PriceModel>>(
                      stream: _prices,
                      builder: (context, snapshot) {
                        final prices = snapshot.data ?? const <PriceModel>[];
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final type in MilkType.values)
                              _milkSection(type, _gradesFor(type, prices)),
                          ],
                        );
                      },
                    ),
                    if (_loadingExisting)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: LinearProgressIndicator(),
                      ),
                    if (_error != null) ...[
                      _gap(),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: (_loading || _loadingExisting || _loadFailed)
                          ? null
                          : _submit,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: _loading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(
                                _isEdit ? 'Save changes' : 'Create customer'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
