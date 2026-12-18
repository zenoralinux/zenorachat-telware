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
        '\${base}?joinchat=$token.',
      );
      expect(uri, isNotNull);
      final target = ZenoraRoomLinkHandler.parseUri(uri!, webBaseUrl: base);
      expect(target?.inviteToken, token);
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
