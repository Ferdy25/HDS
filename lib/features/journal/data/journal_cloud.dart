import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import '../../../core/sync/habit_sync_transport.dart';
import '../domain/creative_document.dart';
import 'creative_repository.dart';

class JournalCloud extends ChangeNotifier {
  JournalCloud(this.repo, this.account, this.access);
  final CreativeRepository repo;
  final String account;
  final Future<String?> Function() access;
  final HttpHabitSyncTransport _http = HttpHabitSyncTransport();
  bool busy = false, paired = false, needsCode = false, _closed = false;
  String message =
      'Local only · Connect this device to sync notes and journals.';
  String? _code;
  String? get code => paired && !_closed ? _code : null;
  Future<void>? _pending;
  Future<void> close() async {
    _closed = true;
    _code = null;
    _http.close();
    await _pending;
    dispose();
  }

  Future<void> sync({bool connect = false, String? entered}) async {
    if (_closed || busy) {
      return;
    }
    busy = true;
    _pending = _run(connect, entered);
    await _pending;
    busy = false;
    if (!_closed) {
      notifyListeners();
    }
  }

  Future<void> _run(bool connect, String? entered) async {
    try {
      final stored = _code ?? await repo.readSyncKey();
      final pending = stored?.startsWith('pending:') ?? false;
      final saved = pending ? stored!.substring(8) : stored;
      if (saved == null && !connect) {
        return;
      }
      final token = await access();
      if (_closed || token == null) {
        throw JournalExpired();
      }
      message = 'Checking encrypted journals…';
      notifyListeners();
      Future<JournalMap> api(JournalMap payload) async {
        if (_closed) {
          throw JournalExpired();
        }
        final result = await _http.journal(token, payload);
        if (result.status == 409) {
          throw JournalChanged();
        }
        if (result.status == 401 || result.status == 403) {
          throw JournalExpired();
        }
        if (result.status != 200) {
          throw StateError('Journal API unavailable');
        }
        return result.body;
      }

      String proof = (await api({'op': 'status'}))['proof'] as String;
      if (proof.isEmpty && saved != null && !pending) {
        message = 'No matching vault on this backend. Check the server before reconnecting.';
        return;
      }
      if (proof.isNotEmpty && saved == null && entered == null) {
        needsCode = true;
        message = 'Paste the pairing code from your connected device.';
        return;
      }
      final proposed =
          (entered ??
                  saved ??
                  base64UrlEncode(
                    await (await AesGcm.with256bits().newSecretKey())
                        .extractBytes(),
                  ))
              .replaceAll(RegExp(r'\s+'), '');
      if (!RegExp(r'^[A-Za-z0-9_-]{43}=?$').hasMatch(proposed)) {
        needsCode = true;
        message = 'Check the pairing code.';
        return;
      }
      final bytes = base64Url.decode(base64Url.normalize(proposed));
      final digest = (await Sha256().hash([
        ...utf8.encode('hds-journal-v1/$account/'),
        ...bytes,
      ])).bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      if (proof.isEmpty) {
        // Keep the key if the acknowledgement is lost. A competing init never overwrites the server.
        await repo.saveSyncKey('pending:$proposed');
        proof = (await api({'op': 'init', 'proof': digest}))['proof'] as String;
      }
      if (proof != digest) {
        needsCode = true;
        paired = false;
        _code = null;
        message = 'Pairing code does not match this account. Local notes kept.';
        return;
      }
      if (_closed) {
        return;
      }
      if (pending || saved != proposed) {
        await repo.saveSyncKey(proposed);
      }
      _code = proposed;
      paired = true;
      needsCode = false;
      final run = JournalReplica(
        repo,
        api,
        account,
        SecretKey(bytes),
        () => !_closed,
      );
      await run.run();
      message = run.copies > 0
          ? 'Concurrent changes kept. Check conflict copies in the library.'
          : run.postponed > 0
          ? 'Close the open editor to sync remaining changes.'
          : 'Up to date · ${run.sent} sent · ${run.received} received';
    } on JournalExpired {
      message = 'Reconnect your account to sync.';
    } on JournalChanged {
      message = 'Newer version found. Retrying safely.';
    } on SecretBoxAuthenticationError {
      message = 'Could not unlock this version. Local content kept.';
    } catch (_) {
      message = 'Journal sync unavailable. Check the backend update and connection. Changes kept locally.';
    }
  }
}
