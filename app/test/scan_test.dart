import 'package:flutter_test/flutter_test.dart';
import 'package:job_card/scan/parsers.dart';
import 'package:job_card/scan/vin.dart';

void main() {
  group('chassis number', () {
    test('is found among other text on the sticker', () {
      expect(findVin(['MFD BY GENERAL MOTORS', 'VIN 1GNSKBKC7HR123456', 'GVWR 7300 LB']), '1GNSKBKC7HR123456');
    });

    test('survives spaces and letters read in place of digits', () {
      // O for 0 and I for 1 are what a camera reads most often.
      expect(findVin(['1GNSKBKC7HR I23 456']), '1GNSKBKC7HR123456');
      expect(findVin(['JN1TANT31U0O00123']), 'JN1TANT31U0000123');
    });

    test('is joined when the sticker splits it over two lines', () {
      expect(findVin(['WBA3A5C5', '0CF256789']), 'WBA3A5C50CF256789');
    });

    test('prefers the candidate whose check digit fits', () {
      // 1M8GDM9AXKP042788 is the textbook valid VIN.
      expect(vinCheckDigitOk('1M8GDM9AXKP042788'), isTrue);
      expect(vinCheckDigitOk('1M8GDM9A1KP042788'), isFalse);
      expect(findVin(['X1M8GDM9AXKP042788']), '1M8GDM9AXKP042788');
    });

    test('is not invented from ordinary words or short numbers', () {
      expect(findVin(['TOTAL QUALITY CONTROL', 'DATE 12/2019', 'MADE IN JAPAN']), isNull);
      expect(findVin([]), isNull);
    });

    test('tells the maker and the model year', () {
      final gmc = decodeVin('1GTU9DED5MZ123456');
      expect(gmc.brand, 'GMC');
      expect(gmc.year, 2021);
      expect(decodeVin('JN8AY2NY0H9123456').brand, 'Nissan');
      expect(decodeVin('JN8AY2NY0H9123456').year, 2017);
      expect(decodeVin('WBA3A5C50CF256789').brand, 'BMW');
      expect(decodeVin('WBA3A5C50CF256789').year, 2012);
      expect(decodeVin('TOO-SHORT').brand, isNull);
    });
  });

  group('plate', () {
    test('Dubai: letter code and number, in either order', () {
      expect(findPlate(['DUBAI', 'A 52711']), 'A/52711');
      expect(findPlate(['52711 A', 'DUBAI']), 'A/52711');
      expect(findPlate(['AA 9123']), 'AA/9123');
    });

    test('Abu Dhabi: number code and number', () {
      expect(findPlate(['11 12345', 'A.D']), '11/12345');
      expect(findPlate(['ABU DHABI', '5', '53152']), '5/53152');
    });

    test('code and number read as separate pieces', () {
      expect(findPlate(['W', 'DUBAI', '97240']), 'W/97240');
    });

    test('only the number when no code is visible', () {
      expect(findPlate(['UAE', '40123']), '40123');
    });

    test('nothing when there is no plate', () {
      expect(findPlate(['TOYOTA', 'LAND CRUISER']), isNull);
    });
  });

  group('mileage', () {
    test('takes the number next to km or ODO', () {
      expect(findMileage(['ODO 123456 km', '80 km/h', '12:45']), 123456);
      expect(findMileage(['TRIP A 345.6', '306,164 km']), 306164);
    });

    test('otherwise the largest whole number, ignoring speed, time and decimals', () {
      expect(findMileage(['120 km/h', '3000 RPM', '12:45', '87654', '24.5']), 87654);
    });

    test('nothing when the dashboard shows no such number', () {
      expect(findMileage(['P R N D', '24°C', '12:45']), isNull);
    });
  });
}
