import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/server_identity.dart';
import 'guest_entry_view_model.dart';
import 'server_identity_view_model.dart';

/// Identity selection only. This provider does not open, move, or isolate data.
/// The account ID is the canonical server identifier, not a display name.
class WorkspaceIdentity {
  const WorkspaceIdentity.guest() : accountId = null, displayName = null;
  const WorkspaceIdentity.account({
    required String id,
    required this.displayName,
  }) : accountId = id;

  final String? accountId;
  final String? displayName;
  bool get isGuest => accountId == null;
}

/// The existing server session remains the single source of account identity.
/// Null means no workspace may be selected (loading, error, or sign-in needed).
/// Storage consumers are deliberately not wired in Stage 1.
final activeWorkspaceIdentityProvider = Provider<WorkspaceIdentity?>((ref) {
  final identity = ref.watch(serverIdentityProvider).asData?.value;
  if (identity == null) {
    return null;
  }
  final account = identity.account;
  if (account != null) {
    if (identity.status != IdentityStatus.verified &&
        identity.status != IdentityStatus.offline) {
      return null;
    }
    if (account.id.trim().isEmpty) {
      return null;
    }
    return WorkspaceIdentity.account(
      id: account.id,
      displayName: account.displayName,
    );
  }
  if (identity.status != IdentityStatus.guest) {
    return null;
  }
  final guest = ref.watch(guestEntryProvider).asData?.value;
  return guest == true ? const WorkspaceIdentity.guest() : null;
});
