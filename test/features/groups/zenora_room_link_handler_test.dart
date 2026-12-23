import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_room_link_handler.dart';

void main() {
  const base = 'https://miladalizadw.ir/telegram/';

  group('ZenoraRoomLinkHandler.parseUri', () {
    test('resolves a private invite query token', () {
      const token = '0123456789abcdef0123456789abcdef0123456789abcdef';
      final target = ZenoraRoomLinkHandler.parseUri(
        Uri.parse('${base}?joinchat=$token'),
        webBaseUrl: base,
      );
      expect(target?.inviteToken, token);
    });

    test('removes sentence punctuation after an invite URL', () {
      const token = '0123456789abcdef0123456789abcdef0123456789abcdef';
      final uri = ZenoraRoomLinkHandler.uriFromTappedLink(
        '${base}?joinchat=$token.',
      );
      expect(uri, isNotNull);
      final target = ZenoraRoomLinkHandler.parseUri(uri!, webBaseUrl: base);
      expect(target?.inviteToken, token);
    });

    test('matches invite tokens when the web path and query key casing differs', () {
      const token = '0123456789abcdef0123456789abcdef0123456789abcdef';
      final target = ZenoraRoomLinkHandler.parseUri(
        Uri.parse('https://miladalizadw.ir/Telegram/?JOINCHAT=$token'),
        webBaseUrl: base,
      );
      expect(target?.inviteToken, token);
    });

    test('keeps malformed room-invite URLs inside Zenora instead of browser fallback', () {
      final uri = Uri.parse('https://miladalizadw.ir/telegram/?joinchat=invalid');
      expect(ZenoraRoomLinkHandler.isZenoraRoomLinkCandidate(uri, webBaseUrl: base), isTrue);
      expect(
        ZenoraRoomLinkHandler.parseUri(uri, webBaseUrl: base),
        isNull,
      );
    });

    test('does not classify ordinary or unrelated host URLs as Zenora room links', () {
      expect(
        ZenoraRoomLinkHandler.isZenoraRoomLinkCandidate(
          Uri.parse('https://miladalizadw.ir/telegram/privacy'),
        webBaseUrl: base,
        ),
        isFalse,
      );
      expect(
        ZenoraRoomLinkHandler.isZenoraRoomLinkCandidate(
          Uri.parse('https://example.com/telegram/?joinchat=invalid'),
        webBaseUrl: base,
        ),
        isFalse,
      );
    });

    test('resolves a numeric public room id from the existing web origin', () {
      final target = ZenoraRoomLinkHandler.parseUri(
        Uri.parse('${base}?room_id=87'),
        webBaseUrl: base,
      );
      expect(target?.roomId, 87);
    });

    test('resolves public usernames from an @ path', () {
      final target = ZenoraRoomLinkHandler.parseUri(
        Uri.parse('${base}@zenora_news'),
        webBaseUrl: base,
      );
      expect(target?.username, 'zenora_news');
    });

    test('resolves a channel username from a typed path', () {
      final target = ZenoraRoomLinkHandler.parseUri(
        Uri.parse('${base}channel/zenora_news'),
        webBaseUrl: base,
      );
      expect(target?.username, 'zenora_news');
    });

    test('extracts numeric private user IDs from encoded mention tokens', () {
      expect(
        ZenoraRoomLinkHandler.userIdFromMentionToken('@[Milad](42)'),
        42,
      );
    });

    test('rejects malformed or non-numeric encoded mention targets', () {
      expect(
        ZenoraRoomLinkHandler.userIdFromMentionToken('@[Milad](abc)'),
        isNull,
      );
      expect(
        ZenoraRoomLinkHandler.userIdFromMentionToken('Milad'),
        isNull,
      );
    });

    test('rejects links from unrelated hosts', () {
      final target = ZenoraRoomLinkHandler.parseUri(
        Uri.parse('https://example.com/telegram/?room_id=87'),
        webBaseUrl: base,
      );
      expect(target, isNull);
    });

    test('rejects unrelated paths on the Zenora host', () {
      final target = ZenoraRoomLinkHandler.parseUri(
        Uri.parse('https://miladalizadw.ir/profile?room_id=87'),
        webBaseUrl: base,
      );
      expect(target, isNull);
    });
  });
}
