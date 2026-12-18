import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ssd_shared/ssd_shared.dart';
import '../utils/auth_error_message.dart';

import '../widgets/credentials_share_dialog.dart';
import 'map_picker_screen.dart';

/// Admin form to onboard a new customer (login + profile + address + milk
/// subscription) or, when [customer] is given, edit an existing one
/// (Requirements §4.2, §4.3). Pops with `true` when something was saved.
/// One milk line on a customer: a milk type delivered in one slot.
typedef _Line = (MilkType, DeliverySlot);

final List<_Line> _allLines = [
  for (final slot in DeliverySlot.values)
    for (final type in MilkType.values) (type, slot),
];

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

  // Per milk line (milk type + slot): whether subscribed, the quantity choice,
  // a custom value, and the price grade (Admin-only; see PriceModel.grade).
  final Map<_Line, bool> _subscribed = {for (final l in _allLines) l: false};
  final Map<_Line, double> _quantityChoice = {
    for (final l in _allLines) l: 1.0
  };
  final Map<_Line, TextEditingController> _customQuantityControllers = {
    for (final l in _allLines) l: TextEditingController(),
  };
  final Map<_Line, String> _gradeChoice = {
    for (final l in _allLines) l: PriceModel.defaultGrade,
  };

  /// Existing subscriptions when editing, so frequency/start date are kept.
  final Map<_Line, SubscriptionModel> _existingSubscriptions = {};

  double? _latitude;
  double? _longitude;
  late String? _assignedDeliveryBoyId = widget.customer?.assignedDeliveryBoyId;

  /// The customer's delivery shift (their default slot, see
  /// [CustomerModel.shift]). Existing customers without one show Morning.
  late DeliverySlot _shift = widget.customer?.shift ?? DeliverySlot.morning;

  /// Bottle or bucket customer (see [CustomerModel.packing]). New customers
  /// and existing ones without the setting are Bottle.
  late PackingType _packing = widget.customer?.packing ?? PackingType.bottle;

  bool _loading = false;
  bool _loadingExisting = false;

  /// The day milk starts for this customer. Any date is allowed, including
  /// past ones (up to [_maxBackfillDays] back): saving a past start creates
  /// that customer's earlier delivery entries so they can be marked and billed.
  DateTime _startDate = DateUtils.dateOnly(DateTime.now());
  DateTime? _savedStartDate; // the start the customer already had, if editing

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

  /// A new customer starts with the default delivery boy (the only active
  /// one) chosen, instead of Unassigned. Admin can still change it.
  Future<void> _preselectDefaultDeliveryBoy() async {
    try {
      final boy = await widget.firestoreService.defaultDeliveryBoyId();
      if (boy != null && mounted && _assignedDeliveryBoyId == null) {
        setState(() => _assignedDeliveryBoyId = boy);
      }
    } catch (_) {
      // Offline: stays Unassigned; saving still assigns the default.
    }
  }

  @override
  void initState() {
    super.initState();
    if (!_isEdit) _preselectDefaultDeliveryBoy();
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
          _existingSubscriptions[(sub.milkType, sub.slot)] = sub;
          _subscribed[(sub.milkType, sub.slot)] = true;
          _gradeChoice[(sub.milkType, sub.slot)] = sub.grade;
          if (_quantityPresets.contains(sub.quantityLitres)) {
            _quantityChoice[(sub.milkType, sub.slot)] = sub.quantityLitres;
          } else {
            _quantityChoice[(sub.milkType, sub.slot)] = _customQuantity;
            _customQuantityControllers[(sub.milkType, sub.slot)]!.text =
                sub.quantityLitres.toString();
          }
        }
        if (subs.isNotEmpty) {
          _savedStartDate = subs
              .map((sub) => sub.startDate)
              .reduce((a, b) => a.isBefore(b) ? a : b);
          _startDate = _savedStartDate!;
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

  /// Changes the customer's shift and moves every subscribed milk line from
  /// the other slot into it, keeping its quantity, grade and start date.
  /// A milk the customer already takes in the new shift is left as it is,
  /// so nothing is merged or lost. Today's and later planned deliveries
  /// follow on save ([DeliveryPlanningService.refreshCustomer]).
  void _changeShift(DeliverySlot to) {
    if (to == _shift) return;
    final from = _shift;
    var moved = 0;
    var kept = 0;
    setState(() {
      _shift = to;
      for (final type in MilkType.values) {
        final src = (type, from);
        final dst = (type, to);
        if (!_subscribed[src]!) continue;
        if (_subscribed[dst]!) {
          kept++;
          continue;
        }
        _subscribed[dst] = true;
        _quantityChoice[dst] = _quantityChoice[src]!;
        _customQuantityControllers[dst]!.text =
            _customQuantityControllers[src]!.text;
        _gradeChoice[dst] = _gradeChoice[src]!;
        final existing = _existingSubscriptions[src];
        if (existing != null) _existingSubscriptions[dst] = existing;
        _subscribed[src] = false;
        moved++;
      }
    });
    if (moved == 0 && kept == 0) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text([
        if (moved > 0)
          'Moved $moved milk line${moved == 1 ? '' : 's'} to ${to.label}.',
        if (kept > 0)
          '$kept milk already delivered in both slots, left as it is.',
      ].join(' ')),
    ));
  }

  double? _quantityFor(_Line line) {
    final choice = _quantityChoice[line]!;
    if (choice != _customQuantity) return choice;
    return double.tryParse(_customQuantityControllers[line]!.text.trim());
  }

  List<SubscriptionModel> _buildSubscriptions(String customerId) {
    return [
      for (final line in _allLines)
        if (_subscribed[line]!)
          SubscriptionModel(
            id: SubscriptionModel.idFor(customerId, line.$1, line.$2),
            customerId: customerId,
            milkType: line.$1,
            grade: _gradeChoice[line]!,
            quantityLitres: _quantityFor(line)!,
            frequency: _existingSubscriptions[line]?.frequency ?? 'daily',
            startDate: _startDate,
            timeSlot: line.$2.name,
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
        String? uid;
        try {
          uid = await widget.authService.createUserAccount(
            mobile: mobile,
            password: passwordToShare,
            name: name,
            role: 'customer',
          );
        } on FirebaseAuthException catch (e) {
          if (e.code != 'email-already-in-use') rethrow;
          uid = await _recoverExistingLogin(mobile, passwordToShare, name);
          if (uid == null) return; // _fail already explained why
        }
        customerId = uid;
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
        milkTypes: {for (final s in subscriptions) s.milkType}.toList(),
        active: widget.customer?.active ?? true,
        shift: _shift,
        packing: _packing,
      );

      if (_isEdit) {
        await widget.firestoreService.updateCustomer(customer, subscriptions);
      } else {
        try {
          await widget.firestoreService.createCustomer(customer, subscriptions);
        } catch (_) {
          // Don't leave a login without a customer profile behind: it could
          // sign in to an empty profile, is missing from the Customers list,
          // and blocks adding this number again. Remove it so a retry starts
          // clean.
          try {
            await widget.authService.deleteUserAccount(
              mobile: mobile,
              password: passwordToShare!,
              deleteProfile: widget.firestoreService.deleteUserProfile,
            );
            _createdUid = null;
            _createdPassword = null;
          } catch (_) {}
          rethrow;
        }
      }

      // Update the delivery list straight away: rows already made for today
      // and later take the new quantity, milk type, grade and delivery boy
      // (rows already delivered, and past days, are left alone), and today's
      // missing rows are created. A start date in the past also needs its
      // earlier days created (idempotent: existing rows and marks are kept).
      final today = DateUtils.dateOnly(DateTime.now());
      final startChanged =
          _savedStartDate == null || _startDate != _savedStartDate;
      final planning = DeliveryPlanningService(
        firestoreService: widget.firestoreService,
        pricingService: widget.pricingService,
      );
      try {
        await planning.refreshCustomer(customer.id);
        if (startChanged &&
            _startDate.isBefore(today) &&
            customer.assignedDeliveryBoyId != null) {
          await planning.generateDeliveries(
              from: _startDate, to: today, customer: customer);
        }
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Saved, but the delivery list could not be updated. '
                'Open Delivery tracking and tap Refresh to finish.'),
          ));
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
          : (_isEdit ? '' : ' Nothing was saved — tap Save to try again.');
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

  /// The mobile number already has a login but (usually) no customer: an
  /// earlier create stopped after the login was made, or a delete removed the
  /// profile but not the login. That login can't sign in (no customer
  /// profile) and blocked creating the customer again.
  ///
  /// If [password] is that login's password, its uid is returned and the
  /// `users` profile is (re)written as an active customer, so the normal save
  /// continues and the customer can log in. Otherwise returns null after
  /// explaining the problem with [_fail].
  Future<String?> _recoverExistingLogin(
      String mobile, String password, String name) async {
    final String uid;
    try {
      uid = await widget.authService
          .uidForExistingLogin(mobile: mobile, password: password);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'network-request-failed') {
        _fail('No internet connection. Please try again.');
      } else {
        _fail('A login for $mobile already exists from an earlier attempt, '
            'with a different password. Enter the password used then and tap '
            'Save again — or delete that login in Firebase Console → '
            'Authentication (search $mobile@ssdfarm.app) and try again.');
      }
      return null;
    }

    final fs = widget.firestoreService;
    final existing = await fs.getCustomer(uid);
    if (existing != null) {
      _fail('This number already belongs to customer "${existing.name}". '
          'Find them in the customer list (check the Inactive filter too).');
      return null;
    }
    final role = await fs.getUserRole(uid);
    if (role != null && role != 'customer') {
      _fail('This number is already used by a '
          '${role == 'deliveryBoy' ? 'delivery boy' : role} login.');
      return null;
    }
    await fs.restoreCustomerLogin(uid: uid, name: name, mobile: mobile);
    return uid;
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = message;
    });
  }

  String _messageForAuthError(FirebaseAuthException e) =>
      createLoginErrorMessage(e, minPassword: _minPasswordLength);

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

  Widget _milkSection(MilkType type, DeliverySlot slot, List<String> grades) {
    final key = (type, slot);
    final enabled = !_loading && !_loadingExisting;
    // The dropdown's value must be one of `grades`; if the previously chosen
    // one somehow isn't (e.g. still loading), fall back to the first so it
    // never crashes with a missing DropdownMenuItem.
    final gradeValue =
        grades.contains(_gradeChoice[key]) ? _gradeChoice[key] : grades.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(_milkLabel(type)),
          value: _subscribed[key],
          onChanged: enabled
              ? (v) => setState(() => _subscribed[key] = v ?? false)
              : null,
        ),
        if (_subscribed[key]!) ...[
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
                  ? (v) => setState(() => _gradeChoice[key] = v ?? grades.first)
                  : null,
            ),
            const SizedBox(height: 12),
          ],
          DropdownButtonFormField<double>(
            initialValue: _quantityChoice[key],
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
                ? (v) => setState(() => _quantityChoice[key] = v ?? 1.0)
                : null,
          ),
          if (_quantityChoice[key] == _customQuantity) ...[
            const SizedBox(height: 12),
            TextFormField(
              controller: _customQuantityControllers[key],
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
                          // Rebuilt when the default is preselected after
                          // the form opened (initialValue is read once).
                          key: ValueKey(_assignedDeliveryBoyId),
                          initialValue: _assignedDeliveryBoyId,
                          decoration: const InputDecoration(
                            labelText: 'Assigned delivery boy',
                            helperText:
                                'Set automatically while there is one delivery boy',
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
                    Text('Delivery shift',
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    SegmentedButton<DeliverySlot>(
                      segments: const [
                        ButtonSegment(
                          value: DeliverySlot.morning,
                          icon: Icon(Icons.wb_sunny_outlined),
                          label: Text('Morning'),
                        ),
                        ButtonSegment(
                          value: DeliverySlot.evening,
                          icon: Icon(Icons.nights_stay_outlined),
                          label: Text('Evening'),
                        ),
                      ],
                      selected: {_shift},
                      onSelectionChanged:
                          enabled ? (s) => _changeShift(s.first) : null,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'All of this customer\'s milk is delivered in this '
                      'shift. Changing it moves all their milk.',
                      style: theme.textTheme.bodySmall,
                    ),
                    _gap(),
                    Text('Packing',
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    SegmentedButton<PackingType>(
                      segments: const [
                        ButtonSegment(
                          value: PackingType.bottle,
                          icon: Icon(Icons.local_drink_outlined),
                          label: Text('Bottle'),
                        ),
                        ButtonSegment(
                          value: PackingType.bucket,
                          icon: Icon(Icons.shopping_basket_outlined),
                          label: Text('Bucket'),
                        ),
                      ],
                      selected: {_packing},
                      onSelectionChanged: enabled
                          ? (s) => setState(() => _packing = s.first)
                          : null,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _packing == PackingType.bucket
                          ? 'Each milk goes in one bucket of their quantity, '
                              'e.g. 9 L = one 9 L bucket. Not counted in '
                              'bottles.'
                          : 'Packed in 1 L and 0.5 L bottles, e.g. 2.5 L = '
                              'two 1 L and one 0.5 L bottle.',
                      style: theme.textTheme.bodySmall,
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
                            // Only the shift's milk list: the Morning/Evening
                            // tabs above pick the slot. The other slot is
                            // shown only for an existing customer who already
                            // takes milk there (split before shifts existed),
                            // so that milk is never hidden while still being
                            // delivered; unticking it removes it.
                            for (final type in MilkType.values)
                              _milkSection(
                                  type, _shift, _gradesFor(type, prices)),
                            for (final other in DeliverySlot.values.where((s) =>
                                s != _shift &&
                                MilkType.values
                                    .any((t) => _subscribed[(t, s)]!))) ...[
                              const Divider(height: 24),
                              Text(
                                'Also delivered in the ${other.label}',
                                style: theme.textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                'This customer already takes milk in the '
                                '${other.label}. Untick it to deliver only '
                                'in the ${_shift.label} shift.',
                                style: theme.textTheme.bodySmall,
                              ),
                              for (final type in MilkType.values)
                                if (_subscribed[(type, other)]!)
                                  _milkSection(
                                      type, other, _gradesFor(type, prices)),
                            ],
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
