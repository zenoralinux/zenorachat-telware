import 'package:collection/collection.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/utils/message_text_direction.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/services/zenora_room_link_handler.dart';
import 'package:url_launcher/url_launcher.dart';

bool isHighlight(
  int index,
  int lowerBoundIndex,
  List<MapEntry<int, int>> list,
) {
  if (lowerBoundIndex < list.length) {
    int highlightStart = list[lowerBoundIndex].key;
    int highlightEnd = highlightStart + list[lowerBoundIndex].value;
    return index >= highlightStart && index < highlightEnd;
  }
  return false;
}

class HighlightTextWidget extends StatelessWidget {
  final String text;
  final List<MapEntry<int, int>>
      highlights; // Each entry holds start index and length of highlight
  final TextStyle? normalStyle;
  final TextStyle? highlightStyle;
  final TextStyle? linkStyle;
  final TextStyle mentionStyle;
  final TextOverflow overFlow;
  final int? maxLines;
  final bool enableLinks;
  final bool plainMatchedTextStyle;

  final RegExp _linkRegExp = RegExp(
    r'((https?|ftp)://[^\s/$.?#].[^\s]*)',
    caseSensitive: false,
  );

  final RegExp _mentionRegExp = RegExp(
    r'@\[(.*?)\]\((.*?)\)',
    caseSensitive: false,
  );

  final RegExp _roomUsernameRegExp = RegExp(
    r'(?<![\w./])@[a-z][a-z0-9_]{3,31}\b',
    caseSensitive: false,
  );

  HighlightTextWidget({
    super.key,
    required this.text,
    required this.highlights,
    this.normalStyle,
    this.highlightStyle,
    this.linkStyle,
    this.mentionStyle = const TextStyle(
      color: Color.fromARGB(255, 43, 121, 255),
      fontWeight: FontWeight.bold,
      decoration: TextDecoration.underline,
    ),
    this.overFlow = TextOverflow.clip,
    this.maxLines,
    this.enableLinks = true,
    this.plainMatchedTextStyle = false,
  });

