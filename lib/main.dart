import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fvp/fvp.dart' as fvp;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/contact_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/core/services/zenora_data_usage_service.dart';
import 'package:telware_cross_platform/core/services/zenora_push_service.dart';
import 'package:telware_cross_platform/core/providers/token_provider.dart';
import 'package:telware_cross_platform/core/theme/app_theme.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_view_model.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_state.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/models/message_event_models.dart';
import 'package:telware_cross_platform/features/chat/providers/call_provider.dart';
import 'package:telware_cross_platform/features/stories/models/contact_model.dart';
import 'package:telware_cross_platform/features/stories/models/story_model.dart';

import 'features/chat/models/call_state.dart';
import 'features/chat/view/widget/zenora_video_note_pip_overlay.dart';

Future<void> main() async {
  await init();
  runApp(const ProviderScope(child: ZenoraChat()));
}

Future<void> init() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Use FVP only on Android so animated WebM stickers retain their VP8/VP9 alpha channel.
  // Existing VideoPlayer widgets keep their current UI and controller API.
  fvp.registerWith(options: {'platforms': ['android']});
  // await Firebase.initializeApp();
  Hive.registerAdapter(UserModelAdapter());
  Hive.registerAdapter(ContactModelAdapter());
  Hive.registerAdapter(StoryModelAdapter());
  Hive.registerAdapter(ContactModelBlockAdapter());
  Hive.registerAdapter(ChatModelAdapter());
  Hive.registerAdapter(MessageModelAdapter());
  Hive.registerAdapter(MessageEventAdapter());
  Hive.registerAdapter(SendMessageEventAdapter());
  Hive.registerAdapter(DeleteMessageEventAdapter());
  Hive.registerAdapter(EditMessageEventAdapter());
  Hive.registerAdapter(ChatTypeAdapter());
  Hive.registerAdapter(MessageStateAdapter());
  Hive.registerAdapter(MessageTypeAdapter());
  Hive.registerAdapter(DeleteMessageTypeAdapter());
  Hive.registerAdapter(MessageContentTypeAdapter());
  Hive.registerAdapter(TextContentAdapter());
  Hive.registerAdapter(AudioContentAdapter());
  Hive.registerAdapter(ImageContentAdapter());
  Hive.registerAdapter(VideoContentAdapter());
  Hive.registerAdapter(DocumentContentAdapter());
  Hive.registerAdapter(StickerContentAdapter());
  Hive.registerAdapter(EmojiContentAdapter());
  Hive.registerAdapter(GIFContentAdapter());
  Hive.registerAdapter(MessageContentAdapter());

  await Hive.initFlutter();
  await Hive.openBox<ContactModel>('contacts');
  await Hive.openBox<ContactModelBlock>('contacts-block');
  await Hive.openBox<String>('auth-token');
  await Hive.openBox<String>('zenora-session');
  await Hive.openBox<Map>('zenora-auto-download-settings');
  await ZenoraAutoDownloadCoordinator.instance.initialize();
  await Hive.openBox<UserModel>('auth-user');
  await Hive.openBox<List>('chats-box'); // List<ChatModel>
  await Hive.openBox<bool>('zenora-archive-preferences'); // Per-account local archive-folder visibility
  await Hive.openBox<List>('chatting-events-box'); // List<MessageEvent>
  await Hive.openBox<Map>('other-users-box'); // Map<String, UserModel>
  await dotenv.load(fileName: "lib/.env");
  await Hive.openBox<String>('zenora-push-state');
  await ZenoraPushService.instance.initialize();
  // Apply the user's cache retention/size policy before any new media work starts.
  await ZenoraDataUsageService.instance.pruneCache();
}

class ZenoraChat extends ConsumerStatefulWidget {
  const ZenoraChat({super.key});

  @override
  ConsumerState<ZenoraChat> createState() => _ZenoraChatState();
}

class _ZenoraChatState extends ConsumerState<ZenoraChat>
    with WidgetsBindingObserver {
  late GoRouter router;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    router = Routes.appRouter(ref);
    ZenoraPushService.instance.setOpenChatHandler((roomId, messageId) async {
      await router.push(
        Routes.chatScreen,
        extra: <String, String>{
          'chat_id': roomId,
          'message_id': messageId,
        },
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(authViewModelProvider.notifier).init();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    ZenoraPushService.instance.setAppForeground(foreground);
    if (ref.read(tokenProvider) != null) {
      final currentCall = ref.read(callStateProvider);
      final isCallActive = currentCall.voiceCallId?.isNotEmpty == true;
      ref.read(chattingControllerProvider).setAppForeground(
        foreground || isCallActive,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ZenoraPushService.instance.setAppForeground(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authViewModelProvider, (previous, next) {
      if (next.type == AuthStateType.authenticated) {
        unawaited(ZenoraPushService.instance.onAuthenticated());
      } else if (next.type == AuthStateType.unauthenticated) {
        unawaited(ZenoraPushService.instance.onUnauthenticated());
      }
    });
    // Listen to callStateProvider
    ref.listen<CallState>(callStateProvider, (previous, next) {
      debugPrint('*** CallState: $next');
      // Check for the conditions: voiceCallId is not null and isCaller is false
      if (previous?.voiceCallId == null &&
          next.voiceCallId != null &&
          !next.isCaller) {
        debugPrint('*** The call is not from the caller');
        // Get the sender from his id
        router.push(Routes.callScreen, extra: {
          "voiceCallId": next.voiceCallId,
          "user": next.callee
        }).then((_) {
          debugPrint('*** Navigation to call screen completed');
        });
      }
    });

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'Zenora chat',
      theme: appTheme,
      routerConfig: router,
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          if (child != null) child,
          Positioned.fill(
            child: ZenoraVideoNotePipOverlay(router: router),
          ),
        ],
      ),
    );
  }
}
