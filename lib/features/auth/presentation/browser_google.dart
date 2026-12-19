import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_web/web_only.dart' as web;

import '../data/server_identity_repository.dart';
import '../../home/presentation/widgets/hds_dark_theme.dart';

Future<void>? _ready;
Future<bool> prepareGoogle(BuildContext context) async {
  final google = GoogleSignIn.instance;
  ServerIdentityRepository.browserToken = null;
  try {
    await (_ready ??= google.initialize(
      clientId: const String.fromEnvironment('HDS_GOOGLE_CLIENT_ID'),
    ));
    if (!context.mounted) {
      return false;
    }
    final token = await showDialog<String>(
      context: context,
      animationStyle: AnimationStyle.noAnimation,
      builder: (_) => const _GooglePrompt(),
    );
    ServerIdentityRepository.browserToken = token;
    return token != null && token.isNotEmpty;
  } catch (_) {
    _ready = null;
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Check the Google web client and localhost origin.'),
        ),
      );
    }
    return false;
  }
}

class _GooglePrompt extends StatefulWidget {
  const _GooglePrompt();
  @override
  State<_GooglePrompt> createState() => _GooglePromptState();
}

class _GooglePromptState extends State<_GooglePrompt> {
  late final StreamSubscription<GoogleSignInAuthenticationEvent> events;
  @override
  void initState() {
    super.initState();
    events = GoogleSignIn.instance.authenticationEvents.listen(
      (event) {
        if (mounted &&
            event is GoogleSignInAuthenticationEventSignIn &&
            ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context, event.user.authentication.idToken);
        }
      },
      onError: (Object error) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          setState(() => _failed = true);
        }
      },
    );
  }

  bool _failed = false;
  @override
  void dispose() {
    events.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: hdsDarkTheme(context),
    child: Dialog(
      backgroundColor: homeBackground,
      surfaceTintColor: homeBackground,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 386),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Continue with Google',
                style: TextStyle(
                  color: hdsInk,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: web.renderButton(),
              ),
              if (_failed)
                const Text(
                  'Sign-in did not finish. Retry or use your HDS email.',
                  style: TextStyle(color: homeHighlight),
                ),
              if (Uri.base.host == 'localhost')
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text(
                    'Google access blocked?',
                    style: TextStyle(color: hdsMuted, fontSize: 14),
                  ),
                  children: [
                    const Text(
                      'For a “no registered origin” error, add both addresses under Authorized JavaScript origins for your web client.',
                    ),
                    const SizedBox(height: 8),
                    SelectableText('http://localhost\n${Uri.base.origin}'),
                    const SizedBox(height: 8),
                    const Text(
                      'Use hds.cmd google to open the client settings on your PC.',
                    ),
                  ],
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
