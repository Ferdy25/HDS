class ServerAccount {
  const ServerAccount({
    required this.id,
    required this.email,
    required this.displayName,
    required this.bio,
  });

  final String id;
  final String email;
  final String displayName;
  final String bio;

  factory ServerAccount.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    final email = json['email'] as String;
    final name = json['display_name'] as String;
    final bio = json['bio'] as String;
    if (id.isEmpty || email.isEmpty || name.isEmpty) {
      throw const FormatException('Invalid account response');
    }
    return ServerAccount(id: id, email: email, displayName: name, bio: bio);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'display_name': displayName,
    'bio': bio,
  };
}

class ServerSession {
  const ServerSession({
    required this.account,
    required this.accessToken,
    required this.refreshToken,
    this.refreshPending = false,
  });

  final ServerAccount account;
  final String accessToken;
  final String refreshToken;

  // A persisted marker prevents reuse of a refresh token if a response is lost
  // or the app exits between rotation on the server and the local write.
  final bool refreshPending;

  factory ServerSession.fromJson(Map<String, dynamic> json) {
    final access = json['access_token'] as String;
    final refresh = json['refresh_token'] as String;
    if (access.isEmpty || refresh.isEmpty) {
      throw const FormatException('Invalid session');
    }
    return ServerSession(
      account: ServerAccount.fromJson(
        Map<String, dynamic>.from(json['account'] as Map),
      ),
      accessToken: access,
      refreshToken: refresh,
      refreshPending: json['refresh_pending'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'account': account.toJson(),
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'refresh_pending': refreshPending,
  };

  ServerSession withAccount(ServerAccount value) {
    if (account.id != value.id) {
      throw const FormatException('Account identity mismatch');
    }
    return ServerSession(
      account: value,
      accessToken: accessToken,
      refreshToken: refreshToken,
      refreshPending: refreshPending,
    );
  }

  ServerSession markRefreshPending() => ServerSession(
    account: account,
    accessToken: accessToken,
    refreshToken: refreshToken,
    refreshPending: true,
  );

  ServerSession acceptRotation(ServerSession next) {
    if (account.id != next.account.id ||
        next.refreshPending ||
        refreshToken == next.refreshToken) {
      throw const FormatException('Invalid session rotation');
    }
    return next;
  }
}

enum IdentityStatus { guest, verified, offline, reauthenticationRequired }

class IdentityState {
  const IdentityState({
    this.account,
    this.status = IdentityStatus.guest,
    this.busy = false,
    this.message,
  });

  final ServerAccount? account;
  final IdentityStatus status;
  final bool busy;
  final String? message;
}

class IdentityFailure implements Exception {
  const IdentityFailure(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
}

abstract interface class IdentityRepository {
  Future<ServerSession?> read();
  Future<void> write(ServerSession session);
  Future<void> clear();
  Future<ServerSession> register(String email, String password, String name);
  Future<ServerSession> login(String email, String password);
  Future<ServerAccount> me(String accessToken);
  Future<ServerSession> refresh(String refreshToken);
  Future<void> logout(String refreshToken);
  Future<ServerAccount> update(String accessToken, String name, String bio);
}

/// Advanced authentication is separate so existing test repositories and
/// offline session storage retain the original contract.
abstract interface class RegistrationFlowRepository {
  Future<void> checkRegistrationCode(String email, String code);
  Future<void> createAccountForLogin(
    String email,
    String password,
    String name,
    String code,
  );
}

abstract interface class AdvancedIdentityRepository {
  Future<void> requestCode(String purpose, String email, {String? access});
  Future<ServerSession> registerVerified(
    String email,
    String password,
    String name,
    String code,
  );
  Future<void> verifyEmail(String access, String code);
  Future<void> resetPassword(String email, String code, String password);
  Future<ServerSession> loginWithGoogle();
  Future<void> linkGoogle(String access, String password);
}
