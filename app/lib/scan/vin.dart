/// What a chassis number says about the car, without asking any service:
/// the maker from its first three characters and the model year from the tenth.
library;

class VinInfo {
  const VinInfo({this.brand, this.year});
  final String? brand;
  final int? year;
}

/// World manufacturer identifiers of the makes a UAE workshop sees. Matched by
/// the first three characters, then by the first two.
const _makers = <String, String>{
  // Toyota / Lexus
  'JT': 'Toyota', 'JTH': 'Lexus', 'JTJ': 'Lexus', '2T': 'Toyota', '4T': 'Toyota', '5T': 'Toyota',
  'MR0': 'Toyota', 'MHF': 'Toyota', 'JTM': 'Toyota', 'JTE': 'Toyota', 'JTD': 'Toyota', 'JTN': 'Toyota',
  // Nissan / Infiniti
  'JN': 'Nissan', 'JNK': 'Infiniti', 'JNR': 'Infiniti', 'JN8': 'Nissan', '1N': 'Nissan', '3N': 'Nissan',
  '5N1': 'Nissan', '5N3': 'Infiniti', 'MNT': 'Nissan', 'VSK': 'Nissan',
  // Honda / Acura
  'JH': 'Honda', 'JHM': 'Honda', '1HG': 'Honda', '2HG': 'Honda', '5FN': 'Honda', '19U': 'Acura', 'JH4': 'Acura',
  // Mitsubishi, Mazda, Subaru, Suzuki, Isuzu
  'JA': 'Mitsubishi', 'JMB': 'Mitsubishi', 'JMY': 'Mitsubishi', 'MMB': 'Mitsubishi', 'MMA': 'Mitsubishi',
  'JM': 'Mazda', 'JF': 'Subaru', 'JS': 'Suzuki', 'JAA': 'Isuzu', 'JAL': 'Isuzu',
  // Hyundai / Kia / Genesis
  'KMH': 'Hyundai', 'KM8': 'Hyundai', '5NP': 'Hyundai', '5NM': 'Hyundai', 'KMT': 'Genesis',
  'KNA': 'Kia', 'KND': 'Kia', '5XY': 'Kia', 'KNE': 'Kia',
  // General Motors
  '1G1': 'Chevrolet', '1GC': 'Chevrolet', '1GN': 'Chevrolet', '2G1': 'Chevrolet', '3GN': 'Chevrolet',
  '3GC': 'Chevrolet', 'KL1': 'Chevrolet', '1GT': 'GMC', '1GK': 'GMC', '3GT': 'GMC', '2GT': 'GMC',
  '1GY': 'Cadillac', '1G6': 'Cadillac', '3GY': 'Cadillac', '1G4': 'Buick',
  // Ford / Lincoln
  '1FA': 'Ford', '1FM': 'Ford', '1FT': 'Ford', '1FD': 'Ford', '2FM': 'Ford', '3FA': 'Ford', 'NM0': 'Ford',
  'WF0': 'Ford', '1ZV': 'Ford', '1LN': 'Lincoln', '5LM': 'Lincoln', '2LM': 'Lincoln',
  // Stellantis
  '1C3': 'Chrysler', '2C3': 'Dodge', '1C4': 'Jeep', '1C6': 'Ram', '3C6': 'Ram', '1J4': 'Jeep', '1J8': 'Jeep',
  '2B3': 'Dodge', '1B3': 'Dodge', '3D7': 'Dodge', '1D7': 'Dodge', '2C4': 'Chrysler', '3C4': 'Dodge',
  // Germany
  'WBA': 'BMW', 'WBS': 'BMW', 'WBX': 'BMW', 'WBY': 'BMW', '5UX': 'BMW', '4US': 'BMW', 'WMW': 'MINI',
  'WDB': 'Mercedes-Benz', 'WDC': 'Mercedes-Benz', 'WDD': 'Mercedes-Benz', 'WDF': 'Mercedes-Benz',
  'W1K': 'Mercedes-Benz', 'W1N': 'Mercedes-Benz', '4JG': 'Mercedes-Benz', '55S': 'Mercedes-Benz',
  'WAU': 'Audi', 'WA1': 'Audi', 'TRU': 'Audi', 'WUA': 'Audi',
  'WVW': 'Volkswagen', 'WVG': 'Volkswagen', '3VW': 'Volkswagen', '1VW': 'Volkswagen', 'WV1': 'Volkswagen',
  'WP0': 'Porsche', 'WP1': 'Porsche',
  // United Kingdom
  'SAL': 'Land Rover', 'SAJ': 'Jaguar', 'SCA': 'Rolls-Royce', 'SCB': 'Bentley', 'SCF': 'Aston Martin',
  'SBM': 'McLaren',
  // Italy, France, Sweden
  'ZFF': 'Ferrari', 'ZHW': 'Lamborghini', 'ZAM': 'Maserati', 'ZAR': 'Alfa Romeo', 'ZFA': 'Fiat',
  'VF1': 'Renault', 'VF3': 'Peugeot', 'VF7': 'Citroën', 'YV1': 'Volvo', 'YV4': 'Volvo',
  // Tesla and China
  '5YJ': 'Tesla', '7SA': 'Tesla', 'LRW': 'Tesla', 'XP7': 'Tesla',
  'LSJ': 'MG', 'LGW': 'Haval', 'LVV': 'Chery', 'LB3': 'Geely', 'LS5': 'Changan', 'LC0': 'BYD', 'LGX': 'BYD',
  'LJD': 'Kia', 'LBE': 'Hyundai', 'LVS': 'Ford', 'LSG': 'Chevrolet', 'LFV': 'Volkswagen',
};

/// Tenth character -> model year. The alphabet repeats every 30 years.
const _yearCodes = 'ABCDEFGHJKLMNPRSTVWXY123456789';

VinInfo decodeVin(String vin) {
  final v = vin.toUpperCase();
  if (v.length != 17) return const VinInfo();
  final brand = _makers[v.substring(0, 3)] ?? _makers[v.substring(0, 2)];
  int? year;
  final position = _yearCodes.indexOf(v[9]);
  if (position >= 0) {
    final early = 1980 + position; // 1980–2009
    final late = 2010 + position; // 2010–2039
    // The later reading wins whenever it is possible at all: a car cannot be
    // newer than next year's model, and the alternative would be 30 years older.
    year = late <= DateTime.now().year + 1 ? late : early;
  }
  return VinInfo(brand: brand, year: year);
}
