import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import '../../../core/sync/habit_sync_transport.dart';
import '../../../core/sync/personal_drive.dart';
import '../domain/creative_document.dart';
import 'creative_repository.dart';

class JournalCloud extends ChangeNotifier {
  JournalCloud(
    this.repo,
    this.account,
    this.access, {
    HttpHabitSyncTransport? transport,
  }) : _http = transport ?? HttpHabitSyncTransport();
  final CreativeRepository repo;
  final String account;
  final Future<String?> Function() access;
  final HttpHabitSyncTransport _http;
  final drive = PersonalDrive();
  String driveBinding = '';
  bool driveSupported = false, driveLinking = false, driveReview = false;
  bool _drivePaused = false;
  String driveMessage = 'Checking storage…';

  Future<void> prepareDrive() => drive.prepare();

  // Explicit two-stage opt-in: first review the selected Google account, then
  // bind it. A different Drive cannot silently take over a journal vault.
  Future<void> connectDrive() async {
    if (_closed || driveLinking || busy) return;
    driveLinking = true;
    notifyListeners();
    try {
      final chosen = await drive.authorize(interactive: true);
      if (_closed) return;
      final token = await access();
      if (token == null || _closed) throw JournalExpired();
      final status = await _http.journal(token, {'op': 'drive_status'});
      if (status.status != 200) {
        throw const DriveUnavailable('Update the HDS backend before connecting Drive.');
      }
      final bound = status.body['drive_id'] as String;
      if (_closed) return;
      driveBinding = bound;
      driveSupported = true;
      if (bound.isNotEmpty && bound != chosen.id) {
        throw const DriveUnavailable('This HDS account uses another Google Drive. Choose the previously linked account.');
      }
      driveReview = true;
      driveMessage = 'Review this Google account before continuing.';
    } on DriveUnavailable catch (e) {
      drive.pause();
      driveMessage = e.message;
    } catch (_) {
      drive.pause();
      driveMessage = 'Drive connection did not finish. Existing data is safe.';
    } finally {
      driveLinking = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> activateDrive() async {
    final chosen = drive.identity;
    if (_closed || busy || driveLinking || !driveReview || chosen == null) return;
    driveLinking = true;
    notifyListeners();
    try {
      final token = await access();
      if (_closed || token == null) throw JournalExpired();
      final result = await _http.journal(token, {
        'op': 'drive_bind', 'drive_id': chosen.id,
      });
      if (result.status != 200 || result.body['drive_id'] != chosen.id) {
        throw const DriveUnavailable('Could not bind Google Drive safely. Try again.');
      }
      if (_closed) return;
      driveBinding = chosen.id;
      _drivePaused = false;
      driveSupported = true;
      driveReview = false;
      driveMessage = 'Connected · encrypted journal storage';
    } on DriveUnavailable catch (e) {
      driveMessage = e.message;
    } catch (_) {
      driveMessage = 'Could not activate Google Drive. Existing data is safe.';
    } finally {
      driveLinking = false;
      if (!_closed) notifyListeners();
    }
    if (!_closed && !driveReview && driveBinding.isNotEmpty) {
      await sync(connect: true);
    }
  }

  void cancelDriveReview() {
    if (_closed || driveLinking || !driveReview) return;
    driveReview = false;
    drive.pause();
    driveMessage = driveBinding.isEmpty
        ? 'Not connected · HDS storage' : 'Reconnect your linked Drive.';
    notifyListeners();
  }

  void pauseDrive() {
    if (_closed || busy || driveLinking || driveReview) return;
    _drivePaused = true;
    drive.pause();
    pendingChanges = true;
    driveMessage = 'Drive paused until restart. Reconnect to resume.';
    notifyListeners();
  }

  bool busy = false, paired = false, needsConnection = false, _closed = false;
  String message = 'Checking account journal sync…';
  bool pendingChanges = false;
  String? _code;

  Future<void>? _pending;
  Future<void> close() async {
    _closed = true;
    _code = null;
    _http.close();
    drive.close();
    await _pending;
    dispose();
  }

  Future<void> afterNavigationChange() async {
    // A commit already in flight may have read the previous layout.
    final current = _pending;
    if (busy && current != null) await current;
    if (!_closed) await sync();
  }

  Future<void> sync({bool connect = false, String? entered}) async {
    if (_closed || driveLinking || driveReview) return;
    if (busy) {
      await _pending;
      if (connect && !_closed && (!paired || needsConnection)) {
        await sync(connect: true, entered: entered);
      }
      return;
    }
    busy = true;
    notifyListeners();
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

      final token = await access();
      if (_closed || token == null) {
        throw JournalExpired();
      }
      // The coordinator supplies the immutable Drive binding. Before V14
      // backends are updated, unbound accounts keep their exact legacy path.
      final status = await _http.journal(token, {'op': 'drive_status'});
      if (_closed) return;
      if (status.status == 200 && status.body['drive_id'] is String) {
        driveSupported = true;
        driveBinding = status.body['drive_id'] as String;
      } else if ((status.status == 400 || status.status == 404) && driveBinding.isEmpty) {
        driveSupported = false;
      } else {
        throw const DriveUnavailable('Could not check personal storage. Changes kept locally.');
      }
      if (driveBinding.isNotEmpty) {
        if (_drivePaused) {
          throw const DriveUnavailable('Drive paused until restart. Reconnect to resume.');
        }
        await drive.ensure(driveBinding);
        driveMessage = 'Connected · encrypted journal storage';
      } else {
        driveMessage = driveSupported ? 'Not connected · HDS storage' : 'Backend update required';
      }
      message = 'Checking encrypted journals…';
      notifyListeners();
      Future<JournalMap> api(JournalMap payload) async {
        if (_closed) {
          throw JournalExpired();
        }
        final op = payload['op'];
        final result = await _http.journal(token, {
          ...payload,
          if (driveBinding.isNotEmpty && const ['list', 'get', 'put', 'commit'].contains(op))
            'drive_id': driveBinding,
        });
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

      // Retrieve the established account key on every signed-in device.
      // A legacy locally-held key is shared only from an explicit Sync now.
      var recovery = await api({'op': 'recover'});
      var proof = recovery['proof'] as String;
      List<int>? bytes = recovery['key'] is String
          ? base64Decode(recovery['key'] as String)
          : null;
      Future<String> digest(List<int> key) async => (await Sha256().hash([
        ...utf8.encode('hds-journal-v1/$account/'),
        ...key,
      ])).bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final local = entered ?? saved;
      var accountRecovery = bytes != null;
      if (bytes == null) {
        needsConnection = true;
        paired = false;
        if (!connect && local != null && proof.isNotEmpty) {
          // Keep previously paired devices syncing privately until account
          // recovery is explicitly enabled. Never escrow on a background tick.
          bytes = base64Url.decode(base64Url.normalize(local));
        } else if (!connect) {
          message = proof.isEmpty || local != null
              ? 'Tap Sync now to enable automatic account sync.'
              : 'Open your previously connected device and tap Sync now once.';
          return;
        } else {
          if (proof.isEmpty && saved != null && !pending) {
            message = 'Existing vault is missing. Check the backend before reconnecting.';
            return;
          }
          if (proof.isNotEmpty && local == null) {
            message =
                'Open your previously connected device and tap Sync now once.';
            return;
          }
          final proposed = local == null
              ? await (await AesGcm.with256bits().newSecretKey()).extractBytes()
              : base64Url.decode(
                  base64Url.normalize(local.replaceAll(RegExp(r'\s+'), '')),
                );
          if (proposed.length != 32 ||
              (proof.isNotEmpty && await digest(proposed) != proof)) {
            message = 'This device has no matching key. Local content is safe.';
            return;
          }
          if (proof.isEmpty) {
            await repo.saveSyncKey('pending:${base64UrlEncode(proposed)}');
          }
          recovery = await api({
            'op': 'recover',
            'key': base64Encode(proposed),
          });
          proof = recovery['proof'] as String;
          bytes = recovery['key'] is String
              ? base64Decode(recovery['key'] as String)
              : null;
          accountRecovery = bytes != null;
        }
      }
      if (bytes == null || bytes.length != 32 || await digest(bytes) != proof) {
        message = 'Could not verify the account vault. Local content is safe.';
        paired = false;
        return;
      }
      if (_closed) return;
      final proposed = base64UrlEncode(bytes);
      if (pending || saved != proposed) await repo.saveSyncKey(proposed);
      _code = proposed;
      paired = true;
      needsConnection = !accountRecovery;
      final run = JournalReplica(
        repo,
        api,
        account,
        SecretKey(bytes),
        () => !_closed,
        drive: driveBinding.isEmpty ? null : drive,
      );
      await run.run();
      pendingChanges = run.postponed > 0;
      message = run.recovered > 0
          ? 'Overlapping notebook edits saved in Revision history.'
          : run.copies > 0
          ? 'Concurrent changes kept. Check conflict copies in the library.'
          : run.postponed > 0
          ? 'Close the open editor to sync remaining changes.'
          : 'Up to date · ${run.sent} sent · ${run.received} received';
    } on DriveUnavailable catch (e) {
      pendingChanges = true;
      driveMessage = e.message;
      message = 'Google Drive sync pending. Local changes are safe.';
    } on JournalExpired {
      pendingChanges = true;
      message = 'Reconnect your account to sync.';
    } on JournalChanged {
      pendingChanges = true;
      message = 'Newer version found. Retrying safely.';
    } on SecretBoxAuthenticationError {
      pendingChanges = true;
      message = 'Could not unlock this version. Local content kept.';
    } catch (_) {
      pendingChanges = true;
      message = 'Journal sync unavailable. Check the backend update and connection. Changes kept locally.';
    }
  }
}
