import 'package:flutter/material.dart';
import 'package:flutter_typeahead/flutter_typeahead.dart';
import 'package:get/get.dart';

import '../config.dart';
import '../data/models.dart';
import '../data/session.dart';
import '../data/vehicles.dart';
import '../main.dart';
import '../ui/images.dart';
import '../ui/messenger.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'card_form_controller.dart';
import 'outbox.dart';
import 'phone_shell.dart';
import 'widgets/form_section.dart';
import 'widgets/upload_progress.dart';

/// The work-order form. Without a card it is the "Add" tab; with one
/// (`/card/<id>/edit`) it edits that card.
class CardFormScreen extends StatelessWidget {
  const CardFormScreen({super.key, this.existing});

  /// The card to edit; null for a new card.
  final JobCard? existing;

  @override
  Widget build(BuildContext context) {
    final c = Get.put(CardFormController(existing: existing), tag: existing?.id ?? 'new');
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        leading: c.isNew
            ? FittedBox(child: TextButton(onPressed: c.reset, child: const Text('Clear')))
            : IconButton(onPressed: Get.back, icon: const Icon(Icons.arrow_back)),
        centerTitle: true,
        title: const Text('Work Order'),
        actions: [
          if (!c.isNew)
            IconButton(tooltip: 'Delete card', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(context, c)),
          IconButton(tooltip: 'Save', icon: const Icon(Icons.done), onPressed: () => _save(context, c)),
        ],
      ),
      body: GestureDetector(
        // Tapping empty space closes the keyboard.
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: Obx(() {
          if (c.saving.value) return _Progress(controller: c);
          return _Form(controller: c, showErrors: c.showErrors.value, onSave: () => _save(context, c));
        }),
      ),
    );
  }

  Future<void> _save(BuildContext context, CardFormController c) async {
    if (c.saving.value) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (!(c.formKey.currentState?.validate() ?? false)) {
      c.showErrors.value = true;
      showToast(context, 'Please fill in the fields marked in red');
      return;
    }
    if (c.needsBranch) {
      showToast(context, 'Choose the branch for this card');
      return;
    }
    final result = await c.save();
    if (c.isNew) {
      if (result == SaveResult.failed) return;
      c.reset();
      PhoneShellController.to.showHome();
      showAppBanner(
        result == SaveResult.sent ? 'Card saved' : 'Saved on this phone',
        result == SaveResult.sent
            ? ''
            : 'There is no connection to the server. The card uploads by itself as soon as there is.',
      );
    } else if (result == SaveResult.sent) {
      Get.back();
      showAppBanner('Changes saved', '');
    } else if (context.mounted) {
      showToast(context, c.saveError.value ?? 'Could not save the changes');
    }
  }

  Future<void> _delete(BuildContext context, CardFormController c) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete this card?',
      message: 'The card disappears from every list. Its photos wait under "Old data" on the web portal '
          'until an admin deletes them for good.',
      confirmLabel: 'Delete',
      danger: true,
    );
    if (!ok) return;
    final error = await c.deleteCard();
    if (error != null) {
      if (context.mounted) showToast(context, error);
      return;
    }
    Get.until((route) => route.settings.name == Routes.home);
    showAppBanner('Card deleted', '');
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.controller});
  final CardFormController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (!c.isNew) {
      return Obx(() => UploadProgressView(stage: c.saveStage.value, done: c.saveDone.value, total: c.saveTotal.value));
    }
    // A new card is sent by the outbox, which reports its own progress.
    return Obx(() {
      Outbox.to.tick.value;
      final card = c.pendingCard;
      final total = card?.photos.length ?? 0;
      return UploadProgressView(
        stage: card?.cardId == null ? 'Creating the card' : 'Uploading photos',
        done: card?.photosDone ?? 0,
        total: total,
      );
    });
  }
}

class _Form extends StatelessWidget {
  const _Form({required this.controller, required this.showErrors, required this.onSave});

  final CardFormController controller;
  final bool showErrors;
  final VoidCallback onSave;

