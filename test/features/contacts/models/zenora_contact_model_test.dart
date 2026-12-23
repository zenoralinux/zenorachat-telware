import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/contacts/models/zenora_contact_model.dart';

void main() {
  group('ZenoraContact', () {
    test('parses the account contact row and resolves its avatar', () {
      final contact = ZenoraContact.fromMap(
        <String, dynamic>{
          'user_id': 42,
          'custom_name': 'My friend',
          'display_name': 'Alex Example',
          'username': 'alex',
          'chat_id': 'alex_public',
          'avatar_path': 'uploads/alex.jpg',
          'is_online': 1,
          'is_verified': '1',
          'is_bot': 0,
        },
        resolveAvatar: (value) => 'https://cdn.example/$value',
      );

      expect(contact.userId, 42);
      expect(contact.title, 'My friend');
      expect(contact.handle, '@alex_public');
      expect(contact.avatarUrl, 'https://cdn.example/uploads/alex.jpg');
      expect(contact.isOnline, isTrue);
      expect(contact.isVerified, isTrue);
      expect(contact.isBot, isFalse);
    });

    test('uses the public handle and display name when no alias exists', () {
      final contact = ZenoraContact.fromMap(<String, dynamic>{
        'id': 7,
        'display_name': 'Taylor',
        'chat_id': 'taylor_public',
        'is_online': false,
      });

      expect(contact.title, 'Taylor');
      expect(contact.handle, '@taylor_public');
      expect(contact.userId, 7);
    });

    test('maps to a private-chat user model without exposing a phone number', () {
      final contact = ZenoraContact.fromMap(<String, dynamic>{
        'user_id': 18,
        'display_name': 'Jordan Smith',
        'username': '',
        'chat_id': 'jordan',
        'is_online': 1,
      });

      final user = contact.toUserModel();

      expect(user.id, '18');
      expect(user.screenFirstName, 'Jordan');
      expect(user.screenLastName, 'Smith');
      expect(user.publicUsername, 'jordan');
      expect(user.status, 'online');
      expect(user.phone, isEmpty);
    });

    test('parses last-seen timestamp and passes it into chat user model', () {
      final expectedUnix = DateTime.now()
              .toUtc()
              .subtract(const Duration(hours: 2))
              .millisecondsSinceEpoch ~/
          1000;
      final expected = DateTime.fromMillisecondsSinceEpoch(
        expectedUnix * 1000,
        isUtc: true,
      );
      final contact = ZenoraContact.fromMap(<String, dynamic>{
        'user_id': 34,
        'display_name': 'Morgan',
        'is_online': 0,
        'presence_visible': 1,
        'last_seen_unix': expectedUnix,
      });

      expect(contact.lastSeenAt, expected);
      expect(contact.presenceVisible, isTrue);
      expect(contact.presenceLabel, contains('last seen'));
      expect(contact.toUserModel().lastSeenAt, expected);
    });

    test('does not expose exact last-seen data when presence is private', () {
      final contact = ZenoraContact.fromMap(<String, dynamic>{
        'user_id': 35,
        'display_name': 'Private presence',
        'is_online': 0,
        'presence_visible': 0,
        'last_seen_at': '2026-12-23 08:30:00',
        'last_seen_unix': 1798014600,
      });

      expect(contact.presenceVisible, isFalse);
      expect(contact.isOnline, isFalse);
      expect(contact.presenceLabel, 'last seen recently');
    });

    test('recognizes and hides Sticker Bot and Service Notification identities', () {
      final stickerBot = ZenoraContact.fromMap(<String, dynamic>{
        'user_id': 91,
        'display_name': 'Sticker Bot',
        'username': 'stickerbot',
        'chat_id': 'stickerbot',
        'is_bot': 1,
      });
      final serviceNotification = ZenoraContact.fromMap(<String, dynamic>{
        'user_id': 92,
        'display_name': 'Service Notification',
        'username': 'zenora_official',
        'chat_id': 'zenora_official',
      });

      expect(stickerBot.accountType, 'bot');
      expect(stickerBot.isReservedSystemAccount, isTrue);
      expect(stickerBot.username, isEmpty);
      expect(stickerBot.handle, isEmpty);
      expect(stickerBot.toUserModel().isReservedSystemAccount, isTrue);

      expect(serviceNotification.accountType, 'service_notification');
      expect(serviceNotification.isReservedSystemAccount, isTrue);
      expect(serviceNotification.username, isEmpty);
      expect(serviceNotification.handle, isEmpty);
      expect(serviceNotification.toUserModel().isReservedSystemAccount, isTrue);
    });

    test('ignores malformed ids by exposing zero for caller filtering', () {
      final contact = ZenoraContact.fromMap(<String, dynamic>{
        'user_id': 'not-an-id',
        'display_name': 'Invalid',
      });

      expect(contact.userId, 0);
    });
  });
}
