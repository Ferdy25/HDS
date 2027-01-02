import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/sync/personal_drive.dart';

void main() {
  String describe(String reason, {String key = 'errors'}) =>
      describeDriveHttpFailure(403, utf8.encode(jsonEncode({
        'error': {
          'message': 'private-message-must-not-leak',
          key: [{'reason': reason, 'message': 'private-message-must-not-leak'}],
        },
      })), stage: 'account');
  test('Drive 403 identifies disabled API, scope and quota without private messages', () {
    expect(describe('SERVICE_DISABLED', key: 'details'), contains('HTTP 403/SERVICE_DISABLED'));
    expect(describe('accessNotConfigured'), contains('SERVICE_DISABLED'));
    expect(describe('ACCESS_TOKEN_SCOPE_INSUFFICIENT', key: 'details'), contains('SCOPE_INSUFFICIENT'));
    expect(describe('storageQuotaExceeded'), contains('STORAGE_QUOTA'));
    expect(describe('rateLimitExceeded'), contains('API_LIMIT'));
    final unknown = describe('arbitrary-private-provider-value');
    expect(unknown, contains('FORBIDDEN'));
    expect(unknown, isNot(contains('arbitrary-private-provider-value')));
    expect(unknown, isNot(contains('private-message-must-not-leak')));
    expect(describeDriveHttpFailure(403, utf8.encode('not json'), stage: 'account'), contains('FORBIDDEN'));
  });
}
