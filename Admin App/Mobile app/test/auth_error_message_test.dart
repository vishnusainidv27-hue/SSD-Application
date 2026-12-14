import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:admin_mobile_app/utils/auth_error_message.dart';

void main() {
  FirebaseAuthException err(String code, [String? message]) =>
      FirebaseAuthException(code: code, message: message);

  test('"unknown" with a rate-limit reason explains the wait', () {
    expect(
        createLoginErrorMessage(err('unknown',
            'An internal error has occurred. [ TOO_MANY_ATTEMPTS_TRY_LATER ]')),
        contains('Wait 30–60 minutes'));
  });

  test('"unknown" with an exists reason says it exists', () {
    expect(createLoginErrorMessage(err('unknown', '[ EMAIL_EXISTS ]')),
        'A login for this mobile number already exists.');
  });

  test('anything else shows Firebase\'s own message', () {
    expect(createLoginErrorMessage(err('unknown', 'Something odd')),
        'Could not create the login (unknown): Something odd');
    expect(createLoginErrorMessage(err('unknown')),
        'Could not create the login (unknown).');
  });
}
