import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../providers/multi_server_provider.dart';
import '../../screens/settings/add_connection_screen.dart';
import '../../utils/snackbar_helper.dart';
import 'tv_menu.dart';

/// Kinora TV's stand-in for `AuthErrorBanner` (a server answered and refused
/// this account). A banner over the page would sit under the top bar, out of
/// the D-pad's reach, and squash the page; the TV instead says it once in a
/// toast, marks the avatar with a dot and puts the action in the avatar's menu.
({String? signIn, String? denied}) kTvAuthMessages(MultiServerProvider provider) {
  final signIn = provider.authErrorServers;
  final denied = provider.accessDeniedServers;
  return (
    signIn: signIn.isEmpty
        ? null
        : signIn.length == 1
        ? t.connections.sessionExpiredOne(name: signIn.first.displayName)
        : t.connections.sessionExpiredMany(count: signIn.length),
    denied: denied.isEmpty
        ? null
        : denied.length == 1
        ? t.connections.accessDeniedOne(name: denied.first.displayName)
        : t.connections.accessDeniedMany(count: denied.length),
  );
}

const String _signInValue = 'authSignIn';
const String _deniedValue = 'authDenied';

/// The first lines of the avatar's menu while a server refuses the account.
List<KTvMenuEntry<String>> kTvAuthMenuEntries(BuildContext context) {
  final provider = context.read<MultiServerProvider>();
  final (:signIn, :denied) = kTvAuthMessages(provider);
  return [
    if (signIn != null)
      KTvMenuEntry(value: _signInValue, label: t.connections.signInAgain, subtitle: signIn, icon: Symbols.lock_rounded),
    if (denied != null) KTvMenuEntry(value: _deniedValue, label: denied, icon: Symbols.block_rounded),
  ];
}

/// Runs the menu line [value] if it is one of [kTvAuthMenuEntries].
bool kTvHandleAuthMenu(BuildContext context, String value) {
  if (value == _signInValue) {
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AddConnectionScreen())));
    return true;
  }
  if (value == _deniedValue) {
    final denied = kTvAuthMessages(context.read<MultiServerProvider>()).denied;
    if (denied != null) showGlobalErrorSnackBar(denied);
    return true;
  }
  return false;
}

/// Draws nothing; toasts the refusal when it appears (or changes).
class KTvAuthNotice extends StatefulWidget {
  const KTvAuthNotice({super.key});

  @override
  State<KTvAuthNotice> createState() => _KTvAuthNoticeState();
}

class _KTvAuthNoticeState extends State<KTvAuthNotice> {
  String _shown = '';

  @override
  Widget build(BuildContext context) {
    final (:signIn, :denied) = context.select<MultiServerProvider, ({String? signIn, String? denied})>(kTvAuthMessages);
    final message = [?signIn, ?denied].join('\n');
    if (message != _shown) {
      _shown = message;
      if (message.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) showGlobalErrorSnackBar(message);
        });
      }
    }
    return const SizedBox.shrink();
  }
}

/// The avatar with a red dot while a server refuses the account.
class KTvAuthBadge extends StatelessWidget {
  const KTvAuthBadge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final alert = context.select<MultiServerProvider, bool>(
      (p) => p.authErrorServers.isNotEmpty || p.accessDeniedServers.isNotEmpty,
    );
    if (!alert) return child;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        // Inside the avatar's circle: the bar clips it to one.
        const Align(
          alignment: Alignment(0.62, -0.62),
          child: SizedBox.square(
            key: ValueKey('ktv-auth-dot'),
            dimension: 16,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Color(0xFFFF453A),
                shape: BoxShape.circle,
                border: Border.fromBorderSide(BorderSide(color: Color(0xFF000000), width: 2)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
