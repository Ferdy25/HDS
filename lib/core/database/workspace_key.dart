import 'dart:convert';

const guestWorkspaceKey = 'guest';
String accountWorkspaceKey(String id) {
  if (id.trim().isEmpty || utf8.encode(id).length > 96) {
    throw const FormatException('Invalid workspace identity');
  }
  return 'account_${utf8.encode(id).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
}
