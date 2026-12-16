import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Lightweight Telegram-style three-dot activity indicator for chat-list rows.
/// It is deliberately width/height constrained so a live status never moves
/// the unread counters or changes the chat tile's row height.
class ChatListTypingIndicator extends StatefulWidget {
  const ChatListTypingIndicator({
    super.key,
    required this.color,
  });

  final Color color;

  @override
  State<ChatListTypingIndicator> createState() =>
      _ChatListTypingIndicatorState();
}

class _ChatListTypingIndicatorState extends State<ChatListTypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey<String>('chat-list-typing-indicator'),
      width: 18,
      height: 10,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: List<Widget>.generate(3, (index) {
              final phase = (_controller.value - (index / 3)) % 1;
              final pulse =
                  (math.sin(phase * math.pi * 2) + 1) / 2;
              return Transform.translate(
                offset: Offset(0, -2 * pulse),
                child: Opacity(
                  key: ValueKey<String>('chat-list-typing-dot-$index'),
                  opacity: 0.28 + (0.72 * pulse),
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: widget.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
