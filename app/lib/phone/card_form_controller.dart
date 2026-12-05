import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:signature/signature.dart';

import '../data/api_client.dart';
import '../data/cards_api.dart';
import '../data/models.dart';
import '../data/session.dart';
import '../data/vehicles.dart';
import '../scan/parsers.dart';
import '../scan/text_scanner.dart';
import '../scan/vin.dart';
import 'outbox.dart';

/// How saving a new card ended.
enum SaveResult {
  /// Everything is on the server.
  sent,

  /// The card is safe on the phone and will upload when the server is reachable.
  queued,

  /// Nothing was saved (only for edits); the reason is in `saveError`.
  failed,
}

/// The form for a new card and for editing one.
class CardFormController extends GetxController {
  CardFormController({this.existing});

  /// The card being edited; null for a new card.
  final JobCard? existing;

  bool get isNew => existing == null;

  final formKey = GlobalKey<FormState>();

  /// Missing fields are marked in red only after a first try to save.
  final showErrors = false.obs;

  final customerName = TextEditingController();
  final phone = TextEditingController();
  final email = TextEditingController();
  final brand = TextEditingController();
  final model = TextEditingController();
  final trim = TextEditingController();
  final year = TextEditingController();
  final color = TextEditingController();
  final plate = TextEditingController();
  final mileage = TextEditingController();
  final chassis = TextEditingController();
  final comments = TextEditingController();
  final receivedOn = DateTime.now().obs;
  final fuel = 25.0.obs;

  /// For admins, who belong to no branch: the branch the new card goes to.
  final branchId = RxnString();

  final signature = SignatureController(penStrokeWidth: 3, penColor: Colors.black, exportBackgroundColor: Colors.white);

  /// Photos taken in this form, not uploaded yet.
  final newPhotos = <File>[].obs;

  /// Photos the card already has (editing only).
  final savedPhotos = <CardPhoto>[].obs;
  final _removedPhotoIds = <String>[];

  final newVideo = Rxn<File>();
  final hasSavedVideo = false.obs;
  bool _removeSavedVideo = false;

  /// What the brand, model and trim drop-downs offer.
  VehicleCatalogue catalogue = VehicleCatalogue.empty;
  final colors = <String>[].obs;

  /// Earlier visits of the car whose plate or chassis number is typed.
  final history = Rxn<VehicleHistory>();

  /// Which field a photo is being read for, to show a spinner on its button.
  final scanning = RxnString();

  final saving = false.obs;
  final saveStage = ''.obs;
  final saveDone = 0.obs;
  final saveTotal = 0.obs;
  final saveError = RxnString();

  /// The card being uploaded by the outbox, for the progress screen.
  PendingCard? pendingCard;

  final _picker = ImagePicker();
  Timer? _historyTimer;
  String _historyKey = '';

  static final _day = DateFormat('yyyy-MM-dd');
  String get receivedOnText => _day.format(receivedOn.value);

  @override
  void onInit() {
    super.onInit();
    _loadLists();
    final card = existing;
    if (card == null) {
      reset();
      plate.addListener(_scheduleHistory);
      chassis.addListener(_scheduleHistory);
    } else {
      final f = card.fields;
      customerName.text = f.customerName;
      phone.text = f.phone;
      email.text = f.email;
      brand.text = f.brand;
      model.text = f.model;
      trim.text = f.trim;
      year.text = f.year;
      color.text = f.color;
      plate.text = f.plate;
      mileage.text = f.mileage;
      chassis.text = f.chassis;
      comments.text = f.comments;
      fuel.value = f.fuel.clamp(0, 100).toDouble();
      receivedOn.value = DateTime.tryParse(f.receivedOn) ?? card.createdAt;
      savedPhotos.assignAll(card.photos);
      hasSavedVideo.value = card.videoUrl.isNotEmpty;
    }
  }

  @override
  void onClose() {
    _historyTimer?.cancel();
    for (final c in [customerName, phone, email, brand, model, trim, year, color, plate, mileage, chassis, comments]) {
      c.dispose();
    }
    signature.dispose();
    super.onClose();
  }

  Future<void> _loadLists() async {
    List<String> lines(String text) =>
        text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList()..sort();
    catalogue = await VehicleCatalogue.load();
    colors.assignAll(lines(await rootBundle.loadString('assets/carColors.txt')));
  }

