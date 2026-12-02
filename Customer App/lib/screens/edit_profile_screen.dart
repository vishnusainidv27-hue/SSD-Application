import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// Customer edits their own profile (Requirements §5.6). Mobile number and
/// password are never shown here — Admin is the only one who can change
/// them (`AuthService.changeUserPassword`, `CustomerListScreen`'s Reset
/// password action). Pops with the updated [CustomerModel] on success.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({
    super.key,
    required this.customer,
    required this.firestoreService,
  });

  final CustomerModel customer;
  final FirestoreService firestoreService;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController =
      TextEditingController(text: widget.customer.name);
  late final _altMobileController =
      TextEditingController(text: widget.customer.alternateMobile);
  late final _societyController =
      TextEditingController(text: widget.customer.societyName);
  late final _blockController =
      TextEditingController(text: widget.customer.blockName);
  late final _floorController =
      TextEditingController(text: widget.customer.floor);
  late final _flatController =
      TextEditingController(text: widget.customer.flatNumber);
  late final _landmarkController =
      TextEditingController(text: widget.customer.landmark);
  late final _addressController =
      TextEditingController(text: widget.customer.finalAddress);

  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _nameController,
      _altMobileController,
      _societyController,
      _blockController,
      _floorController,
      _flatController,
      _landmarkController,
      _addressController,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _computeFinalAddress() => CustomerModel.buildFinalAddress(
        societyName: _societyController.text,
        blockName: _blockController.text,
        floor: _floorController.text,
        flatNumber: _flatController.text,
        landmark: _landmarkController.text,
      );

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    if (_addressController.text.trim().isEmpty) {
      _addressController.text = _computeFinalAddress();
    }
    final updated = widget.customer.copyWith(
      name: _nameController.text.trim(),
      alternateMobile: _altMobileController.text.trim(),
      societyName: _societyController.text.trim(),
      blockName: _blockController.text.trim(),
      floor: _floorController.text.trim(),
      flatNumber: _flatController.text.trim(),
      landmark: _landmarkController.text.trim(),
      finalAddress: _addressController.text.trim(),
    );
    try {
      await widget.firestoreService.updateOwnProfile(updated);
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            'Could not save your changes. Check your connection and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                        child: CustomerAvatar(
                            customer: widget.customer, radius: 48)),
                    const SizedBox(height: AppSpacing.lg),
                    TextFormField(
                      controller: _nameController,
                      enabled: !_saving,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Full name',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter a name'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextFormField(
                      controller: _altMobileController,
                      enabled: !_saving,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(
                            AuthService.mobileNumberLength),
                      ],
                      validator: AuthService.validateOptionalMobileNumber,
                      decoration: const InputDecoration(
                        labelText: 'Alternate number (optional)',
                        prefixIcon: Icon(Icons.phone_forwarded_outlined),
                      ),
                    ),
                    const SectionHeader('Address', icon: Icons.home_outlined),
                    TextFormField(
                      controller: _societyController,
                      enabled: !_saving,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Society / Colony',
                        prefixIcon: Icon(Icons.apartment_outlined),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter the society or colony name'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _blockController,
                            enabled: !_saving,
                            textCapitalization: TextCapitalization.characters,
                            decoration:
                                const InputDecoration(labelText: 'Block'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: TextFormField(
                            controller: _floorController,
                            enabled: !_saving,
                            decoration:
                                const InputDecoration(labelText: 'Floor'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextFormField(
                      controller: _flatController,
                      enabled: !_saving,
                      decoration: const InputDecoration(
                        labelText: 'Flat / House number',
                        prefixIcon: Icon(Icons.home_outlined),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter the flat or house number'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextFormField(
                      controller: _landmarkController,
                      enabled: !_saving,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Landmark (optional)',
                        prefixIcon: Icon(Icons.flag_outlined),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextFormField(
                      controller: _addressController,
                      enabled: !_saving,
                      minLines: 2,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: 'Final address',
                        helperText:
                            'Auto-built from the fields above — edit if needed.',
                        suffixIcon: IconButton(
                          tooltip: 'Auto-fill from address fields',
                          icon: const Icon(Icons.auto_fix_high),
                          onPressed: _saving
                              ? null
                              : () => setState(() => _addressController.text =
                                  _computeFinalAddress()),
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      Text(_error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: theme.colorScheme.error)),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: _saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Save changes'),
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
