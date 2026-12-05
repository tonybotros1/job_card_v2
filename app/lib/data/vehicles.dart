import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// Brands, their models and each model's trims: what the drop-downs of the card
/// form offer. The list lives in `assets/vehicles.json` (brand -> model ->
/// trims) and is the only place to edit; anything not in it can still be typed.
class VehicleCatalogue {
  VehicleCatalogue(Map<String, dynamic> json) {
    for (final brand in json.entries) {
      final models = <String, List<String>>{};
      for (final model in (brand.value as Map<String, dynamic>).entries) {
        models[model.key] = [for (final trim in model.value as List) trim as String];
      }
      _models[brand.key] = models;
      _brandByKey[_key(brand.key)] = brand.key;
    }
    for (final alias in _aliases.entries) {
      if (_models.containsKey(alias.value)) _brandByKey[alias.key] = alias.value;
    }
    brands = _models.keys.toList()..sort(_byName);
  }

  static final empty = VehicleCatalogue(const {});
  static VehicleCatalogue? _loaded;

  /// The catalogue shipped with the app; read once.
  static Future<VehicleCatalogue> load() async {
    return _loaded ??= VehicleCatalogue(jsonDecode(await rootBundle.loadString('assets/vehicles.json')) as Map<String, dynamic>);
  }

  /// Other names a brand goes by (the chassis-number reader uses the long ones).
  static const _aliases = {'mercedesbenz': 'Mercedes', 'volkswagen': 'VW'};

  final _models = <String, Map<String, List<String>>>{};
  final _brandByKey = <String, String>{};

  /// Every brand, A to Z.
  late final List<String> brands;

  /// Letters and digits only, so "F-150", "f 150" and "F150" are the same.
  static String _key(String text) => text.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
  static int _byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

  static String? _named(Iterable<String> names, String typed) {
    final key = _key(typed);
    if (key.isEmpty) return null;
    for (final name in names) {
      if (_key(name) == key) return name;
    }
    return null;
  }

  /// The catalogue's spelling of a brand however it was typed ("nissan" -> "Nissan").
  String? brandNamed(String typed) => _brandByKey[_key(typed)];

  String? modelNamed(String brand, String typed) => _named(modelsOf(brand), typed);

  String? trimNamed(String brand, String model, String typed) => _named(trimsOf(brand, model), typed);

  /// The models of a brand, A to Z; empty for a brand that is not listed.
  List<String> modelsOf(String brand) {
    final models = _models[brandNamed(brand)];
    return models == null ? const [] : (models.keys.toList()..sort(_byName));
  }

  /// The trims of a model, basic to top; empty when none are listed.
  List<String> trimsOf(String brand, String model) {
    final models = _models[brandNamed(brand)];
    if (models == null) return const [];
    return models[_named(models.keys, model)] ?? const [];
  }

  /// Model years, newest first: next year's models are already on the road.
  static List<String> years() => [for (var year = DateTime.now().year + 1; year >= 1980; year--) '$year'];
}

/// "GMC Sierra Denali 2018": the four vehicle fields on one line.
String vehicleTitle({String brand = '', String model = '', String trim = '', String year = ''}) {
  return [brand, model, trim, year].map((part) => part.trim()).where((part) => part.isNotEmpty).join(' ');
}
