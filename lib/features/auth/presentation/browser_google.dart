import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_web/web_only.dart' as web;

import '../data/server_identity_repository.dart';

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
        if (mounted) {
          Navigator.pop(context);
        }
      },
    );
  }

  @override
  void dispose() {
    events.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Continue with Google'),
    content: SizedBox(width: 320, height: 55, child: web.renderButton()),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  );
}
