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
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/theme/zenora_accent_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/app_theme.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_view_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/models/message_event_models.dart';
import 'package:telware_cross_platform/features/chat/providers/call_provider.dart';
import 'package:telware_cross_platform/features/stories/models/contact_model.dart';
import 'package:telware_cross_platform/features/stories/models/story_model.dart';

import 'features/chat/models/call_state.dart';

Future<void> main() async {
  await init();
  runApp(const ProviderScope(child: TelWare()));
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
  await Hive.openBox<UserModel>('auth-user');
  await Hive.openBox<List>('chats-box'); // List<ChatModel>
  await Hive.openBox<List>('chatting-events-box'); // List<MessageEvent>
  await Hive.openBox<Map>('other-users-box'); // Map<String, UserModel>
  await dotenv.load(fileName: "lib/.env");
}

class TelWare extends ConsumerStatefulWidget {
  const TelWare({super.key});

  @override
  ConsumerState<TelWare> createState() => _TelWareState();
}

class _TelWareState extends ConsumerState<TelWare> with WidgetsBindingObserver {
  late GoRouter router;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    router = Routes.appRouter(ref);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(authViewModelProvider.notifier).init();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final userId = int.tryParse(ref.read(userProvider)?.id ?? '') ?? 0;
    if (userId > 0) {
      unawaited(
        ref.read(zenoraAccentColorProvider.notifier).refreshForUser(userId),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild the existing Material tree when the account accent is refreshed.
    ref.watch(zenoraAccentColorProvider);
    ref.listen<UserModel?>(userProvider, (previous, next) {
      final accentController = ref.read(zenoraAccentColorProvider.notifier);
      if (next == null) {
        if (previous != null) accentController.resetToDefault();
        return;
      }

      final userId = int.tryParse(next.id ?? '') ?? 0;
      final previousUserId = int.tryParse(previous?.id ?? '') ?? 0;
      if (userId > 0 && userId != previousUserId) {
        unawaited(accentController.refreshForUser(userId));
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
      title: 'TelWare',
      theme: appTheme,
      routerConfig: router,
    );
  }
}
