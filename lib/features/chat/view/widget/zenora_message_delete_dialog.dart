import 'package:flutter/material.dart';

/// Shared Telegram-style confirmation for single and bulk message deletion.
/// Returns the server scope selected by the user, or null when cancelled.
Future<String?> showZenoraMessageDeleteDialog({
  required BuildContext context,
  required int messageCount,
  required bool isPrivateChat,
  required String counterpartName,
}) async {
  var deleteForBoth = false;
  final countLabel = messageCount == 1 ? '1 message' : '$messageCount messages';
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text('Delete $countLabel?'),
        content: isPrivateChat
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('This action cannot be undone.'),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: deleteForBoth,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text('Also delete for $counterpartName'),
                    onChanged: (value) => setDialogState(
                      () => deleteForBoth = value ?? false,
                    ),
                  ),
                ],
              )
            : const Text('This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext)
                .pop(deleteForBoth ? 'both' : 'me'),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    ),
  );
}
