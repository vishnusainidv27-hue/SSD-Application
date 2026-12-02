import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  group('AuthService.validateMobileNumber', () {
    test('accepts exactly 10 digits', () {
      expect(AuthService.validateMobileNumber('9876543210'), isNull);
    });

    test('rejects an empty value', () {
      expect(AuthService.validateMobileNumber(''), 'Enter a mobile number');
      expect(AuthService.validateMobileNumber(null), 'Enter a mobile number');
    });

    test('rejects anything that is not exactly 10 digits', () {
      const message = 'Enter a 10-digit mobile number';
      expect(AuthService.validateMobileNumber('987654321'), message); // 9
      expect(AuthService.validateMobileNumber('98765432100'), message); // 11
      expect(AuthService.validateMobileNumber('+919876543210'), message);
      expect(AuthService.validateMobileNumber('98765-4321'), message);
    });
  });

  group('AuthService.validateOptionalMobileNumber', () {
    test('allows blank, but checks the length when something is entered', () {
      expect(AuthService.validateOptionalMobileNumber(''), isNull);
      expect(AuthService.validateOptionalMobileNumber(null), isNull);
      expect(AuthService.validateOptionalMobileNumber('9876543210'), isNull);
      expect(AuthService.validateOptionalMobileNumber('12345'), isNotNull);
    });
  });
}
