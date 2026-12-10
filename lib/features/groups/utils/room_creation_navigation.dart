import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';

/// Discards the entire create-room wizard before opening the new conversation.
/// Back from the conversation therefore returns to the application home route.
void resetRoomCreationAndOpenChat(
  BuildContext context, {
  required String homeLocation,
  required String chatLocation,
  required ChatModel chat,
}) {
  final router = GoRouter.of(context);
  router.go(homeLocation);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    router.push(chatLocation, extra: <Object?>[chat, <MessageModel>[]]);
  });
}
