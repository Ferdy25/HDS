import 'dart:convert';

String? validateIdentityEmail(String? raw, {bool registration = false}) {
  final email = (raw ?? '').trim();
  if (email.length > 254 || email.codeUnits.any((c) => c <= 32 || c >= 127)) {
    return 'Enter a valid email address.';
  }
  final parts = email.split('@');
  if (parts.length != 2 || parts.first.isEmpty || parts.first.length > 64) {
    return 'Enter a valid email address.';
  }
  if (!registration) {
    return null;
  }
  final local = parts.first;
  final domain = parts.last.toLowerCase();
  final atom = RegExp(r"^[A-Za-z0-9!#$%&'*+/=?^_`{|}~.-]+$");
  final label = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
  final labels = domain.split('.');
  if (!atom.hasMatch(local) ||
      local.startsWith('.') ||
      local.endsWith('.') ||
      local.contains('..') ||
      labels.length < 2 ||
      labels.any((part) => !label.hasMatch(part)) ||
      !RegExp(r'^[a-z]{2,63}$').hasMatch(labels.last)) {
    return 'Enter a valid email address.';
  }
  if ((domain == 'gmail.com' || domain == 'googlemail.com') &&
      !RegExp(r'^[A-Za-z0-9.]+$').hasMatch(local)) {
    return 'Use your primary Gmail address, without a + alias.';
  }
  return null;
}

String? validateIdentityPassword(String? raw, {required bool registration}) {
  final password = raw ?? '';
  if (password.isEmpty) {
    return 'Enter your password.';
  }
  if (!registration) {
    return null;
  }
  if (password.runes.length < 12) {
    return 'Use at least 12 characters.';
  }
  if (utf8.encode(password).length > 128) {
    return 'Password is too long. Use a shorter password.';
  }
  return null;
}
