import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:telware_cross_platform/features/chat/services/zenora_audio_handler.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';
import 'package:telware_cross_platform/core/theme/app_theme.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_controller.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_view_model.dart';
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
  await ZenoraThemeController.instance.initialize();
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
  await Hive.openBox<Map>('zenora-music-playback');
  await dotenv.load(fileName: "lib/.env");
  // Apply the user's cache retention/size policy before any new media work starts.
  await ZenoraDataUsageService.instance.pruneCache();
  // This integration is Android-specific. Other Flutter targets retain their
  // existing playback lifecycle and do not register an Android MediaSession.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    // Restore metadata only. Media files are prepared lazily on a Play action.
    await ZenoraMusicPlaybackService.instance.restorePersistedPlayback();
    await ZenoraAudioHandler.initialize();
  }
}

class ZenoraChat extends ConsumerStatefulWidget {
  const ZenoraChat({super.key});

  @override
  ConsumerState<ZenoraChat> createState() => _ZenoraChatState();
}

class _ZenoraChatState extends ConsumerState<ZenoraChat> {
  late GoRouter router;

  @override
  void initState() {
    super.initState();
    router = Routes.appRouter(ref);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(authViewModelProvider.notifier).init();
    });
  }

  @override
  Widget build(BuildContext context) {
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

    final themeController = ZenoraThemeController.instance;
    return AnimatedBuilder(
      animation: themeController,
      builder: (context, _) => MaterialApp.router(
        debugShowCheckedModeBanner: false,
        title: 'Zenora chat',
        theme: appLightTheme,
        darkTheme: appDarkTheme,
        themeMode: themeController.themeMode,
        routerConfig: router,
        builder: (context, child) {
          Palette.bind(context);
          final isLight =
              Theme.of(context).brightness == Brightness.light;
          final transition = themeController.transition;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness:
                  isLight ? Brightness.dark : Brightness.light,
              systemNavigationBarColor: isLight
                  ? const Color(0xFFFFFFFF)
                  : const Color(0xFF151E27),
              systemNavigationBarIconBrightness:
                  isLight ? Brightness.dark : Brightness.light,
              systemNavigationBarDividerColor:
                  isLight ? const Color(0xFFE5E8EB) : const Color(0xFF151E27),
            ),
            child: RepaintBoundary(
              key: themeController.repaintBoundaryKey,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (child != null) child,
                  Positioned.fill(
                    child: ZenoraVideoNotePipOverlay(router: router),
                  ),
                  if (transition != null)
                    Positioned.fill(
                      child: ZenoraThemeReveal(
                        key: ValueKey(transition),
                        transition: transition,
                        onFinished: () =>
                            themeController.finishTransition(transition),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
