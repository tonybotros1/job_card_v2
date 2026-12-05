import 'dart:convert';
import 'dart:typed_data';

import 'vehicles.dart';

/// Where a car is in the workshop. A card is open until it is delivered.
enum Stage {
  received('received', 'Received'),
  diagnosing('diagnosing', 'Diagnosing'),
  waitingParts('waiting_parts', 'Waiting for parts'),
  inRepair('in_repair', 'In repair'),
  ready('ready', 'Ready'),
  delivered('delivered', 'Delivered');

  const Stage(this.code, this.label);

  /// Name used by the server.
  final String code;
  final String label;

  static Stage parse(Object? code) =>
      Stage.values.firstWhere((s) => s.code == code, orElse: () => Stage.received);
}

class Branch {
  const Branch({required this.id, required this.name});
  final String id;
  final String name;

  factory Branch.fromJson(Map<String, dynamic> j) => Branch(id: j['id'] as String, name: j['name'] as String);
  Map<String, dynamic> toJson() => {'id': id, 'name': name};
}

class AppUser {
  const AppUser({required this.id, required this.username, required this.name, required this.role, this.branch});

  final String id;
  final String username;
  final String name;

  /// `admin` or `staff`.
  final String role;

  /// A staff member's branch; admins have none and see every branch.
  final Branch? branch;

  bool get isAdmin => role == 'admin';

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: j['id'] as String,
        username: j['username'] as String,
        name: j['name'] as String,
        role: j['role'] as String,
        branch: j['branch'] == null ? null : Branch.fromJson(j['branch'] as Map<String, dynamic>),
      );

  Map<String, dynamic> toJson() => {'id': id, 'username': username, 'name': name, 'role': role, 'branch': branch?.toJson()};
}

/// One photo of a card, in three sizes.
class CardPhoto {
  CardPhoto({
    required this.id,
    required this.thumb,
    required this.view,
    required this.original,
    required this.width,
    required this.height,
    required String placeholder,
    this.takenAt,
  }) : _placeholder = placeholder;

  final String id;

  /// Small picture for lists and grids.
  final String thumb;

  /// Screen-size picture for the viewer.
  final String view;

  /// The picture exactly as it was taken.
  final String original;
  final int width;
  final int height;
  final DateTime? takenAt;

  final String _placeholder;
  Uint8List? _decoded;

  /// A tiny blurred preview that is shown at once, while [thumb] loads.
  Uint8List? get placeholder {
    if (_placeholder.isEmpty) return null;
    return _decoded ??= base64Decode(_placeholder);
  }

  /// `yyyy-MM-dd` of the day the photo was taken (local time), or '' when unknown.
  String get dayKey {
    final d = takenAt?.toLocal();
    if (d == null) return '';
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  factory CardPhoto.fromJson(Map<String, dynamic> j) => CardPhoto(
        id: j['id'] as String,
        thumb: j['t'] as String? ?? '',
        view: j['v'] as String? ?? '',
        original: j['o'] as String? ?? '',
        width: (j['w'] as num?)?.toInt() ?? 0,
        height: (j['h'] as num?)?.toInt() ?? 0,
        placeholder: j['ph'] as String? ?? '',
        takenAt: DateTime.tryParse(j['takenAt'] as String? ?? ''),
      );
}

class StageChange {
  const StageChange({required this.stage, required this.at, this.by});
  final Stage stage;
  final DateTime at;

  /// Name of the employee who moved the card, when known.
  final String? by;

