import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';

void main() {
  group('ZenoraAvatarAccent web parity', () {
    test('uses the exact web palette and hash for user IDs', () {
      expect(ZenoraAvatarAccent.forUserId('42'), const Color(0xFF0F8FB7));
      expect(ZenoraAvatarAccent.forUserId('7'), const Color(0xFFA752D9));
    });

    test('uses type and room ID in the web chat identity key', () {
      expect(
        ZenoraAvatarAccent.forChat(type: 'group', roomId: 87),
        const Color(0xFF0F8FB7),
      );
      expect(
        ZenoraAvatarAccent.forChat(type: 'channel', roomId: 87),
        const Color(0xFFAA7D2F),
      );
    });

    test('is stable for the same server identity and independent of labels', () {
      expect(
        ZenoraAvatarAccent.forUserId('12345'),
        ZenoraAvatarAccent.forUserId('12345'),
      );
      expect(
        ZenoraAvatarAccent.forUserId('42'),
        isNot(ZenoraAvatarAccent.forUserId('7')),
      );
    });
  });
}