  Future<void> _launchURL(BuildContext context, String url) async {
    final uri = ZenoraRoomLinkHandler.uriFromTappedLink(url);
    if (uri == null) {
      showToastMessage('Could not launch $url');
      return;
    }
    if (await ZenoraRoomLinkHandler.handleUri(context, uri)) return;
    if (ZenoraRoomLinkHandler.isZenoraRoomLinkCandidate(uri)) {
      showToastMessage('This Zenora group or channel link is invalid or unsupported.');
      return;
    }
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      showToastMessage('Could not launch $url');
    }
  }

  Future<void> _openRoomUsername(BuildContext context, String username) async {
    await ZenoraRoomLinkHandler.openPublicUsername(context, username);
  }

  Future<void> _openMentionUser(BuildContext context, String token) async {
    final userId = ZenoraRoomLinkHandler.userIdFromMentionToken(token);
    if (userId == null) return;
    await ZenoraRoomLinkHandler.openPrivateUserById(context, userId.toString());
  }

  @override
  Widget build(BuildContext context) {
    Palette.bind(context);
    final resolvedNormalStyle =
        normalStyle ?? TextStyle(color: Palette.primaryText);
    final resolvedHighlightStyle =
        highlightStyle ?? const TextStyle(color: Palette.error);
    final resolvedLinkStyle = linkStyle ??
        TextStyle(
          color: Palette.accent,
          decoration: TextDecoration.underline,
        );
    if (highlights.length == 1 && highlights[0].key != 0) {
      debugPrint(highlights.toString());
    }

    // Find all links in the text
    final List<RegExpMatch> linkMatches = _linkRegExp.allMatches(text).toList();
    final List<RegExpMatch> mantionMatches =
        _mentionRegExp.allMatches(text).toList();
    final List<MapEntry<int, int>> linkRanges = linkMatches
        .map((match) => MapEntry(match.start, match.end - match.start))
        .toList();
    final List<MapEntry<int, int>> mentionRanges = mantionMatches
        .map((match) => MapEntry(match.start, match.end - match.start))
        .toList();
    final List<RegExpMatch> roomUsernameMatches =
        _roomUsernameRegExp.allMatches(text).toList();
    final List<MapEntry<int, int>> roomUsernameRanges = roomUsernameMatches
        .map((match) => MapEntry(match.start, match.end - match.start))
        .toList();

    final List<MapEntry<int, String>> highlightRanges =
        List.generate(text.length, (index) => MapEntry(index, 'normal'));

    for (var i = 0; i < highlightRanges.length; i++) {
      int lowerBoundIndex = lowerBound<MapEntry<int, int>>(
        highlights,
        MapEntry(i, 0), // Create a temporary MapEntry with the target value
        compare: (a, b) => a.key.compareTo(b.key), // Compare by the key
      );
      if (lowerBoundIndex != 0) {
        lowerBoundIndex = (lowerBoundIndex < highlights.length &&
                highlights[lowerBoundIndex].key == i)
            ? lowerBoundIndex
            : lowerBoundIndex - 1;
      }
      if (isHighlight(i, lowerBoundIndex, highlights)) {
        highlightRanges[i] = MapEntry(i, 'highlight');
        continue;
      }

      lowerBoundIndex = lowerBound<MapEntry<int, int>>(
        mentionRanges,
        MapEntry(i, 0), // Create a temporary MapEntry with the target value
        compare: (a, b) => a.key.compareTo(b.key), // Compare by the key
      );
      if (lowerBoundIndex != 0) {
        lowerBoundIndex = (lowerBoundIndex < mentionRanges.length &&
                mentionRanges[lowerBoundIndex].key == i)
            ? lowerBoundIndex
            : lowerBoundIndex - 1;
      }
      if (isHighlight(i, lowerBoundIndex, mentionRanges)) {
        highlightRanges[i] = MapEntry(i, 'mention');
        continue;
      }

      lowerBoundIndex = lowerBound<MapEntry<int, int>>(
        linkRanges,
        MapEntry(i, 0), // Create a temporary MapEntry with the target value
        compare: (a, b) => a.key.compareTo(b.key), // Compare by the key
      );
      if (lowerBoundIndex != 0) {
        lowerBoundIndex = (lowerBoundIndex < linkRanges.length &&
                linkRanges[lowerBoundIndex].key == i)
            ? lowerBoundIndex
            : lowerBoundIndex - 1;
      }
      if (isHighlight(i, lowerBoundIndex, linkRanges)) {
        highlightRanges[i] = MapEntry(i, 'link');
        continue;
      }

      lowerBoundIndex = lowerBound<MapEntry<int, int>>(
        roomUsernameRanges,
        MapEntry(i, 0),
        compare: (a, b) => a.key.compareTo(b.key),
      );
      if (lowerBoundIndex != 0) {
        lowerBoundIndex = (lowerBoundIndex < roomUsernameRanges.length &&
                roomUsernameRanges[lowerBoundIndex].key == i)
            ? lowerBoundIndex
            : lowerBoundIndex - 1;
      }
      if (isHighlight(i, lowerBoundIndex, roomUsernameRanges)) {
        highlightRanges[i] = MapEntry(i, 'room_username');
        continue;
      }
    }

    final List<MapEntry<String, MapEntry<int, int>>> groupedHighlights = [];

    // group the same type of highlights together
    if (highlightRanges.isNotEmpty) {
      String currentType = highlightRanges[0].value;
      int start = highlightRanges[0].key;
      int length = 1;

      for (int i = 1; i < highlightRanges.length; i++) {
        if (highlightRanges[i].value == currentType) {
          length++;
        } else {
          groupedHighlights.add(MapEntry(currentType, MapEntry(start, length)));

          currentType = highlightRanges[i].value;
          start = highlightRanges[i].key;
          length = 1;
        }
      }

      groupedHighlights.add(MapEntry(currentType, MapEntry(start, length)));
    }

    List<TextSpan> spansForRange(int rangeStart, int rangeEnd) {
      final spans = <TextSpan>[];
      for (final highlight in groupedHighlights) {
        final segmentStart = highlight.value.key > rangeStart
            ? highlight.value.key
            : rangeStart;
        final highlightEnd = highlight.value.key + highlight.value.value;
        final segmentEnd =
            highlightEnd < rangeEnd ? highlightEnd : rangeEnd;
        if (segmentStart >= segmentEnd) continue;

        final segment = text.substring(segmentStart, segmentEnd);
        switch (highlight.key) {
          case 'normal':
            spans.add(TextSpan(text: segment, style: resolvedNormalStyle));
            break;
          case 'highlight':
            spans.add(TextSpan(text: segment, style: resolvedHighlightStyle));
            break;
          case 'link':
            // Isolate URLs as LTR runs at render time. The stored message and
            // API payload remain unchanged.
            spans.add(TextSpan(
              text: '\u2066$segment\u2069',
              style: plainMatchedTextStyle
                  ? resolvedNormalStyle.copyWith(decoration: TextDecoration.none)
                  : resolvedLinkStyle,
              recognizer: enableLinks
                  ? (TapGestureRecognizer()
                    ..onTap = () => _launchURL(context, segment))
                  : null,
            ));
            break;
          case 'room_username':
            spans.add(TextSpan(
              text: segment,
              style: plainMatchedTextStyle
                  ? resolvedNormalStyle.copyWith(decoration: TextDecoration.none)
                  : resolvedLinkStyle,
              recognizer: enableLinks
                  ? (TapGestureRecognizer()
                    ..onTap = () => _openRoomUsername(context, segment))
                  : null,
            ));
            break;
          case 'mention':
            spans.add(TextSpan(
              text: '@${segment.splitMapJoin(
                _mentionRegExp,
                onMatch: (match) => match.group(1)!,
                onNonMatch: (match) => match,
              )}',
              style: plainMatchedTextStyle
                  ? resolvedNormalStyle.copyWith(decoration: TextDecoration.none)
                  : mentionStyle,
              recognizer: enableLinks
                  ? (TapGestureRecognizer()
                    ..onTap = () => _openMentionUser(context, segment))
                  : null,
            ));
            break;
        }
      }
      if (spans.isEmpty && rangeStart == rangeEnd) {
        spans.add(TextSpan(text: '\u200B', style: resolvedNormalStyle));
      }
      return spans;
    }

    RichText buildRichText(
      int rangeStart,
      int rangeEnd,
      TextDirection direction, {
      int? paragraphMaxLines,
    }) {
      return RichText(
        text: TextSpan(children: spansForRange(rangeStart, rangeEnd)),
        textDirection: direction,
        textAlign: TextAlign.start,
        overflow: overFlow,
        maxLines: paragraphMaxLines,
      );
    }

    final fallbackDirection = Directionality.of(context);
    final lineBreaks =
        RegExp(r'\r\n|\n|\r|\u2028|\u2029').allMatches(text);
    final paragraphRanges = <MapEntry<int, int>>[];
    var paragraphStart = 0;
    for (final lineBreak in lineBreaks) {
      paragraphRanges.add(MapEntry(paragraphStart, lineBreak.start));
      paragraphStart = lineBreak.end;
    }
    paragraphRanges.add(MapEntry(paragraphStart, text.length));

    // Keep the existing global maxLines behavior for constrained previews.
    if (maxLines != null || paragraphRanges.length == 1) {
      final direction = resolveMessageTextDirection(text, fallbackDirection);
      return buildRichText(
        0,
        text.length,
        direction,
        paragraphMaxLines: maxLines,
      );
    }

    final paragraphWidgets = paragraphRanges.map((range) {
      final paragraph = text.substring(range.key, range.value);
      final direction =
          resolveMessageTextDirection(paragraph, fallbackDirection);
      return Align(
        alignment: direction == TextDirection.rtl
            ? Alignment.centerRight
            : Alignment.centerLeft,
        child: buildRichText(range.key, range.value, direction),
      );
    }).toList(growable: false);

    // IntrinsicWidth keeps multiline bubbles content-sized while allowing
    // each paragraph to align to its own Unicode bidi direction.
    return IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: paragraphWidgets,
      ),
    );
  }
}
