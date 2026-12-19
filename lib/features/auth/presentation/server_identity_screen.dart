import 'browser_google_stub.dart'
    if (dart.library.js_interop) 'browser_google.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/server_identity.dart';
import '../domain/identity_validation.dart';
import 'server_identity_view_model.dart';

final _authLogo = base64Decode(
  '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'
  'Znhg5/8C9SBdYkUWse0AAAAASUVORK5CYII=',
);

final _googleLogo = base64Decode(
  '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'
  'Iz8B/ge+xYmvNYuhlgAAAABJRU5ErkJggg==',
);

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
  final _code = TextEditingController();
  final _linkPassword = TextEditingController();
  bool _reset = false;
  bool get _googleEnabled =>
      const String.fromEnvironment('HDS_GOOGLE_CLIENT_ID').isNotEmpty;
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
    _code.dispose();
    _linkPassword.dispose();
    _resendTimer?.cancel();
    _otpFocus.dispose();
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
    final code = _code.text.trim();
    _password.clear();
    _confirm.clear();
    if (_reset) {
      await _vm.resetPassword(email, code, password);
      if (mounted &&
          ref.read(serverIdentityProvider).asData?.value.message ==
              'Password reset. Sign in with your new password.') {
        _code.clear();
        setState(() => _reset = false);
      }
      return;
    }
    _code.clear();
    await _vm.authenticate(
      email: email,
      password: password,
      name: name,
      code: _register ? code : null,
    );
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

  Future<void> _sendCode(String purpose, {String? email}) async {
    final address = email ?? _email.text;
    final issue = validateIdentityEmail(
      address,
      registration: purpose == 'register',
    );
    if (issue != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(issue)));
      return;
    }
    await _vm.requestEmailCode(purpose, address);
  }

  String? _validateCode(String? code) =>
      RegExp(r'^[0-9]{6}$').hasMatch((code ?? '').trim())
      ? null
      : 'Enter the six-digit code.';

  Future<void> _googleLogin() async {
    if (!await prepareGoogle(context) || !mounted) {
      return;
    }
    await _vm.authenticate(email: '', password: '', google: true);
    if (!mounted || widget.startup) {
      return;
    }
    final value = ref.read(serverIdentityProvider).asData?.value;
    if (value?.status == IdentityStatus.verified &&
        value?.account != null &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _verifyCode() async {
    final issue = _validateCode(_code.text);
    if (issue != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(issue)));
      return;
    }
    final code = _code.text.trim();
    _code.clear();
    await _vm.verifyEmailCode(code);
  }

  Future<void> _linkGoogle() async {
    final password = _linkPassword.text;
    _linkPassword.clear();
    if (password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter your current HDS password.')),
      );
      return;
    }
    if (!await prepareGoogle(context) || !mounted) {
      return;
    }
    await _vm.linkGoogle(password);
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
          'valid until expiry. Account and Guest data are not removed.',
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

  static const _background = Color(0xFFFAFAF8);
  static const _orange = Color(0xFFFF8700);
  static const _accent = Color(0xFF995400);
  static const _ink = Color(0xFF252525);
  static const _muted = Color(0xFF626262);
  static const _surface = Color(0xFFEDEDEA);
  static const _red = Color(0xFFB3261E);

  bool _expandedLogin = false;
  int _step = 0;
  String? _entryError;
  bool _emailError = false;
  DateTime? _resendAt;
  Timer? _resendTimer;
  final _otpFocus = FocusNode();

  int get _remaining {
    final end = _resendAt;
    if (end == null) {
      return 0;
    }
    return ((end.difference(DateTime.now()).inMilliseconds + 999) ~/ 1000)
        .clamp(0, 60)
        .toInt();
  }

  void _startCooldown() {
    _resendAt = DateTime.now().add(const Duration(seconds: 60));
    _resendTimer?.cancel();
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {});
      if (_remaining == 0) {
        timer.cancel();
      }
    });
  }

  void _switchMode({bool register = false, bool reset = false}) {
    FocusScope.of(context).unfocus();
    _password.clear();
    _confirm.clear();
    _code.clear();
    setState(() {
      _register = register;
      _reset = reset;
      _step = 0;
      _entryError = null;
      _emailError = false;
      _obscure = true;
      _obscureConfirm = true;
    });
  }

  void _backStep() {
    if (_step == 0 || _reset) {
      _switchMode();
      return;
    }
    FocusScope.of(context).unfocus();
    _password.clear();
    _confirm.clear();
    if (_step == 2) {
      _code.clear();
    }
    setState(() {
      _step--;
      _entryError = null;
      _emailError = false;
    });
  }

  Future<void> _requestRegistrationCode({bool resend = false}) async {
    if (!resend && !(_form.currentState?.validate() ?? false)) {
      return;
    }
    if (resend && _remaining > 0) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _entryError = null;
      _emailError = false;
    });
    await _vm.requestEmailCode('register', _email.text);
    if (!mounted) {
      return;
    }
    final message = ref.read(serverIdentityProvider).asData?.value.message;
    if (message == 'If eligible, check your email for the code.') {
      _code.clear();
      setState(() {
        _step = 2;
        _startCooldown();
      });
    } else {
      setState(
        () => _entryError = message ?? 'Could not request a code. Try again.',
      );
    }
  }

  Future<void> _checkRegistrationCode() async {
    final issue = _validateCode(_code.text);
    if (issue != null) {
      setState(() => _entryError = issue);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _entryError = null);
    final ok = await _vm.checkRegistrationCode(_email.text, _code.text);
    if (!mounted) {
      return;
    }
    if (ok) {
      setState(() => _step = 3);
      return;
    }
    _handleRegistrationError();
  }

  void _handleRegistrationError() {
    final message =
        ref.read(serverIdentityProvider).asData?.value.message ??
        'Could not complete registration. Try again.';
    setState(() {
      if (message == 'Registration is unavailable for this email.') {
        _step = 1;
        _emailError = true;
        _entryError = 'Email is already registered or unavailable.';
        _code.clear();
      } else if (message.startsWith('Invalid or expired code')) {
        _step = 2;
        _entryError = message;
        _code.clear();
      } else {
        _entryError = message;
      }
    });
  }

  Future<void> _finishRegistration() async {
    if (!(_form.currentState?.validate() ?? false)) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _entryError = null);
    final email = _email.text;
    final password = _password.text;
    final ok = await _vm.createAccountForLogin(
      email,
      password,
      _name.text,
      _code.text,
    );
    if (!mounted) {
      return;
    }
    _password.clear();
    _confirm.clear();
    if (!ok) {
      _handleRegistrationError();
      return;
    }
    _code.clear();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: Dialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          insetPadding: const EdgeInsets.symmetric(horizontal: 28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 350),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircleAvatar(
                    radius: 30,
                    backgroundColor: Color(0xFFE1F3E7),
                    child: Icon(
                      Icons.check_rounded,
                      color: Color(0xFF297453),
                      size: 38,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Registration successful!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Your account is ready.\nLet\'s start building better habits.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _muted, fontSize: 13),
                  ),
                  const SizedBox(height: 22),
                  _primary(
                    'Continue to HDS',
                    () => Navigator.of(dialogContext).pop(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted) {
      return;
    }
    _switchMode();
    setState(() => _expandedLogin = true);
    await _vm.authenticate(email: email, password: password);
    if (!mounted) {
      return;
    }
    final result = ref.read(serverIdentityProvider).asData?.value;
    if (result?.account == null) {
      setState(
        () => _entryError =
            result?.message ?? 'Account created. Sign in to continue.',
      );
    } else if (!widget.startup && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _loginEntry() async {
    if (!(_form.currentState?.validate() ?? false)) {
      return;
    }
    setState(() => _entryError = null);
    await _submit();
    if (!mounted) {
      return;
    }
    final result = ref.read(serverIdentityProvider).asData?.value;
    if (result?.account == null) {
      if (result?.message ==
          'Password reset. Sign in with your new password.') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Password reset. Sign in with your new password.'),
          ),
        );
      } else {
        setState(() => _entryError = result?.message);
      }
    }
  }

  Future<void> _googleEntry() async {
    setState(() => _entryError = null);
    await _googleLogin();
    if (!mounted) {
      return;
    }
    final result = ref.read(serverIdentityProvider).asData?.value;
    if (result?.account == null) {
      setState(() => _entryError = result?.message);
    }
  }

  Widget _primary(String title, VoidCallback? onPressed) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: _orange,
        foregroundColor: _ink,
        disabledBackgroundColor: const Color(0xFFE4C8A3),
        disabledForegroundColor: _muted,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
      onPressed: onPressed,
      child: Text(title),
    ),
  );

  Widget _link(String text, VoidCallback? action) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: _accent,
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    ),
    onPressed: action,
    child: Text(text, textAlign: TextAlign.center),
  );

  Widget _entryField(
    String label,
    String hint,
    TextEditingController controller,
    IconData icon,
    bool busy, {
    String? Function(String?)? validator,
    TextInputType? keyboard,
    bool secret = false,
    bool confirmation = false,
    bool emailError = false,
    int? maxLength,
  }) {
    final hidden = confirmation ? _obscureConfirm : _obscure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13,
            color: _ink,
          ),
        ),
        const SizedBox(height: 7),
        TextFormField(
          controller: controller,
          enabled: !busy,
          keyboardType: keyboard,
          obscureText: secret && hidden,
          autocorrect: false,
          enableSuggestions: !secret && keyboard != TextInputType.emailAddress,
          maxLength: maxLength,
          validator: validator,
          onChanged: (_) {
            if (_entryError != null) {
              setState(() {
                _entryError = null;
                _emailError = false;
              });
            }
          },
          style: const TextStyle(fontSize: 14, color: _ink),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 13, color: _muted),
            counterText: '',
            isDense: true,
            filled: true,
            fillColor: emailError ? const Color(0xFFFBE4E6) : _surface,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 15,
            ),
            prefixIcon: Icon(icon, color: emailError ? _red : _muted, size: 22),
            suffixIcon: secret
                ? IconButton(
                    tooltip: hidden ? 'Show password' : 'Hide password',
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            if (confirmation) {
                              _obscureConfirm = !_obscureConfirm;
                            } else {
                              _obscure = !_obscure;
                            }
                          }),
                    icon: Icon(
                      hidden
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 21,
                      color: _muted,
                    ),
                  )
                : null,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: const BorderSide(color: _orange, width: 1.5),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: const BorderSide(color: _red),
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(String title, String subtitle, double logoSize) => Column(
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(logoSize * .23),
        child: Image.memory(
          _authLogo,
          width: logoSize,
          height: logoSize,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          semanticLabel: 'HDS logo',
        ),
      ),
      const SizedBox(height: 17),
      Text(
        title,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 26,
          height: 1.15,
          fontWeight: FontWeight.w800,
          color: _ink,
          letterSpacing: -.5,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        subtitle,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13, height: 1.4, color: _muted),
      ),
    ],
  );

  Widget _social(bool busy, {required bool register, bool divider = true}) =>
      Column(
        children: [
          if (divider) ...[
            Row(
              children: [
                if (register)
                  const Expanded(child: Divider(color: Color(0xFFDFE0DD))),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Text(
                    register ? 'or register with' : 'or continue with',
                    style: const TextStyle(fontSize: 12, color: _muted),
                  ),
                ),
                if (register)
                  const Expanded(child: Divider(color: Color(0xFFDFE0DD))),
              ],
            ),
            const SizedBox(height: 16),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _socialAction(
                'Google',
                Image.memory(
                  _googleLogo,
                  width: 27,
                  height: 27,
                  gaplessPlayback: true,
                ),
                busy || !_googleEnabled ? null : _googleEntry,
                Colors.white,
              ),
              const SizedBox(width: 36),
              _socialAction(
                'Guest',
                const Icon(Icons.person_outline_rounded, size: 29, color: _ink),
                busy || (widget.startup && widget.onContinueAsGuest == null)
                    ? null
                    : () async {
                        if (widget.onContinueAsGuest != null) {
                          await _enterGuest();
                        } else if (mounted && Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        }
                      },
                _surface,
              ),
            ],
          ),
          const SizedBox(height: 22),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                register
                    ? 'Already have an account?'
                    : "Don't have an account?",
                style: const TextStyle(fontSize: 13, color: _muted),
              ),
              _link(
                register ? 'Login' : 'Register',
                busy ? null : () => _switchMode(register: !register),
              ),
            ],
          ),
        ],
      );

  Widget _socialAction(
    String label,
    Widget icon,
    VoidCallback? action,
    Color color,
  ) => Column(
    children: [
      Material(
        color: color,
        borderRadius: BorderRadius.circular(17),
        child: InkWell(
          onTap: action,
          borderRadius: BorderRadius.circular(17),
          child: Semantics(
            button: true,
            label: label,
            enabled: action != null,
            child: SizedBox(
              width: 56,
              height: 56,
              child: Center(
                child: Opacity(opacity: action == null ? .45 : 1, child: icon),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        label,
        style: const TextStyle(
          fontSize: 13,
          color: _ink,
          fontWeight: FontWeight.w500,
        ),
      ),
    ],
  );

  Widget _stepIndicator() => Column(
    children: [
      Text(
        'Step ${_step + 1} of 4',
        style: const TextStyle(
          fontSize: 11,
          color: _ink,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 9),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(
          4,
          (i) => Container(
            width: 28,
            height: 4,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: i <= _step ? _orange : _surface,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _error() => _entryError == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.error_outline, size: 16, color: _red),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _entryError!,
                  style: const TextStyle(fontSize: 12, color: _red),
                ),
              ),
            ],
          ),
        );

  Widget _otp(bool busy) => SizedBox(
    height: 56,
    child: Stack(
      children: [
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _code,
          builder: (context, value, _) => Row(
            children: List.generate(
              6,
              (i) => Expanded(
                child: Container(
                  height: 54,
                  margin: EdgeInsets.only(right: i == 5 ? 0 : 7),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == value.text.length && _otpFocus.hasFocus
                        ? _orange
                        : _surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    i < value.text.length
                        ? value.text[i]
                        : i == value.text.length && _otpFocus.hasFocus
                        ? '|'
                        : '',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: TextField(
            controller: _code,
            focusNode: _otpFocus,
            enabled: !busy,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            style: const TextStyle(color: Colors.transparent, fontSize: 18),
            cursorColor: Colors.transparent,
            showCursor: false,
            decoration: const InputDecoration(
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              filled: false,
              contentPadding: EdgeInsets.zero,
              counterText: '',
            ),
            onTap: () => setState(() {}),
            onChanged: (_) => setState(() => _entryError = null),
          ),
        ),
      ],
    ),
  );

  Widget _registrationFields(bool busy) {
    switch (_step) {
      case 0:
        return Column(
          children: [
            _entryField(
              'Full name',
              'Enter your full name',
              _name,
              Icons.person_outline,
              busy,
              maxLength: 60,
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Enter your full name.' : null,
            ),
            _error(),
            const SizedBox(height: 16),
            _primary(
              'Continue',
              busy
                  ? null
                  : () {
                      if (!(_form.currentState?.validate() ?? false)) {
                        return;
                      }
                      FocusScope.of(context).unfocus();
                      setState(() {
                        _step = 1;
                        _entryError = null;
                      });
                    },
            ),
          ],
        );
      case 1:
        return Column(
          children: [
            _entryField(
              'Email address',
              'Enter your email',
              _email,
              Icons.mail_outline,
              busy,
              keyboard: TextInputType.emailAddress,
              emailError: _emailError,
              validator: (v) => validateIdentityEmail(v, registration: true),
            ),
            _error(),
            const SizedBox(height: 16),
            _primary('Confirm', busy ? null : () => _requestRegistrationCode()),
          ],
        );
      case 2:
        return Column(
          children: [
            Text(
              _email.text.trim(),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: _ink),
            ),
            _link('Change email', busy ? null : _backStep),
            const SizedBox(height: 5),
            _otp(busy),
            const SizedBox(height: 12),
            const Text(
              "Didn't receive a code?",
              style: TextStyle(fontSize: 12, color: _muted),
            ),
            _link(
              _remaining == 0
                  ? 'Resend code'
                  : 'Resend code (00:${_remaining.toString().padLeft(2, '0')})',
              busy || _remaining > 0
                  ? null
                  : () => _requestRegistrationCode(resend: true),
            ),
            _error(),
            const SizedBox(height: 8),
            _primary('Verify code', busy ? null : _checkRegistrationCode),
          ],
        );
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _entryField(
              'Password',
              'Create a password',
              _password,
              Icons.lock_outline,
              busy,
              secret: true,
              validator: (v) => validateIdentityPassword(v, registration: true),
            ),
            const SizedBox(height: 12),
            _entryField(
              'Confirm password',
              'Re-enter your password',
              _confirm,
              Icons.lock_outline,
              busy,
              secret: true,
              confirmation: true,
              validator: (v) =>
                  v != _password.text ? 'Passwords do not match.' : null,
            ),
            const SizedBox(height: 8),
            const Text(
              'Use a strong and unique password (at least 12 characters).',
              style: TextStyle(fontSize: 11, color: _muted),
            ),
            _error(),
            const SizedBox(height: 14),
            _primary('Register', busy ? null : _finishRegistration),
          ],
        );
    }
  }

  Widget _loginFields(bool busy) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _entryField(
        'Email',
        'Enter your email',
        _email,
        Icons.mail_outline,
        busy,
        keyboard: TextInputType.emailAddress,
        validator: validateIdentityEmail,
      ),
      const SizedBox(height: 14),
      _entryField(
        'Password',
        'Enter your password',
        _password,
        Icons.lock_outline,
        busy,
        secret: true,
        validator: (v) => validateIdentityPassword(v, registration: false),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: _link(
          'Forgot password?',
          busy ? null : () => _switchMode(reset: true),
        ),
      ),
      _error(),
      const SizedBox(height: 4),
      _primary('Login', busy ? null : _loginEntry),
    ],
  );

  Widget _resetFields(bool busy) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _entryField(
        'Email',
        'Enter your email',
        _email,
        Icons.mail_outline,
        busy,
        keyboard: TextInputType.emailAddress,
        validator: validateIdentityEmail,
      ),
      _link(
        'Send email code',
        busy
            ? null
            : () async {
                await _sendCode('reset');
                if (mounted) {
                  final message = ref
                      .read(serverIdentityProvider)
                      .asData
                      ?.value
                      .message;
                  if (message ==
                      'If eligible, check your email for the code.') {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'If eligible, check your email for the code.',
                        ),
                      ),
                    );
                  } else {
                    setState(() => _entryError = message);
                  }
                }
              },
      ),
      _entryField(
        'Verification code',
        'Enter 6-digit code',
        _code,
        Icons.numbers,
        busy,
        keyboard: TextInputType.number,
        maxLength: 6,
        validator: _validateCode,
      ),
      const SizedBox(height: 12),
      _entryField(
        'New password',
        'Create a password',
        _password,
        Icons.lock_outline,
        busy,
        secret: true,
        validator: (v) => validateIdentityPassword(v, registration: true),
      ),
      const SizedBox(height: 12),
      _entryField(
        'Confirm password',
        'Re-enter your password',
        _confirm,
        Icons.lock_outline,
        busy,
        secret: true,
        confirmation: true,
        validator: (v) =>
            v != _password.text ? 'Passwords do not match.' : null,
      ),
      _error(),
      const SizedBox(height: 14),
      _primary('Reset password', busy ? null : _loginEntry),
    ],
  );

  Widget _credentials(IdentityState value) {
    final busy = value.busy || _choosingGuest;
    final register = _register && !_reset;
    final collapsed = !register && !_reset && !_expandedLogin;
    final title = _reset
        ? 'Reset password'
        : register
        ? [
            "Let's get started!",
            "What's your email?",
            'Verify your email',
            'Secure your account',
          ][_step]
        : 'Welcome back!';
    final subtitle = _reset
        ? 'Request a code using your verified email address.'
        : register
        ? [
            'Your journey starts with a small step.',
            'Enter your email to create an account.',
            "We've sent a 6-digit verification code.",
            'Create a password to protect your account.',
          ][_step]
        : "Small steps, better days.\nLet's keep moving forward.";
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final compact = height < 570;
        final topSpace = collapsed
            ? (height * .23).clamp(48.0, 210.0).toDouble()
            : register || _reset
            ? (compact ? 8.0 : 28.0)
            : (compact ? 6.0 : 45.0);
        return SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: height),
                  child: IntrinsicHeight(
                    child: Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (register || _reset || !widget.startup)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: IconButton(
                                tooltip: 'Back',
                                icon: const Icon(Icons.arrow_back, color: _ink),
                                onPressed: busy
                                    ? null
                                    : () {
                                        if (register || _reset) {
                                          _backStep();
                                        } else if (Navigator.of(context)
                                            .canPop()) {
                                          Navigator.of(context).pop();
                                        }
                                      },
                              ),
                            ),
                          SizedBox(height: topSpace),
                          _header(title, subtitle, collapsed ? 88 : 72),
                          if (busy)
                            const Padding(
                              padding: EdgeInsets.only(top: 12),
                              child: LinearProgressIndicator(color: _orange),
                            ),
                          if (register) ...[
                            const SizedBox(height: 22),
                            _stepIndicator(),
                            const SizedBox(height: 30),
                            _registrationFields(busy),
                          ] else if (_reset) ...[
                            const SizedBox(height: 24),
                            _resetFields(busy),
                          ] else ...[
                            if (collapsed)
                              const Spacer()
                            else
                              const SizedBox(height: 22),
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () {
                                      FocusScope.of(context).unfocus();
                                      setState(() {
                                        _expandedLogin = !_expandedLogin;
                                        _entryError = null;
                                      });
                                    },
                              style: TextButton.styleFrom(
                                foregroundColor: _accent,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Flexible(
                                    child: Text(
                                      'Login with another method',
                                      textAlign: TextAlign.center,
                                      softWrap: true,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Icon(
                                    _expandedLogin
                                        ? Icons.keyboard_arrow_up
                                        : Icons.keyboard_arrow_down,
                                    size: 18,
                                  ),
                                ],
                              ),
                            ),
                            if (_expandedLogin) ...[
                              const SizedBox(height: 10),
                              _loginFields(busy),
                            ] else
                              _error(),
                          ],
                          if (!collapsed) const Spacer(),
                          const SizedBox(height: 20),
                          if (!_reset)
                            _social(
                              busy,
                              register: register,
                              divider: !collapsed,
                            ),
                          if (_reset)
                            _link(
                              'Back to login',
                              busy ? null : () => _switchMode(),
                            ),
                          SizedBox(height: compact ? 12 : 32),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _entryPage(IdentityState value) =>
      AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: _background,
          systemNavigationBarColor: _background,
        ),
        child: Theme(
          data: ThemeData.light(useMaterial3: true).copyWith(
            colorScheme: const ColorScheme.light(
              primary: _orange,
              onPrimary: _ink,
              surface: _background,
              onSurface: _ink,
              error: _red,
            ),
            scaffoldBackgroundColor: _background,
            textSelectionTheme: const TextSelectionThemeData(
              cursorColor: _accent,
              selectionColor: Color(0xFFFFD9A4),
              selectionHandleColor: _accent,
            ),
          ),
          child: Scaffold(
            backgroundColor: _background,
            resizeToAvoidBottomInset: true,
            body: SafeArea(child: _credentials(value)),
          ),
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
        if (value.status == IdentityStatus.verified) ...[
          const SizedBox(height: 12),
          const Text('Verify email for password recovery and account linking.'),
          OutlinedButton(
            onPressed: value.busy
                ? null
                : () => _sendCode('verify', email: account.email),
            child: const Text('Send verification code'),
          ),
          TextField(
            controller: _code,
            enabled: !value.busy,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: _field('Verification code', Icons.numbers),
          ),
          OutlinedButton(
            onPressed: value.busy ? null : _verifyCode,
            child: const Text('Verify email'),
          ),
          if (_googleEnabled) ...[
            const SizedBox(height: 12),
            Card(
              elevation: 2,
              child: ExpansionTile(
                leading: Image.memory(_googleLogo, width: 28, height: 28),
                title: const Text(
                  'Connect Google',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text('Use the same email as your HDS account'),
                childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  const Text(
                    'Confirm your HDS password, then choose the matching Google account. Verify your email first if requested.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _linkPassword,
                    enabled: !value.busy,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: _field(
                      'Current HDS password',
                      Icons.lock_outline,
                    ),
                  ),
                  OutlinedButton(
                    onPressed: value.busy ? null : _linkGoogle,
                    child: const Text('Link Google account'),
                  ),
                ],
              ),
            ),
          ],
        ],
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
    final entry = identity.asData?.value;
    if (entry != null && entry.account == null) {
      return _entryPage(entry);
    }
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
                  if (value.account != null) ...[
                    _account(value),
                    const SizedBox(height: 12),
                    const Text(
                      'Habits and journals stay in their own account workspace.',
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
              'Habits use local-first storage. Journal content stays on this device.',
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