  factory StageChange.fromJson(Map<String, dynamic> j) => StageChange(
        stage: Stage.parse(j['stage']),
        at: DateTime.tryParse(j['at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        by: j['by'] as String?,
      );
}

/// The fields staff type on a card.
class CardFields {
  const CardFields({
    this.customerName = '',
    this.phone = '',
    this.email = '',
    this.brand = '',
    this.model = '',
    this.trim = '',
    this.year = '',
    this.plate = '',
    this.mileage = '',
    this.chassis = '',
    this.color = '',
    this.receivedOn = '',
    this.comments = '',
    this.fuel = 0,
  });

  final String customerName;
  final String phone;
  final String email;
  /// The make: "GMC".
  final String brand;

  /// "Sierra".
  final String model;

  /// "Denali"; often empty.
  final String trim;

  /// Model year, "2018"; empty when not known.
  final String year;
  final String plate;
  final String mileage;
  final String chassis;
  final String color;

  /// `yyyy-MM-dd`.
  final String receivedOn;
  final String comments;

  /// 0–100.
  final double fuel;

  Map<String, dynamic> toJson() => {
        'customerName': customerName,
        'phone': phone,
        'email': email,
        'brand': brand,
        'model': model,
        'trim': trim,
        'year': year,
        'plate': plate,
        'mileage': mileage,
        'chassis': chassis,
        'color': color,
        if (receivedOn.isNotEmpty) 'receivedOn': receivedOn,
        'comments': comments,
        'fuel': fuel,
      };

  factory CardFields.fromJson(Map<String, dynamic> j) => CardFields(
        customerName: j['customerName'] as String? ?? '',
        phone: j['phone'] as String? ?? '',
        email: j['email'] as String? ?? '',
        brand: j['brand'] as String? ?? '',
        model: j['model'] as String? ?? '',
        trim: j['trim'] as String? ?? '',
        year: j['year'] as String? ?? '',
        plate: j['plate'] as String? ?? '',
        mileage: j['mileage'] as String? ?? '',
        chassis: j['chassis'] as String? ?? '',
        color: j['color'] as String? ?? '',
        receivedOn: j['receivedOn'] as String? ?? '',
        comments: j['comments'] as String? ?? '',
        fuel: (j['fuel'] as num?)?.toDouble() ?? 0,
      );

  /// Brand, model, trim and year on one line.
  String get vehicle => vehicleTitle(brand: brand, model: model, trim: trim, year: year);
}

/// A job card. Lists carry the summary only ([isComplete] is false); the card
/// page loads the rest.
class JobCard {
  JobCard({
    required this.id,
    required this.branchId,
    required this.fields,
    required this.stage,
    required this.open,
    required this.photoCount,
    required this.cover,
    required this.createdAt,
    this.isComplete = false,
    this.photos = const [],
    this.signatureUrl = '',
    this.videoUrl = '',
    this.stageHistory = const [],
    this.createdBy,
    this.updatedAt,
  });

  final String id;
  final String branchId;
  final CardFields fields;
  final Stage stage;
  final bool open;
  final int photoCount;

  /// First photo, shown in lists.
  final CardPhoto? cover;
  final DateTime createdAt;

  final bool isComplete;
  final List<CardPhoto> photos;
  final String signatureUrl;
  final String videoUrl;
  final List<StageChange> stageHistory;
  final String? createdBy;
  final DateTime? updatedAt;

  String get customerName => fields.customerName;
  String get plate => fields.plate;
  String get receivedOn => fields.receivedOn;

  /// Brand, model, trim and year on one line.
  String get title {
    final t = fields.vehicle;
    return t.isEmpty ? 'Untitled card' : t;
  }

  /// The message sent to the customer by Share and WhatsApp.
  String get shareText =>
      'Dear ${fields.customerName},\n\nWe are pleased to inform you that we have received your car. '
      'Here are its details:\n\nBrand & Model: ${vehicleTitle(brand: fields.brand, model: fields.model, trim: fields.trim)}${fields.year.isEmpty ? '' : ', ${fields.year}'}\nPlate:  ${fields.plate}\n'
      'Mileage: ${fields.mileage} km\nChassis No.: ${fields.chassis}\nColor:  ${fields.color}\n'
      'Received on: ${fields.receivedOn}\n'
      'Should you have any queries, please do not hesitate to reach out. '
      'Thank you for trusting us with your vehicle.\n\nWarm regards,\nCompass Automatic Gear';

  factory JobCard.fromJson(Map<String, dynamic> j) {
    final complete = j.containsKey('photos');
    final cover = j['cover'] == null ? null : CardPhoto.fromJson(j['cover'] as Map<String, dynamic>);
    return JobCard(
      id: j['id'] as String,
      branchId: j['branchId'] as String? ?? '',
      fields: CardFields.fromJson(j),
      stage: Stage.parse(j['stage']),
      open: j['open'] as bool? ?? true,
      photoCount: (j['photoCount'] as num?)?.toInt() ?? 0,
      cover: cover,
      createdAt: DateTime.tryParse(j['createdAt'] as String? ?? '')?.toLocal() ?? DateTime.now(),
      isComplete: complete,
      photos: complete
          ? (j['photos'] as List).map((p) => CardPhoto.fromJson(p as Map<String, dynamic>)).toList()
          : const [],
      signatureUrl: j['signatureUrl'] as String? ?? '',
      videoUrl: j['videoUrl'] as String? ?? '',
      stageHistory: complete
          ? (j['stageHistory'] as List? ?? const [])
              .map((s) => StageChange.fromJson(s as Map<String, dynamic>))
              .toList()
          : const [],
      createdBy: j['createdBy'] as String?,
      updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? '')?.toLocal(),
    );
  }
}

/// One page of a card list.
class CardPage {
  const CardPage({required this.items, this.nextCursor, this.total});
  final List<JobCard> items;
  final String? nextCursor;
  final int? total;

