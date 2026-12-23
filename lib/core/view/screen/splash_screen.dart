import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_state.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_view_model.dart';

class SplashScreen extends ConsumerWidget {
  const SplashScreen({super.key});

  static const String route = '/splash';
  static const double _logoSize = 112;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    SystemChannels.textInput.invokeMethod('TextInput.hide');

    ref.listen<AuthState>(
      authViewModelProvider,
      (_, state) {
        if (state == AuthState.authenticated) {
          context.go(Routes.home);
        } else if (state == AuthState.unauthenticated) {
          context.go(Routes.logIn);
        }
      },
    );

    return Scaffold(
      backgroundColor: Palette.background,
      body: Center(
        child: Semantics(
          label: 'Zenora chat',
          image: true,
          child: Image.asset(
            'assets/icon/zenora_chat_icon.png',
            width: _logoSize,
            height: _logoSize,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
          ),
        ),
      ),
    );
  }
}
