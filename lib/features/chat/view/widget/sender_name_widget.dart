import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';

class SenderNameWidget extends ConsumerStatefulWidget {
  final bool showInfo, isSentByMe;
  final bool physicalLeftAlignment;
  final String userId;
  final String? senderDisplayName;
  final dynamic keyValue;
  final Color nameColor;

  const SenderNameWidget(
    this.keyValue,
    this.nameColor, {
    super.key,
    required this.showInfo,
    required this.isSentByMe,
    this.physicalLeftAlignment = false,
    required this.userId,
    this.senderDisplayName,
  });

  @override
  ConsumerState<SenderNameWidget> createState() => _SenderNameWidgetState();
}

class _SenderNameWidgetState extends ConsumerState<SenderNameWidget> {
  String otherUserName = '';

  @override
  void initState() {
    super.initState();
    _getName();
  }

  @override
  void didUpdateWidget(covariant SenderNameWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId ||
        oldWidget.senderDisplayName != widget.senderDisplayName ||
        oldWidget.isSentByMe != widget.isSentByMe ||
        oldWidget.showInfo != widget.showInfo) {
      otherUserName = '';
      _getName();
    }
  }

  Future<void> _getName() async {
    if (!widget.showInfo || widget.isSentByMe) return;

    final providedName = widget.senderDisplayName?.trim() ?? '';
    if (providedName.isNotEmpty) {
      if (!mounted) return;
      setState(() => otherUserName = providedName);
      return;
    }

    if (widget.userId.trim().isEmpty || widget.userId.trim() == '0') {
      if (!mounted) return;
      setState(() => otherUserName = 'Unknown user');
      return;
    }

    try {
      final user = await ref
          .read(chatsViewModelProvider.notifier)
          .getUser(widget.userId);
      if (!mounted) return;
      final name = <String>[
        user?.screenFirstName.trim() ?? '',
        user?.screenLastName.trim() ?? '',
      ].where((part) => part.isNotEmpty).join(' ').trim();
      setState(() {
        otherUserName = name.isNotEmpty ? name : (user?.username ?? 'User');
      });
    } catch (error) {
      if (!mounted) return;
      debugPrint('Zenora message sender name load failed: $error');
      setState(() => otherUserName = 'User');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isSentByMe || !widget.showInfo) {
      return const SizedBox.shrink();
    }
    return Text(
      key: ValueKey(
          '${widget.keyValue}${MessageKeys.messageSenderPostfix.value}'),
      otherUserName,
      textAlign: widget.physicalLeftAlignment ? TextAlign.left : null,
      style: TextStyle(
        fontWeight: FontWeight.bold,
        color: widget.nameColor,
        fontSize: 12,
      ),
    );
  }
}
