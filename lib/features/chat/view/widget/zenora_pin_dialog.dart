import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';

/// Presents Telegram-like DM scope selection while keeping group pin behavior
/// unchanged. Returns true when the server state was changed.
Future<bool> showZenoraPinAction({
  required BuildContext context,
  required ChattingController controller,
  required String chatId,
  required String messageId,
  required ChatType chatType,
  required String otherParticipantName,
}) async {
  if (chatId.trim().isEmpty || messageId.trim().isEmpty) return false;

  if (chatType != ChatType.private) {
    await controller.toggleMessagePin(messageId, chatId);
    return true;
  }

  final pinContext = await controller.fetchMessagePinContext(messageId: messageId);
  if (pinContext['can_pin'] != true) {
    throw Exception('You do not have permission to pin this message.');
  }

  final rawPins = pinContext['pins'];
  final pins = rawPins is List
      ? rawPins.whereType<Map>().map((pin) => pin.map(
            (key, value) => MapEntry(key.toString(), value),
          )).toList()
      : <Map<String, dynamic>>[];
  final hasSharedPin = pins.any((pin) => pin['scope'] == 'shared');
  final hasPersonalPin = pins.any((pin) => pin['scope'] == 'me');
  var alsoPinForOther = hasSharedPin || !hasPersonalPin;
  final displayName = otherParticipantName.trim().isEmpty
      ? 'the other person'
      : otherParticipantName.trim();

  final selectedScope = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: const Text('Pin message'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Keep this message easy to find in the conversation?'),
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: alsoPinForOther,
              title: Text('Also pin for $displayName'),
              subtitle: const Text('The other person will see it in their pinned messages too.'),
              onChanged: (value) {
                setDialogState(() => alsoPinForOther = value ?? false);
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(alsoPinForOther),
            child: const Text('Pin'),
          ),
        ],
      ),
    ),
  );

  if (!context.mounted || selectedScope == null) return false;
  await controller.setMessagePinScope(
    messageId: messageId,
    chatId: chatId,
    scope: selectedScope ? 'both' : 'me',
  );
  return true;
}
