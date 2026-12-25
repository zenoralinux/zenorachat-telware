import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';

import '../../../../core/models/message_model.dart';
import '../../../../core/models/user_model.dart';
import '../../../../core/theme/palette.dart';
import '../../enum/message_enums.dart';
import '../../view_model/chats_view_model.dart';

class ReplyEditFieldHeader extends ConsumerStatefulWidget {
  final Function() onDiscard;
  final MessageModel message;
  final bool isReplyOrEdit;
  final VoidCallback? onTap;
  final Color accentColor;

  const ReplyEditFieldHeader({
    super.key,
    required this.message,
    required this.onDiscard,
    required this.isReplyOrEdit,
    this.onTap,
    this.accentColor = Palette.primary,
  });

  @override
  ConsumerState<ReplyEditFieldHeader> createState() =>
      _ReplyEditFieldHeaderState();
}

class _ReplyEditFieldHeaderState extends ConsumerState<ReplyEditFieldHeader> {
  late Future<UserModel?> _senderFuture;

  @override
  void initState() {
    super.initState();
    _refreshSenderFuture();
  }

  @override
  void didUpdateWidget(covariant ReplyEditFieldHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.senderId != widget.message.senderId ||
        oldWidget.message.searchSenderDisplayName !=
            widget.message.searchSenderDisplayName ||
        oldWidget.isReplyOrEdit != widget.isReplyOrEdit) {
      _refreshSenderFuture();
    }
  }

  double _contrastRatio(Color foreground, Color background) {
    final foregroundLuminance = foreground.computeLuminance();
    final backgroundLuminance = background.computeLuminance();
    final lighter = foregroundLuminance > backgroundLuminance
        ? foregroundLuminance
        : backgroundLuminance;
    final darker = foregroundLuminance > backgroundLuminance
        ? backgroundLuminance
        : foregroundLuminance;
    return (lighter + 0.05) / (darker + 0.05);
  }

  Color _readableAccent(Color accent, Color surface) {
    if (_contrastRatio(accent, surface) >= 4.5) return accent;
    final target = ThemeData.estimateBrightnessForColor(surface) == Brightness.dark
        ? Colors.white
        : Colors.black;
    for (var step = 1; step <= 16; step++) {
      final candidate = Color.lerp(accent, target, step / 16)!;
      if (_contrastRatio(candidate, surface) >= 4.5) return candidate;
    }
    return target;
  }

  void _refreshSenderFuture() {
    final hydratedName = widget.message.searchSenderDisplayName?.trim() ?? '';
    if (widget.isReplyOrEdit && hydratedName.isNotEmpty) {
      _senderFuture = Future<UserModel?>.value(null);
    } else if (widget.isReplyOrEdit &&
        widget.message.senderId.trim().isNotEmpty &&
        widget.message.senderId.trim() != '0') {
      _senderFuture = ref
          .read(chatsViewModelProvider.notifier)
          .getUser(widget.message.senderId);
    } else {
      _senderFuture = Future<UserModel?>.value(
        widget.isReplyOrEdit ? null : ref.read(userProvider),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final isReplyOrEdit = widget.isReplyOrEdit;
    final hydratedName = isReplyOrEdit
        ? message.searchSenderDisplayName?.trim()
        : null;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBackground = isReplyOrEdit
        ? Color.alphaBlend(
            widget.accentColor.withOpacity(isDark ? 0.20 : 0.14),
            Theme.of(context).colorScheme.surface,
          )
        : Palette.trinary;
    final headerAccent = _readableAccent(widget.accentColor, headerBackground);
    final headerText = ThemeData.estimateBrightnessForColor(headerBackground) ==
            Brightness.dark
        ? Colors.white
        : Colors.black87;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: isReplyOrEdit ? widget.onTap : null,
      child: Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Container(
        decoration: BoxDecoration(
          color: headerBackground,
          border: isReplyOrEdit
              ? Border(
                  left: BorderSide(color: headerAccent, width: 3),
                )
              : null,
        ),
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            isReplyOrEdit
                ? Icon(Icons.reply, color: headerAccent)
                : const Icon(Icons.edit, color: Palette.primary),
            const SizedBox(width: 10),
            if (isReplyOrEdit)
              Icon(Icons.person, color: headerAccent),
            if (isReplyOrEdit) const SizedBox(width: 10),
            Expanded(
              child: FutureBuilder<UserModel?>(
                future: _senderFuture,
                builder: (context, snapshot) {
                  final hasHydratedName = hydratedName?.isNotEmpty == true;
                  if (!hasHydratedName &&
                      snapshot.connectionState == ConnectionState.waiting) {
                    return Text(
                      "Loading...",
                      style: TextStyle(
                        color: isReplyOrEdit ? headerAccent : Palette.primary,
                      ),
                    );
                  } else if (!hasHydratedName && snapshot.hasError) {
                    return Text(
                      "Error loading user",
                      style: TextStyle(
                        color: isReplyOrEdit ? headerAccent : Palette.primary,
                      ),
                    );
                  } else if (!hasHydratedName && !snapshot.hasData) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isReplyOrEdit ? "Reply to Unknown User" : "Edit Message",
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: isReplyOrEdit ? headerAccent : Palette.primary,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                        if (isReplyOrEdit)
                          Text(
                            message.messageContentType == MessageContentType.text
                                ? message.content?.getContent() ?? ""
                                : message.messageContentType.content.toUpperCase(),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: headerText,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    );
                  }

                  final userName = hasHydratedName
                      ? hydratedName!
                      : '${snapshot.data!.screenFirstName} ${snapshot.data!.screenLastName}';
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isReplyOrEdit ? "Reply to $userName" : "Edit Message",
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: isReplyOrEdit ? headerAccent : Palette.primary,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                      if (isReplyOrEdit)
                        Text(
                          message.messageContentType == MessageContentType.text
                              ? message.content?.getContent() ?? ""
                              : message.messageContentType.content.toUpperCase(),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: headerText,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  );
                },
              ),
            ),
            GestureDetector(
              onTap: widget.onDiscard,
              child: const Icon(
                Icons.close,
                color: Palette.accentText,
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