  Future<void> _scan(BuildContext context, Future<String?> Function() scan) async {
    final message = await scan();
    if (message != null && context.mounted) showToast(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Form(
      key: c.formKey,
      autovalidateMode: showErrors ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (c.isNew) _BranchPicker(controller: c),
          Obx(() {
            final history = c.history.value;
            if (history == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _ReturningCar(history: history, onFill: c.fillFromHistory),
            );
          }),
          FormSection(
            title: 'Customer',
            icon: Icons.person_outline,
            children: [
              _field(label: 'Customer name', controller: c.customerName),
              _field(label: 'Phone number', controller: c.phone, keyboard: TextInputType.phone),
              _field(label: 'E-mail address', controller: c.email, keyboard: TextInputType.emailAddress),
            ],
          ),
          const SizedBox(height: 12),
          FormSection(
            title: 'Vehicle',
            icon: Icons.directions_car_outlined,
            children: [
              _suggest(
                label: 'Car brand',
                hint: 'Pick or type the brand',
                controller: c.brand,
                options: () => c.catalogue.brands,
                onChanged: c.brandPicked,
              ),
              _suggest(
                label: 'Car model',
                hint: 'Pick or type the model',
                controller: c.model,
                options: () => c.catalogue.modelsOf(c.brand.text),
                onChanged: c.modelPicked,
              ),
              _suggest(
                label: 'Trim',
                hint: 'Pick or type the trim (optional)',
                controller: c.trim,
                options: () => c.catalogue.trimsOf(c.brand.text, c.model.text),
                required: false,
              ),
              _suggest(
                label: 'Year',
                hint: 'Pick or type the year (optional)',
                controller: c.year,
                options: VehicleCatalogue.years,
                required: false,
                keyboard: TextInputType.number,
              ),
              _suggest(label: 'Colour', hint: 'Pick or type the colour', controller: c.color, options: () => c.colors),
              Obx(() => _field(
                    label: 'Plate number',
                    controller: c.plate,
                    required: true,
                    suffix: _scanButton(
                      tooltip: 'Read the plate from a photo',
                      busy: c.scanning.value == 'plate',
                      onTap: () => _scan(context, c.scanPlate),
                    ),
                  )),
              Obx(() => _field(
                    label: 'Mileage (km)',
                    controller: c.mileage,
                    required: true,
                    keyboard: TextInputType.number,
                    suffix: _scanButton(
                      tooltip: 'Read the mileage from a photo of the dashboard',
                      busy: c.scanning.value == 'mileage',
                      onTap: () => _scan(context, c.scanMileage),
                    ),
                  )),
              Obx(() => _field(
                    label: 'Chassis number',
                    controller: c.chassis,
                    capitalize: true,
                    suffix: _scanButton(
                      tooltip: 'Read the chassis number from a photo',
                      busy: c.scanning.value == 'chassis',
                      onTap: () => _scan(context, c.scanChassis),
                    ),
                  )),
            ],
          ),
          const SizedBox(height: 12),
          FormSection(
            title: 'Received on',
            icon: Icons.event_outlined,
            trailing: OutlinedButton.icon(
              onPressed: () => c.pickDate(context),
              icon: const Icon(Icons.calendar_today_outlined, size: 16),
              label: const Text('Change'),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Obx(() => Text(c.receivedOnText, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
              ),
              _CommentBox(controller: c.comments),
            ],
          ),
          const SizedBox(height: 12),
          FormSection(
            title: 'Fuel level',
            icon: Icons.local_gas_station_outlined,
            children: [Obx(() => FuelSlider(value: c.fuel.value, onChanged: (v) => c.fuel.value = v))],
          ),
          const SizedBox(height: 12),
          FormSection(
            title: 'Customer signature',
            icon: Icons.draw_outlined,
            trailing: TextButton.icon(
              onPressed: c.signature.clear,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Clear'),
            ),
            children: [
              if (!c.isNew && c.existing!.signatureUrl.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('Signing again replaces the saved signature.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12)),
                ),
              SignaturePadField(controller: c.signature),
              const SizedBox(height: 6),
            ],
          ),
          const SizedBox(height: 12),
          _PhotosSection(controller: c),
          const SizedBox(height: 12),
          _VideoSection(controller: c),
          const SizedBox(height: 20),
          Obx(() {
            final error = c.saveError.value;
            if (error == null) return const SizedBox.shrink();
            return Padding(padding: const EdgeInsets.only(bottom: 12), child: ErrorBanner(error));
          }),
          SizedBox(
            height: 50,
            child: ElevatedButton.icon(
              onPressed: onSave,
              icon: const Icon(Icons.check, size: 20),
              label: Text(c.isNew ? 'Save card' : 'Save changes'),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Admins belong to no branch, so they say which branch a new card is for.
class _BranchPicker extends StatelessWidget {
  const _BranchPicker({required this.controller});
  final CardFormController controller;

  @override
  Widget build(BuildContext context) {
    final session = Session.to;
    return Obx(() {
      if (session.user.value?.isAdmin != true) return const SizedBox.shrink();
      final branches = session.branches;
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: FormSection(
          title: 'Branch',
          icon: Icons.storefront_outlined,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final branch in branches)
                  ChoiceChip(
                    label: Text(branch.name),
                    selected: controller.branchId.value == branch.id,
                    onSelected: (_) => controller.branchId.value = branch.id,
                  ),
              ],
            ),
            const SizedBox(height: 6),
          ],
        ),
      );
    });
  }
}

/// Shown when the typed plate or chassis number belongs to a car that has been here before.
class _ReturningCar extends StatelessWidget {
  const _ReturningCar({required this.history, required this.onFill});
  final VehicleHistory history;
  final VoidCallback onFill;

  @override
  Widget build(BuildContext context) {
    final visits = history.visits;
    final last = visits.first;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
      decoration: BoxDecoration(
        color: AppColors.blueTint,
        borderRadius: BorderRadius.circular(AppSpace.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.history, size: 18, color: AppColors.blue),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'This car has been here ${visits.length == 1 ? 'once' : '${visits.length} times'} before',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.blue),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Last visit ${last.receivedOn} · ${[last.title, last.customerName].where((s) => s.isNotEmpty).join(' · ')}',
            style: const TextStyle(fontSize: 13, color: AppColors.text),
          ),
          Row(
            children: [
              TextButton(onPressed: onFill, child: const Text('Fill in its details')),
              TextButton(
                onPressed: () => Get.toNamed(Routes.card(last.id), arguments: last),
                child: const Text('Open last visit'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The "read it from a photo" button of a field, or nothing while that
/// feature is hidden ([AppConfig.photoReading]).
Widget? _scanButton({required String tooltip, required bool busy, required VoidCallback onTap}) {
  return AppConfig.photoReading ? _ScanButton(tooltip: tooltip, busy: busy, onTap: onTap) : null;
}

class _ScanButton extends StatelessWidget {
  const _ScanButton({required this.tooltip, required this.busy, required this.onTap});
  final String tooltip;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (busy) {
      return const Padding(
        padding: EdgeInsets.all(14),
        child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.brand)),
      );
    }
    return IconButton(
      tooltip: tooltip,
      icon: const Icon(Icons.document_scanner_outlined, color: AppColors.brand),
      onPressed: onTap,
    );
  }
}

class _PhotosSection extends StatelessWidget {
  const _PhotosSection({required this.controller});
  final CardFormController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    const grid = SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 6, mainAxisSpacing: 6);
    const caption = TextStyle(color: AppColors.muted, fontSize: 12, fontWeight: FontWeight.w600);
    return Obx(
      () => FormSection(
        title: 'Photos',
        icon: Icons.photo_camera_outlined,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Choose from the gallery',
              icon: const Icon(Icons.photo_library_outlined),
              onPressed: c.pickFromGallery,
            ),
            FilledButton.icon(
              onPressed: c.takePhoto,
              icon: const Icon(Icons.camera_alt_outlined, size: 18),
              label: const Text('Take photo'),
            ),
          ],
        ),
        children: [
          if (c.newPhotos.isNotEmpty) ...[
            if (!c.isNew) const Padding(padding: EdgeInsets.only(top: 6), child: Text('New photos', style: caption)),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: 6),
              gridDelegate: grid,
              itemCount: c.newPhotos.length,
              itemBuilder: (context, i) => LocalPhotoTile(
                key: ValueKey(c.newPhotos[i].path),
                image: ResizeImage(FileImage(c.newPhotos[i]), width: 360),
                onRemove: () => c.newPhotos.removeAt(i),
              ),
            ),
          ],
          if (c.savedPhotos.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Saved photos (${c.savedPhotos.length})', style: caption),
            ),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: 6),
              gridDelegate: grid,
              itemCount: c.savedPhotos.length,
              itemBuilder: (context, i) {
                final photo = c.savedPhotos[i];
                return Stack(
                  key: ValueKey(photo.id),
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(borderRadius: BorderRadius.circular(10), child: AppImage.thumb(photo)),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: Material(
                        color: Colors.black54,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () async {
                            final ok = await confirmDialog(
                              context,
                              title: 'Remove this photo?',
                              message: 'It is taken off the card when you save.',
                              confirmLabel: 'Remove',
                              danger: true,
                            );
                            if (ok) c.removeSavedPhoto(photo);
                          },
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(Icons.delete_outline, size: 16, color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
          if (c.newPhotos.isEmpty && c.savedPhotos.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(child: Text('No photos yet', style: TextStyle(color: AppColors.muted, fontSize: 13))),
            ),
        ],
      ),
    );
  }
}

class _VideoSection extends StatelessWidget {
  const _VideoSection({required this.controller});
  final CardFormController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Obx(() {
      final hasVideo = c.newVideo.value != null || c.hasSavedVideo.value;
      return FormSection(
        title: 'Video',
        icon: Icons.videocam_outlined,
        trailing: OutlinedButton.icon(
          onPressed: c.recordVideo,
          icon: const Icon(Icons.fiber_manual_record, size: 16, color: AppColors.brand),
          label: Text(hasVideo ? 'Record again' : 'Record'),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: hasVideo
                ? Row(
                    children: [
                      const Icon(Icons.check_circle, size: 18, color: AppColors.green),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          c.newVideo.value != null ? 'Video recorded. It uploads when you save.' : 'This card has a video.',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      TextButton(onPressed: c.removeVideo, child: const Text('Remove')),
                    ],
                  )
                : const Text('Optional. Up to 45 seconds.', style: TextStyle(color: AppColors.muted, fontSize: 13)),
          ),
        ],
      );
    });
  }
}

