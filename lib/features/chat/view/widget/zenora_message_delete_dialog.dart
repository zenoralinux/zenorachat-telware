import 'package:flutter/material.dart';

import 'package:telware_cross_platform/core/theme/palette.dart';

/// Shared Zenora confirmation for single and bulk message deletion.
///
/// Returns [me] when the message should be deleted only for the current user,
/// [both] when it should be deleted for both participants, or null on cancel.
Future<String?> showZenoraMessageDeleteDialog({
  required BuildContext context,
  required int messageCount,
  required bool isPrivateChat,
  required bool isSavedMessages,
  required String counterpartName,
}) {
  // Match the Web client: private chats default to delete-for-everyone.
  // Groups/channels always use the server-authorized shared deletion path;
  // Saved Messages is the only room that must remain account-local.
  var deleteForBoth = !isSavedMessages;
  final safeCount = messageCount < 1 ? 1 : messageCount;
  final countLabel =
      safeCount == 1 ? '1 message' : '$safeCount messages';
  final normalizedName = counterpartName.trim();
  final safeCounterpartName =
      normalizedName.isEmpty ? 'the other person' : normalizedName;

  return showDialog<String>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => Dialog(
        backgroundColor: Palette.secondary,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: 28,
          vertical: 24,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: Palette.error.withAlpha(24),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.delete_outline_rounded,
                        color: Palette.error,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Delete $countLabel?',
                        style: const TextStyle(
                          color: Palette.primaryText,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text(
                  'This action cannot be undone.',
                  style: TextStyle(
                    color: Palette.accentText,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
                if (isPrivateChat && !isSavedMessages) ...[
                  const SizedBox(height: 18),
                  Semantics(
                    container: true,
                    checked: deleteForBoth,
                    label: 'Also delete for $safeCounterpartName',
                    hint: 'Remove the message for both participants.',
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        key: const ValueKey<String>(
                          'delete-for-both-option',
                        ),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setDialogState(
                          () => deleteForBoth = !deleteForBoth,
                        ),
                        child: Ink(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Palette.trinary,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: deleteForBoth
                                  ? Palette.accent.withAlpha(150)
                                  : Palette.quaternary,
                              width: 1,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                curve: Curves.easeOut,
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  color: deleteForBoth
                                      ? Palette.accent
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: deleteForBoth
                                        ? Palette.accent
                                        : Palette.accentText,
                                    width: 1.5,
                                  ),
                                ),
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 120),
                                  child: deleteForBoth
                                      ? const Icon(
                                          Icons.check_rounded,
                                          key: ValueKey<String>('checked'),
                                          size: 16,
                                          color: Colors.white,
                                        )
                                      : const SizedBox(
                                          key: ValueKey<String>('unchecked'),
                                        ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Also delete for $safeCounterpartName',
                                      style: const TextStyle(
                                        color: Palette.primaryText,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      'Remove the message for both sides of this chat.',
                                      style: TextStyle(
                                        color: Palette.accentText,
                                        fontSize: 12,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Palette.accentText,
                        minimumSize: const Size(76, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      onPressed: () =>
                          Navigator.of(dialogContext).pop(null),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Palette.error,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(92, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => Navigator.of(dialogContext).pop(
                        isSavedMessages ? 'me' : (deleteForBoth ? 'both' : 'me'),
                      ),
                      child: const Text(
                        'Delete',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
