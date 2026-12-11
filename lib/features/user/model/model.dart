import 'package:flutter/material.dart';

class Session {
  final String title;
  final List<SessionOption> options;
  final String trailing;

  Session({
    required this.title,
    required this.options,
    required this.trailing,
  });
}

class SessionOption {
  final IconData icon;
  final String phoneName;
  final String telegramVersion;
  final String location;
  final String state;
  final Color? color;
  final VoidCallback? onTap;
  final int? sessionId;
  final bool isCurrent;
  final String ipAddress;
  final String createdAt;
  final String lastActiveAt;
  final String? action;

  SessionOption({
    required this.icon,
    required this.phoneName,
    required this.telegramVersion,
    required this.location,
    required this.state,
    this.color,
    this.onTap,
    this.sessionId,
    this.isCurrent = false,
    this.ipAddress = '',
    this.createdAt = '',
    this.lastActiveAt = '',
    this.action,
  });
}
