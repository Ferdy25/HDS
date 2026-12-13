import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/server_identity.dart';
import 'guest_entry_view_model.dart';
import 'server_identity_screen.dart';
import 'server_identity_view_model.dart';

/// Entry routing only. Until workspace isolation ships, all local data
/// stays in the original guest workspace, even with a server session.
class StartupIdentityGate extends ConsumerStatefulWidget {
  const StartupIdentityGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<StartupIdentityGate> createState() =>
      _StartupIdentityGateState();
}

class _StartupIdentityGateState extends ConsumerState<StartupIdentityGate>
    with WidgetsBindingObserver {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => _verify());
  }

  void _verify() {
    if (!mounted) {
      return;
    }
    final current = ref.read(serverIdentityProvider).asData?.value;
    if (current?.account != null &&
        current?.status != IdentityStatus.reauthenticationRequired &&
        current?.busy == false) {
      unawaited(ref.read(serverIdentityProvider.notifier).verify());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _verify();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final identity = ref.watch(serverIdentityProvider);
    final preference = ref.watch(guestEntryProvider);
    final value = identity.asData?.value;

    if (identity.hasError) {
      return const ServerIdentityScreen(startup: true);
    }
    if (value == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (value.account != null &&
        (value.status == IdentityStatus.verified ||
            value.status == IdentityStatus.offline)) {
      return widget.child;
    }
    if (value.account == null) {
      if (preference.hasError) {
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Could not read the saved entry preference.'),
                TextButton(
                  onPressed: () => ref.invalidate(guestEntryProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        );
      }
      if (preference.isLoading && preference.asData == null) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (preference.asData?.value == true) {
        return widget.child;
      }
    }
    return ServerIdentityScreen(
      startup: true,
      onContinueAsGuest: value.account == null
          ? () => ref.read(guestEntryProvider.notifier).setGuest(true)
          : null,
    );
  }
}
