import 'dart:ui';

import 'package:flutter/material.dart';

/// Telegram-like inline keyboard attached to a StickerBot message.
class StickerBotInlineKeyboard extends StatefulWidget {
  final List<List<Map<String, String>>> rows;
  final Future<void> Function(String data) onPressed;

  const StickerBotInlineKeyboard({
    super.key,
    required this.rows,
    required this.onPressed,
  });

  @override
  State<StickerBotInlineKeyboard> createState() =>
      _StickerBotInlineKeyboardState();
}

class _StickerBotInlineKeyboardState extends State<StickerBotInlineKeyboard> {
  String? _busyData;

  Future<void> _activate(String data) async {
    if (_busyData != null || data.isEmpty) return;
    setState(() => _busyData = data);
    try {
      await widget.onPressed(data);
    } catch (error) {
      if (mounted) {
        final message = error.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bot action failed: $message')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyData = null);
    }
  }

  Widget _button(Map<String, String> button) {
    final data = button['data'] ?? '';
    final label = button['text'] ?? '';
    final isBusy = _busyData == data;
    final disabled = _busyData != null;

    return Expanded(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withOpacity(
                    disabled ? 0.045 : 0.10,
                  ),
              border: Border.all(
                color: Theme.of(context).colorScheme.primary.withOpacity(0.45),
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: disabled ? null : () => _activate(data),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 42),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    child: Center(
                      child: isBusy
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              label,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows
        .where((row) => row.isNotEmpty)
        .map((row) => row.take(2).toList(growable: false))
        .toList(growable: false);
    if (rows.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var index = 0; index < rows.length; index++) ...[
          if (index > 0) const SizedBox(height: 6),
          Row(
            children: [
              for (var buttonIndex = 0;
                  buttonIndex < rows[index].length;
                  buttonIndex++) ...[
                if (buttonIndex > 0) const SizedBox(width: 6),
                _button(rows[index][buttonIndex]),
              ],
            ],
          ),
        ],
      ],
    );
  }
}
