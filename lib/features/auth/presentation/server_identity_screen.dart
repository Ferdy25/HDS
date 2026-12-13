import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/server_identity.dart';
import '../domain/identity_validation.dart';
import 'server_identity_view_model.dart';

class ServerIdentityScreen extends ConsumerStatefulWidget {
  const ServerIdentityScreen({
    super.key,
    this.startup = false,
    this.initialRegister = false,
    this.onContinueAsGuest,
  });

  final bool startup;
  final bool initialRegister;
  final Future<void> Function()? onContinueAsGuest;

  @override
  ConsumerState<ServerIdentityScreen> createState() =>
      _ServerIdentityScreenState();
}

class _ServerIdentityScreenState extends ConsumerState<ServerIdentityScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _name = TextEditingController();
  late bool _register = widget.initialRegister;
  bool _choosingGuest = false;
  bool _obscure = true;
  bool _obscureConfirm = true;

  ServerIdentityViewModel get _vm => ref.read(serverIdentityProvider.notifier);

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_choosingGuest || !(_form.currentState?.validate() ?? false)) {
      return;
    }
    FocusScope.of(context).unfocus();
    final email = _email.text;
    final password = _password.text;
    final name = _register ? _name.text : null;
    _password.clear();
    _confirm.clear();
    await _vm.authenticate(email: email, password: password, name: name);
    if (!mounted || widget.startup) {
      return;
    }
    final result = ref.read(serverIdentityProvider).asData?.value;
    if (result?.status == IdentityStatus.verified &&
        result?.account != null &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _edit(ServerAccount account) async {
    final result = await showDialog<({String name, String bio})>(
      context: context,
      builder: (_) => _ServerProfileDialog(account: account),
    );
    if (!mounted || result == null) {
      return;
    }
    await _vm.updateProfile(result.name, result.bio);
  }

  Future<void> _discard({required bool unreadable}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove local server session?'),
        content: const Text(
          'This removes only the server session from this device. '
          'Server revocation is not confirmed and the session may remain '
          'valid until expiry. Guest habits and notes are not removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove local session'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) {
      return;
    }
    if (unreadable) {
      await _vm.discardUnreadableSession();
    } else {
      await _vm.logout(localOnly: true);
    }
    if (!mounted || widget.startup) {
      return;
    }
    if (ref.read(serverIdentityProvider).asData?.value.account == null &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _signOut() async {
    await _vm.logout();
    if (!mounted || widget.startup) {
      return;
    }
    if (ref.read(serverIdentityProvider).asData?.value.account == null &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _enterGuest() async {
    if (_choosingGuest) {
      return;
    }
    setState(() => _choosingGuest = true);
    try {
      await widget.onContinueAsGuest?.call();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save Guest Mode. Try again.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _choosingGuest = false);
      }
    }
  }

  InputDecoration _field(
    String label,
    IconData icon, {
    String? hint,
    Widget? suffix,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: Icon(icon),
    suffixIcon: suffix,
    filled: true,
    fillColor: const Color(0xFFF6F6F6),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFE0E0E0)),
    ),
  );

  Widget _credentials(IdentityState value) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: _register
                  ? const Color(0xFFD0B9FF)
                  : const Color(0xFFFF9F1C),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(
              _register
                  ? Icons.person_add_alt_1_rounded
                  : Icons.track_changes_rounded,
              color: const Color(0xFF1F1F1F),
              size: 30,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          _register ? 'Create your account' : 'Welcome back',
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          _register
              ? 'Start building a more consistent routine.'
              : 'Continue building your discipline.',
        ),
        const SizedBox(height: 20),
        if (_register) ...[
          TextFormField(
            controller: _name,
            enabled: !value.busy,
            maxLength: 60,
            textInputAction: TextInputAction.next,
            decoration: _field('Display name', Icons.person_outline),
            validator: (v) =>
                (v ?? '').trim().isEmpty ? 'Enter your display name.' : null,
          ),
          const SizedBox(height: 12),
        ],
        TextFormField(
          controller: _email,
          enabled: !value.busy,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          decoration: _field(
            'Email',
            Icons.mail_outline,
            hint: 'you@example.com',
          ),
          validator: (v) => validateIdentityEmail(v, registration: _register),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _password,
          enabled: !value.busy,
          autocorrect: false,
          enableSuggestions: false,
          obscureText: _obscure,
          textInputAction: _register
              ? TextInputAction.next
              : TextInputAction.done,
          decoration: _field(
            'Password',
            Icons.lock_outline,
            suffix: IconButton(
              tooltip: _obscure ? 'Show password' : 'Hide password',
              onPressed: () => setState(() => _obscure = !_obscure),
              icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
            ),
          ),
          validator: (v) =>
              validateIdentityPassword(v, registration: _register),
        ),
        if (_register) ...[
          const SizedBox(height: 8),
          Text(
            'Use at least 12 characters. A long, unique passphrase works well.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _confirm,
            enabled: !value.busy,
            obscureText: _obscureConfirm,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            decoration: _field(
              'Confirm password',
              Icons.lock_outline,
              suffix: IconButton(
                tooltip: _obscureConfirm
                    ? 'Show confirmation'
                    : 'Hide confirmation',
                onPressed: () =>
                    setState(() => _obscureConfirm = !_obscureConfirm),
                icon: Icon(
                  _obscureConfirm ? Icons.visibility : Icons.visibility_off,
                ),
              ),
            ),
            validator: (v) =>
                v != _password.text ? 'Passwords do not match.' : null,
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: value.busy || _choosingGuest ? null : _submit,
          child: Text(_register ? 'Create test account' : 'Sign in'),
        ),
        TextButton(
          onPressed: value.busy
              ? null
              : () {
                  _form.currentState?.reset();
                  _password.clear();
                  _confirm.clear();
                  setState(() {
                    _register = !_register;
                    _obscure = true;
                    _obscureConfirm = true;
                  });
                },
          child: Text(
            _register
                ? 'Already have an account? Sign in'
                : 'Create an account',
          ),
        ),
        if (_register)
          const Text(
            'Development registration only. Email ownership is not verified yet.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12),
          ),
      ],
    ),
  );

  Widget _account(IdentityState value) {
    final account = value.account!;
    final status = switch (value.status) {
      IdentityStatus.verified => 'Signed in to server',
      IdentityStatus.offline => 'Cached identity • Not verified now',
      IdentityStatus.reauthenticationRequired => 'Sign-in required',
      IdentityStatus.guest => 'Guest',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFFD0B9FF),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.account_circle_outlined, size: 42),
              const SizedBox(height: 12),
              Text(
                account.displayName,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(account.email),
              if (account.bio.isNotEmpty) Text(account.bio),
              const SizedBox(height: 12),
              Text(status),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: value.busy ? null : _vm.verify,
          icon: const Icon(Icons.refresh),
          label: const Text('Check connection'),
        ),
        OutlinedButton.icon(
          onPressed: value.busy || value.status != IdentityStatus.verified
              ? null
              : () => _edit(account),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Edit account profile'),
        ),
        FilledButton.icon(
          onPressed: value.busy ? null : _signOut,
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
        ),
        TextButton(
          onPressed: value.busy ? null : () => _discard(unreadable: false),
          child: const Text('Remove local session only'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final identity = ref.watch(serverIdentityProvider);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.startup,
        title: Text(widget.startup ? 'HDS' : 'Account'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            identity.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('The saved server session cannot be read.'),
                  OutlinedButton(
                    onPressed: () => ref.invalidate(serverIdentityProvider),
                    child: const Text('Retry'),
                  ),
                  TextButton(
                    onPressed: () => _discard(unreadable: true),
                    child: const Text('Remove local session'),
                  ),
                ],
              ),
              data: (value) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (value.busy) const LinearProgressIndicator(),
                  if (value.message != null) ...[
                    Text(value.message!),
                    const SizedBox(height: 12),
                  ],
                  if (value.account == null)
                    _credentials(value)
                  else ...[
                    _account(value),
                    const SizedBox(height: 12),
                    const Text(
                      'This server account is not linked to your local data yet. '
                      'Habits and journals stay in the guest workspace.',
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (widget.startup &&
                widget.onContinueAsGuest != null &&
                identity.asData?.value.account == null)
              OutlinedButton(
                onPressed: _choosingGuest || identity.asData?.value.busy == true
                    ? null
                    : _enterGuest,
                child: const Text('Continue as Guest'),
              ),
            if (!widget.startup)
              TextButton(
                onPressed: identity.asData?.value.busy == true
                    ? null
                    : () => Navigator.pop(context),
                child: const Text('Back to profile'),
              ),
            const SizedBox(height: 8),
            const Text(
              'Local data stays on this device. Account data transfer and '
              'cloud synchronization are not enabled in this build.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServerProfileDialog extends StatefulWidget {
  const _ServerProfileDialog({required this.account});
  final ServerAccount account;

  @override
  State<_ServerProfileDialog> createState() => _ServerProfileDialogState();
}

class _ServerProfileDialogState extends State<_ServerProfileDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.account.displayName);
  late final _bio = TextEditingController(text: widget.account.bio);

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit server profile'),
    content: SingleChildScrollView(
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Display name'),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Enter a display name.' : null,
            ),
            TextFormField(
              controller: _bio,
              maxLength: 160,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Bio'),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState?.validate() ?? false) {
            Navigator.pop(context, (name: _name.text, bio: _bio.text));
          }
        },
        child: const Text('Save'),
      ),
    ],
  );
}