Widget _field({
  required String label,
  required TextEditingController controller,
  String? hint,
  bool required = false,
  bool capitalize = false,
  TextInputType? keyboard,
  Widget? suffix,
}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextFormField(
      controller: controller,
      keyboardType: keyboard,
      textCapitalization: capitalize ? TextCapitalization.characters : TextCapitalization.none,
      decoration: InputDecoration(labelText: label, hintText: hint, suffixIcon: suffix),
      validator: required ? (value) => (value ?? '').trim().isEmpty ? 'Please enter ${label.toLowerCase()}' : null : null,
    ),
  );
}

/// A drop-down that can also be typed in: the list opens when the field is
/// tapped and narrows while typing; text that is not in the list is allowed.
/// [options] is asked each time, so a list may depend on another field;
/// [onChanged] runs when a different entry is picked.
Widget _suggest({
  required String label,
  required String hint,
  required TextEditingController controller,
  required List<String> Function() options,
  VoidCallback? onChanged,
  bool required = true,
  TextInputType? keyboard,
}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TypeAheadField<String>(
      controller: controller,
      builder: (context, textController, focusNode) => TextFormField(
        controller: textController,
        focusNode: focusNode,
        keyboardType: keyboard,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          suffixIcon: const Icon(Icons.arrow_drop_down, color: AppColors.muted),
        ),
        validator: required ? (value) => (value ?? '').trim().isEmpty ? 'Please enter ${label.toLowerCase()}' : null : null,
      ),
      suggestionsCallback: (pattern) {
        final all = options();
        final p = pattern.trim().toLowerCase();
        if (p.isEmpty) return all;
        final starting = all.where((o) => o.toLowerCase().startsWith(p));
        final containing = all.where((o) => !o.toLowerCase().startsWith(p) && o.toLowerCase().contains(p));
        final matches = [...starting, ...containing];
        // Already one of the entries: the rest of the list stays within reach
        // below it, as in a drop-down, so another one can be picked.
        if (all.any((o) => o.toLowerCase() == p)) return [...matches, ...all.where((o) => !matches.contains(o))];
        return matches;
      },
      itemBuilder: (context, suggestion) => ListTile(dense: true, title: Text(suggestion)),
      onSelected: (suggestion) {
        final changed = controller.text.trim().toLowerCase() != suggestion.toLowerCase();
        controller.text = suggestion;
        if (changed) onChanged?.call();
      },
      emptyBuilder: (context) => const SizedBox.shrink(),
      debounceDuration: const Duration(milliseconds: 150),
      hideOnEmpty: true,
      hideOnSelect: true,
      hideKeyboardOnDrag: true,
    ),
  );
}

class _CommentBox extends StatelessWidget {
  const _CommentBox({required this.controller});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Comments', style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w500)),
          const SizedBox(height: 10),
          Container(
            height: 200,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(10),
            ),
            child: TextFormField(
              controller: controller,
              expands: true,
              maxLines: null,
              minLines: null,
              textAlignVertical: TextAlignVertical.top,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              decoration: const InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: EdgeInsets.all(12),
                hintText: 'Type your comment here...',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
