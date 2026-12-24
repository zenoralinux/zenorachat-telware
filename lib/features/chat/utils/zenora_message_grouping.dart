import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';

/// Position of a message in a consecutive sender group, in chronological order.
enum ZenoraMessageGroupPosition { single, first, middle, last }

/// Resolves grouping from the already-built chat timeline in O(1) per row.
///
/// Non-message timeline items (date separators, service rows, etc.) deliberately
/// break a group. This avoids merging bubbles across visible timeline boundaries.
class ZenoraMessageGroupResolver {
  const ZenoraMessageGroupResolver._();

  static const Duration groupingWindow = Duration(minutes: 5);

  static ZenoraMessageGroupPosition resolve({
    required List<dynamic> items,
    required int index,
    required ChatType roomType,
  }) {
    if (roomType == ChatType.channel ||
        index < 0 ||
        index >= items.length ||
        items[index] is! MessageModel) {
      return ZenoraMessageGroupPosition.single;
    }

    final current = items[index] as MessageModel;
    if (!_canJoinGroup(current)) {
      return ZenoraMessageGroupPosition.single;
    }

    final previous = index > 0 && items[index - 1] is MessageModel
        ? items[index - 1] as MessageModel
        : null;
    final next = index + 1 < items.length && items[index + 1] is MessageModel
        ? items[index + 1] as MessageModel
        : null;

    final joinsPrevious =
        previous != null && _canJoin(previous, current);
    final joinsNext = next != null && _canJoin(current, next);

    if (joinsPrevious && joinsNext) return ZenoraMessageGroupPosition.middle;
    if (joinsPrevious) return ZenoraMessageGroupPosition.last;
    if (joinsNext) return ZenoraMessageGroupPosition.first;
    return ZenoraMessageGroupPosition.single;
  }

  static bool _canJoin(MessageModel first, MessageModel second) {
    if (!_canJoinGroup(first) || !_canJoinGroup(second)) return false;

    final firstSender = first.senderId.trim();
    final secondSender = second.senderId.trim();
    if (firstSender.isEmpty ||
        secondSender.isEmpty ||
        firstSender != secondSender ||
        first.isChannelGroupMirror != second.isChannelGroupMirror) {
      return false;
    }

    final difference = first.timestamp.difference(second.timestamp).abs();
    return difference <= groupingWindow;
  }

  static bool _canJoinGroup(MessageModel message) {
    if (message.isAnnouncement ||
        message.messageType == MessageType.announcement ||
        message.parentMessage?.trim().isNotEmpty == true ||
        message.isPreviewOnly) {
      return false;
    }

    switch (message.messageContentType) {
      case MessageContentType.sticker:
      case MessageContentType.emoji:
      case MessageContentType.call:
        return false;
      case MessageContentType.video:
        final content = message.content;
        if (content is VideoContent && content.isVideoNote) return false;
        break;
      default:
        break;
    }
    return true;
  }
}

/// Telegram-inspired outgoing/incoming bubble contour.
///
/// Only the trailing corners contract when adjacent messages belong to the
/// same group. Text-like bubbles receive a small curved tail at the group end;
/// media bubbles keep the media contour without a text tail.
class ZenoraMessageBubbleBorder extends ShapeBorder {
  const ZenoraMessageBubbleBorder({
    required this.isOutgoing,
    required this.position,
    this.hasTail = false,
    this.radius = 18,
    this.joinedRadius = 6,
    this.tailWidth = 5,
    this.tailHeight = 8,
  });

  final bool isOutgoing;
  final ZenoraMessageGroupPosition position;
  final bool hasTail;
  final double radius;
  final double joinedRadius;
  final double tailWidth;
  final double tailHeight;

  bool get hasVisibleTail =>
      hasTail &&
      (position == ZenoraMessageGroupPosition.single ||
          position == ZenoraMessageGroupPosition.last);

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    if (rect.isEmpty) return Path();

    final radiusLimit = (math.min(rect.width, rect.height) / 2).toDouble();
    final leadingRadius = math.min(radius, radiusLimit).toDouble();
    final trailingTopRadius = math.min(
      position == ZenoraMessageGroupPosition.middle ||
              position == ZenoraMessageGroupPosition.last
          ? joinedRadius
          : radius,
      radiusLimit,
    ).toDouble();
    final trailingBottomRadius = math.min(
      position == ZenoraMessageGroupPosition.first ||
              position == ZenoraMessageGroupPosition.middle
          ? joinedRadius
          : radius,
      radiusLimit,
    ).toDouble();
    final tail = hasVisibleTail &&
        rect.width >= 18 &&
        rect.height >= 20;
    final tailDepth = math.min(tailHeight, math.max(3, rect.height * 0.28)).toDouble();
    final tailProtrusion = tail ? tailWidth : 0.0;

    // x(0) is the leading edge and x(width) is the trailing edge. This mirrors
    // the same contour for incoming and outgoing messages without RTL guessing.
    double x(double distanceFromLeading) => isOutgoing
        ? rect.left + distanceFromLeading
        : rect.right - distanceFromLeading;

    final top = rect.top;
    final bottom = rect.bottom;
    final width = rect.width;
    final path = Path()
      ..moveTo(x(leadingRadius), top)
      ..lineTo(x(width - trailingTopRadius), top)
      ..quadraticBezierTo(
        x(width),
        top,
        x(width),
        top + trailingTopRadius,
      )
      ..lineTo(
        x(width),
        bottom - trailingBottomRadius - (tail ? tailDepth : 0),
      );

    if (tail) {
      path
        ..cubicTo(
          x(width),
          bottom - tailDepth * 0.3,
          x(width + tailProtrusion * 0.35),
          bottom - tailDepth * 0.05,
          x(width + tailProtrusion),
          bottom + 1,
        )
        ..cubicTo(
          x(width + tailProtrusion * 0.65),
          bottom + 2,
          x(width + tailProtrusion * 0.18),
          bottom + 1,
          x(width - trailingBottomRadius),
          bottom,
        );
    } else {
      path
        ..quadraticBezierTo(
          x(width),
          bottom,
          x(width - trailingBottomRadius),
          bottom,
        );
    }

    path
      ..lineTo(x(leadingRadius), bottom)
      ..quadraticBezierTo(
        x(0),
        bottom,
        x(0),
        bottom - leadingRadius,
      )
      ..lineTo(x(0), top + leadingRadius)
      ..quadraticBezierTo(
        x(0),
        top,
        x(leadingRadius),
        top,
      )
      ..close();

    return path;
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) {
    final inset = math.min(1.0, math.min(rect.width, rect.height) / 4).toDouble();
    return getOuterPath(rect.deflate(inset), textDirection: textDirection);
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    // Painting is performed by ZenoraMessageBubbleSurface so that outgoing
    // gradients can be resolved in the common chat viewport coordinate space.
  }

  @override
  ShapeBorder scale(double t) => ZenoraMessageBubbleBorder(
        isOutgoing: isOutgoing,
        position: position,
        hasTail: hasTail,
        radius: radius * t,
        joinedRadius: joinedRadius * t,
        tailWidth: tailWidth * t,
        tailHeight: tailHeight * t,
      );
}
