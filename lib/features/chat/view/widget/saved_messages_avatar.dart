import 'package:flutter/material.dart';

/// Telegram-inspired identity for the account's private Saved Messages room.
/// It is local and independent of a server-provided room photo.
class SavedMessagesAvatar extends StatelessWidget {
  const SavedMessagesAvatar({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFF55B7F5), Color(0xFF168ACD)],
          ),
        ),
        child: Center(
          child: Icon(
            Icons.bookmark_rounded,
            size: size * 0.53,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