  factory CardPage.fromJson(Map<String, dynamic> j) => CardPage(
        items: (j['items'] as List).map((c) => JobCard.fromJson(c as Map<String, dynamic>)).toList(),
        nextCursor: j['nextCursor'] as String?,
        total: (j['total'] as num?)?.toInt(),
      );
}

class DashboardStats {
  const DashboardStats({
    required this.open,
    required this.finished,
    required this.receivedToday,
    required this.receivedThisWeek,
    required this.recent,
  });
  final int open;
  final int finished;
  final int receivedToday;
  final int receivedThisWeek;
  final List<JobCard> recent;

  factory DashboardStats.fromJson(Map<String, dynamic> j) => DashboardStats(
        open: (j['open'] as num).toInt(),
        finished: (j['finished'] as num).toInt(),
        receivedToday: (j['receivedToday'] as num).toInt(),
        receivedThisWeek: (j['receivedThisWeek'] as num).toInt(),
        recent: (j['recent'] as List).map((c) => JobCard.fromJson(c as Map<String, dynamic>)).toList(),
      );
}

/// Earlier visits of a car, and what is known about its owner.
class VehicleHistory {
  const VehicleHistory({required this.visits, this.latest});
  final List<JobCard> visits;
  final CardFields? latest;

  bool get isEmpty => visits.isEmpty;

  factory VehicleHistory.fromJson(Map<String, dynamic> j) => VehicleHistory(
        visits: (j['visits'] as List).map((c) => JobCard.fromJson(c as Map<String, dynamic>)).toList(),
        latest: j['latest'] == null ? null : CardFields.fromJson(j['latest'] as Map<String, dynamic>),
      );
}

/// A change to a card, announced by the server to every signed-in device.
class CardChange {
  const CardChange({required this.action, required this.id, required this.branchId, this.title, this.by});

  /// `created`, `updated` or `deleted`.
  final String action;
  final String id;
  final String branchId;
  final String? title;
  final String? by;

  factory CardChange.fromJson(Map<String, dynamic> j) => CardChange(
        action: j['action'] as String? ?? 'updated',
        id: j['id'] as String? ?? '',
        branchId: j['branchId'] as String? ?? '',
        title: j['title'] as String?,
        by: j['by'] as String?,
      );
}

/// An employee, as listed on the staff page.
class StaffMember {
  const StaffMember({
    required this.id,
    required this.username,
    required this.name,
    required this.role,
    required this.branchId,
    required this.active,
    this.lastSeenAt,
  });
  final String id;
  final String username;
  final String name;
  final String role;
  final String? branchId;
  final bool active;
  final DateTime? lastSeenAt;

  factory StaffMember.fromJson(Map<String, dynamic> j) => StaffMember(
        id: j['id'] as String,
        username: j['username'] as String,
        name: j['name'] as String,
        role: j['role'] as String,
        branchId: j['branchId'] as String?,
        active: j['active'] as bool? ?? true,
        lastSeenAt: DateTime.tryParse(j['lastSeenAt'] as String? ?? '')?.toLocal(),
      );
}

/// A file no card uses any more, listed under "Old data".
class OldFile {
  const OldFile({
    required this.id,
    required this.kind,
    required this.thumb,
    required this.view,
    required this.cardTitle,
    required this.plate,
    required this.deletedAt,
    this.takenAt,
  });
  final String id;

  /// `photo`, `signature` or `video`.
  final String kind;
  final String thumb;
  final String view;
  final String cardTitle;
  final String plate;
  final DateTime deletedAt;
  final DateTime? takenAt;

  /// Day the file was removed from its card, `yyyy-MM-dd`.
  String get dayKey =>
      '${deletedAt.year}-${deletedAt.month.toString().padLeft(2, '0')}-${deletedAt.day.toString().padLeft(2, '0')}';

  factory OldFile.fromJson(Map<String, dynamic> j) => OldFile(
        id: j['id'] as String,
        kind: j['kind'] as String,
        thumb: j['thumb'] as String? ?? '',
        view: j['view'] as String? ?? '',
        cardTitle: j['cardTitle'] as String? ?? '',
        plate: j['plate'] as String? ?? '',
        deletedAt: DateTime.tryParse(j['deletedAt'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        takenAt: DateTime.tryParse(j['takenAt'] as String? ?? '')?.toLocal(),
      );
}
