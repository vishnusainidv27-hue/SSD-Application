import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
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
  // A base64 JPEG comfortably stays a few tens of KB at this size/quality —
  // Firestore's 1 MiB document limit isn't a concern (see CustomerModel's
  // profilePhotoBase64 doc comment for why this lives in Firestore at all
  // rather than Cloud Storage).
  static const int _photoMaxDimension = 480;
  static const int _photoQuality = 70;

  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(text: widget.customer.name);
  late final _altMobileController =
      TextEditingController(text: widget.customer.alternateMobile);
  late final _societyController = TextEditingController(text: widget.customer.societyName);
  late final _blockController = TextEditingController(text: widget.customer.blockName);
  late final _floorController = TextEditingController(text: widget.customer.floor);
  late final _flatController = TextEditingController(text: widget.customer.flatNumber);
  late final _landmarkController = TextEditingController(text: widget.customer.landmark);
  late final _addressController = TextEditingController(text: widget.customer.finalAddress);

  /// `null` = keep the existing photo unchanged; empty string = remove it.
  String? _newPhotoBase64;
  bool _photoRemoved = false;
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

  String? get _effectivePhoto =>
      _photoRemoved ? null : (_newPhotoBase64 ?? widget.customer.profilePhotoBase64);

  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.of(context).pop(ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.of(context).pop(ImageSource.camera),
            ),
            if (_effectivePhoto != null)
              ListTile(
                leading: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
                title: Text('Remove photo',
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
                onTap: () {
                  setState(() {
                    _photoRemoved = true;
                    _newPhotoBase64 = null;
                  });
                  Navigator.of(context).pop();
                },
              ),
          ],
        ),
      ),
    );
    if (source == null) return;
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: _photoMaxDimension.toDouble(),
        maxHeight: _photoMaxDimension.toDouble(),
        imageQuality: _photoQuality,
      );
      if (picked == null) return;
      final bytes = await File(picked.path).readAsBytes();
      if (!mounted) return;
      setState(() {
        _newPhotoBase64 = base64Encode(bytes);
        _photoRemoved = false;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Could not use that photo. Try another.')));
    }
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
      profilePhotoBase64: _effectivePhoto,
    );
    try {
      await widget.firestoreService.updateOwnProfile(updated);
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save your changes. Check your connection and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final previewCustomer = widget.customer.copyWith(profilePhotoBase64: _effectivePhoto);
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
                      child: GestureDetector(
                        onTap: _saving ? null : _pickPhoto,
                        child: Stack(
                          children: [
                            CustomerAvatar(customer: previewCustomer, radius: 48),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: const BoxDecoration(
                                  color: AppTheme.brandGold,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.camera_alt, size: 16, color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    TextFormField(
                      controller: _nameController,
                      enabled: !_saving,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Full name',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextFormField(
                      controller: _altMobileController,
                      enabled: !_saving,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(15),
                      ],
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
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Enter the society or colony name' : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _blockController,
                            enabled: !_saving,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(labelText: 'Block'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: TextFormField(
                            controller: _floorController,
                            enabled: !_saving,
                            decoration: const InputDecoration(labelText: 'Floor'),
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
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Enter the flat or house number' : null,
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
                        helperText: 'Auto-built from the fields above — edit if needed.',
                        suffixIcon: IconButton(
                          tooltip: 'Auto-fill from address fields',
                          icon: const Icon(Icons.auto_fix_high),
                          onPressed:
                              _saving ? null : () => setState(() => _addressController.text = _computeFinalAddress()),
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
                                child: CircularProgressIndicator(strokeWidth: 2),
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
