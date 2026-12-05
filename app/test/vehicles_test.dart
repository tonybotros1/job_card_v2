import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:job_card/data/models.dart';
import 'package:job_card/data/vehicles.dart';

void main() {
  final catalogue = VehicleCatalogue(jsonDecode(File('assets/vehicles.json').readAsStringSync()) as Map<String, dynamic>);

  test('brands, their models and trims', () {
    expect(catalogue.brands.length, greaterThan(60));
    expect(catalogue.brands.first, 'Acura');
    expect(catalogue.modelsOf('GMC'), containsAll(['Sierra', 'Yukon', 'Yukon XL', 'Acadia']));
    expect(catalogue.trimsOf('GMC', 'Sierra'), containsAll(['SLE', 'AT4', 'Denali']));
    expect(catalogue.modelsOf('Nissan'), containsAll(['Patrol', 'Patrol Safari', 'Altima', 'X-Trail']));
    // A brand or model that is not listed offers nothing, and can still be typed.
    expect(catalogue.modelsOf('Some new brand'), isEmpty);
    expect(catalogue.trimsOf('GMC', 'Something else'), isEmpty);
  });

  test('typed text is matched however it is written', () {
    expect(catalogue.brandNamed('nissan'), 'Nissan');
    expect(catalogue.brandNamed('Mercedes-Benz'), 'Mercedes');
    expect(catalogue.brandNamed('Volkswagen'), 'VW');
    expect(catalogue.brandNamed('MINI'), 'Mini');
    expect(catalogue.brandNamed('Rolls-Royce'), 'Rolls Royce');
    expect(catalogue.brandNamed('unknown'), isNull);
    expect(catalogue.modelsOf('gmc'), isNotEmpty);
    expect(catalogue.modelNamed('ford', 'f150'), 'F-150');
    expect(catalogue.modelNamed('Hyundai', 'santafe'), 'Santa Fe');
    expect(catalogue.trimNamed('gmc', 'sierra', 'denali'), 'Denali');
    expect(catalogue.trimNamed('GMC', 'Sierra', 'my own trim'), isNull);
  });

  test('years run from next year back to 1980', () {
    final years = VehicleCatalogue.years();
    expect(years.first, '${DateTime.now().year + 1}');
    expect(years.last, '1980');
  });

  test('a card shows brand, model, trim and year on one line', () {
    const fields = CardFields(brand: 'GMC', model: 'Sierra', trim: 'Denali', year: '2018');
    expect(fields.vehicle, 'GMC Sierra Denali 2018');
    expect(const CardFields(brand: 'Nissan', model: 'Patrol').vehicle, 'Nissan Patrol');
    expect(CardFields.fromJson(fields.toJson()).vehicle, 'GMC Sierra Denali 2018');
    // A card from a server that knows no trim or year yet.
    expect(CardFields.fromJson(const {'brand': 'GMC', 'model': 'Sierra'}).year, '');
  });
}