  /// Empties the form for the next car.
  void reset() {
    // First, so the red marks go; it must not run after the fields are emptied,
    // because it puts back the text each field was last built with.
    showErrors.value = false;
    formKey.currentState?.reset();
    customerName.text = 'Customer';
    for (final c in [phone, email, brand, model, trim, year, color, plate, mileage, chassis, comments]) {
      c.clear();
    }
    receivedOn.value = DateTime.now();
    fuel.value = 25;
    signature.clear();
    newPhotos.clear();
    newVideo.value = null;
    history.value = null;
    _historyKey = '';
    saveError.value = null;
    final session = Session.to;
    branchId.value = session.user.value?.isAdmin == true ? session.branchFilter.value : null;
  }

  Future<void> pickDate(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: receivedOn.value,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) receivedOn.value = picked;
  }

  // ---- Photos and video ---------------------------------------------------------
  Future<File?> _camera() async {
    try {
      final shot = await _picker.pickImage(source: ImageSource.camera);
      return shot == null ? null : File(shot.path);
    } catch (_) {
      return null; // no camera, or the permission was refused
    }
  }

  Future<void> takePhoto() async {
    final photo = await _camera();
    if (photo != null) newPhotos.add(photo);
  }

  Future<void> pickFromGallery() async {
    try {
      final picked = await _picker.pickMultiImage();
      newPhotos.addAll(picked.map((p) => File(p.path)));
    } catch (_) {
      // nothing picked
    }
  }

  void removeSavedPhoto(CardPhoto photo) {
    savedPhotos.remove(photo);
    _removedPhotoIds.add(photo.id);
  }

  Future<void> recordVideo() async {
    try {
      final clip = await _picker.pickVideo(source: ImageSource.camera, maxDuration: const Duration(seconds: 45));
      if (clip != null) newVideo.value = File(clip.path);
    } catch (_) {
      // no camera, or the permission was refused
    }
  }

  void removeVideo() {
    if (newVideo.value != null) {
      newVideo.value = null;
    } else if (hasSavedVideo.value) {
      hasSavedVideo.value = false;
      _removeSavedVideo = true;
    }
  }

  // ---- Reading plate, chassis number and mileage from a photo -------------------
  /// Takes a photo, keeps it as a card photo, and returns the text lines on it.
  Future<List<String>?> _photograph(String field) async {
    final photo = await _camera();
    if (photo == null) return null;
    newPhotos.add(photo);
    scanning.value = field;
    try {
      return await readTextLines(photo.path);
    } catch (_) {
      return const [];
    } finally {
      scanning.value = null;
    }
  }

  /// Returns what to tell the user, or null when the camera was cancelled.
  Future<String?> scanPlate() async {
    final lines = await _photograph('plate');
    if (lines == null) return null;
    final found = findPlate(lines);
    if (found == null) return 'Could not read the plate. The photo was added; please type the number.';
    plate.text = found;
    return 'Plate read from the photo: $found';
  }

  Future<String?> scanChassis() async {
    final lines = await _photograph('chassis');
    if (lines == null) return null;
    final vin = findVin(lines);
    if (vin == null) return 'Could not read the chassis number. The photo was added; please type it.';
    chassis.text = vin;
    final info = decodeVin(vin);
    final filled = <String>[];
    if (info.year != null && year.text.trim().isEmpty) {
      year.text = '${info.year}';
      filled.add('year ${info.year}');
    }
    if (info.brand != null && brand.text.trim().isEmpty) {
      brand.text = catalogue.brandNamed(info.brand!) ?? info.brand!;
      filled.add(brand.text);
    }
    final checked = vinCheckDigitOk(vin) ? '' : ' Please check it against the sticker.';
    return 'Chassis number read: $vin${filled.isEmpty ? '' : ' (${filled.join(', ')})'}.$checked';
  }

  Future<String?> scanMileage() async {
    final lines = await _photograph('mileage');
    if (lines == null) return null;
    final km = findMileage(lines);
    if (km == null) return 'Could not read the mileage. The photo was added; please type it.';
    mileage.text = '$km';
    return 'Mileage read from the photo: $km km. Please check it.';
  }

  // ---- A car that has been here before -------------------------------------------
  void _scheduleHistory() {
    _historyTimer?.cancel();
    _historyTimer = Timer(const Duration(milliseconds: 600), _lookUpHistory);
  }

  Future<void> _lookUpHistory() async {
    final key = '${plate.text.trim()}|${chassis.text.trim()}';
    if (key == _historyKey) return;
    _historyKey = key;
    if (plate.text.trim().length < 3 && chassis.text.trim().length < 6) {
      history.value = null;
      return;
    }
    try {
      final found = await CardsApi.history(plate: plate.text, vin: chassis.text);
      if (key == _historyKey) history.value = found.isEmpty ? null : found;
    } on ApiException {
      // Offline: the form works without the hint.
    }
  }

  /// Copies what is known about the returning car into the empty fields.
  void fillFromHistory() {
    final known = history.value?.latest;
    if (known == null) return;
    void fill(TextEditingController field, String value, {bool overwrite = false}) {
      if (value.isNotEmpty && (overwrite || field.text.trim().isEmpty)) field.text = value;
    }

    // "Customer" is the placeholder a new card starts with.
    fill(customerName, known.customerName, overwrite: customerName.text.trim() == 'Customer');
    fill(phone, known.phone);
    fill(email, known.email);
    fill(brand, known.brand);
    fill(model, known.model);
    fill(trim, known.trim);
    fill(year, known.year);
    fill(color, known.color);
    fill(plate, known.plate);
    fill(chassis, known.chassis);
  }

  /// Another brand was picked: the model and trim of the old one no longer apply.
  void brandPicked() {
    model.clear();
    trim.clear();
  }

  void modelPicked() => trim.clear();

  /// What was typed, in the catalogue's spelling where it is a listed name
  /// ("nissan" -> "Nissan"), so the same car is always written the same way.
  String get _brandText => catalogue.brandNamed(brand.text) ?? brand.text.trim();
  String get _modelText => catalogue.modelNamed(_brandText, model.text) ?? model.text.trim();
  String get _trimText => catalogue.trimNamed(_brandText, _modelText, trim.text) ?? trim.text.trim();

  // ---- Saving ---------------------------------------------------------------------
  CardFields get _fields => CardFields(
        customerName: customerName.text,
        phone: phone.text,
        email: email.text,
        brand: _brandText,
        model: _modelText,
        trim: _trimText,
        year: year.text.trim(),
        plate: plate.text,
        mileage: mileage.text,
        chassis: chassis.text,
        color: color.text,
        receivedOn: receivedOnText,
        comments: comments.text,
        fuel: fuel.value,
      );

  /// True when an admin still has to choose the branch of a new card.
  bool get needsBranch => isNew && Session.to.user.value?.isAdmin == true && branchId.value == null;

  Future<SaveResult> save() => isNew ? _saveNew() : _saveEdit();

  Future<SaveResult> _saveNew() async {
    saving.value = true;
    saveError.value = null;
    try {
      final card = await Outbox.to.add(
        fields: _fields,
        branchId: branchId.value,
        photos: newPhotos.toList(),
        signaturePng: signature.isEmpty ? null : await signature.toPngBytes(),
        video: newVideo.value,
      );
      // From here on the card is safe on the phone, whatever happens next.
      pendingCard = card;
      final sent = await Outbox.to.send(card);
      return sent ? SaveResult.sent : SaveResult.queued;
    } finally {
      pendingCard = null;
      saving.value = false;
    }
  }

  Future<SaveResult> _saveEdit() async {
    final card = existing!;
    saving.value = true;
    saveError.value = null;
    saveDone.value = 0;
    saveTotal.value = newPhotos.length;
    try {
      saveStage.value = 'Saving the details';
      await CardsApi.update(card.id, _fields);

      for (final id in _removedPhotoIds.toList()) {
        await CardsApi.removePhoto(card.id, id);
        _removedPhotoIds.remove(id);
      }

      if (newPhotos.isNotEmpty) {
        saveStage.value = 'Uploading photos';
        // After the last photo of the card, in the order they were taken.
        final start = DateTime.now();
        final waiting = [for (var i = 0; i < newPhotos.length; i++) (file: newPhotos[i], at: start.add(Duration(milliseconds: i)))];
        Future<void> worker() async {
          while (waiting.isNotEmpty) {
            final next = waiting.removeAt(0);
            await CardsApi.addPhoto(card.id, await compressPhoto(next.file), clientId: newClientId(), takenAt: next.at);
            newPhotos.remove(next.file);
            saveDone.value++;
          }
        }

        await Future.wait(List.generate(3, (_) => worker()));
      }

      if (signature.isNotEmpty) {
        saveStage.value = 'Saving the signature';
        final png = await signature.toPngBytes();
        if (png != null) await CardsApi.setSignature(card.id, png);
      }

      final clip = newVideo.value;
      if (clip != null) {
        saveStage.value = 'Uploading the video';
        await CardsApi.setVideo(card.id, clip.path);
        newVideo.value = null;
      } else if (_removeSavedVideo) {
        await CardsApi.removeVideo(card.id);
        _removeSavedVideo = false;
      }
      return SaveResult.sent;
    } on ApiException catch (e) {
      saveError.value = e.isOffline ? 'No connection to the server. Your changes are still here; try again.' : e.message;
      return SaveResult.failed;
    } finally {
      saving.value = false;
    }
  }

  /// Deletes the card being edited. Returns the error text, or null when done.
  Future<String?> deleteCard() async {
    try {
      await CardsApi.delete(existing!.id);
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }
}
