import 'package:flutter/material.dart';

/// Presents the Telegram-style DM scope choice without changing Telware's
/// surrounding chat UI. The returned value is the exact Zenora API scope.
Future<String?> showZenoraDmPinScopeDialog({
  required BuildContext context,
  required String contactName,
  required bool hasPersonalPin,
  required bool hasSharedPin,
}) {
  // A fresh DM pin defaults to everyone. Existing pins reopen with their
  // current shared/personal choice so a second scope can be managed separately.
  var pinForEveryone =
      hasPersonalPin || hasSharedPin ? hasSharedPin : true;
  final safeContactName =
      contactName.trim().isEmpty ? 'the other participant' : contactName.trim();

  return showDialog<String>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) {
        final selectedScopeExists =
            pinForEveryone ? hasSharedPin : hasPersonalPin;
        return AlertDialog(
          title: const Text('Pin message'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('This message will be pinned for you.'),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: pinForEveryone,
                title: Text('Also pin for $safeContactName'),
                subtitle: const Text('Make this pinned message visible to everyone in this chat.'),
                onChanged: (value) {
                  setDialogState(() {
                    pinForEveryone = value ?? false;
                  });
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
              onPressed: () => Navigator.of(dialogContext)
                  .pop(pinForEveryone ? 'both' : 'me'),
              child: Text(selectedScopeExists ? 'Unpin' : 'Pin'),
            ),
          ],
        );
      },
    ),
  );
}
