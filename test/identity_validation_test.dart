import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/auth/domain/identity_validation.dart';

void main() {
  test('registration email rejects malformed and Gmail alias addresses', () {
    for (final email in [
      'example@gmail. com',
      'example@gmail',
      'example++@gmail.com',
      'a..b@gmail.com',
      'a@-example.com',
      'a@@example.com',
    ]) {
      expect(validateIdentityEmail(email, registration: true), isNotNull);
    }
    for (final email in [
      'example@gmail.com',
      'ex.ample@gmail.com',
      'a+tag@example.com',
    ]) {
      expect(validateIdentityEmail(email, registration: true), isNull);
    }
  });
  test('registration password has readable minimum and byte limit', () {
    expect(validateIdentityPassword('short', registration: true), isNotNull);
    expect(
      validateIdentityPassword('long-test-passphrase', registration: true),
      isNull,
    );
    expect(
      validateIdentityPassword(
        List.filled(129, 'a').join(),
        registration: true,
      ),
      isNotNull,
    );
    expect(validateIdentityPassword('legacy', registration: false), isNull);
  });
}
