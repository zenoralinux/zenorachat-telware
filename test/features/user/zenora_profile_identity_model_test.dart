import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';

void main() {
  group('Zenora profile identity model', () {
    test('keeps the private login username separate from public username', () async {
      final user = await UserModel.fromMap(<String, dynamic>{
        'id': '42',
        'username': 'private_login_id',
        'publicUsername': 'public_handle',
        'screenFirstName': 'Milad',
        'screenLastName': 'User',
      });

      expect(user.username, 'private_login_id');
      expect(user.publicUsername, 'public_handle');
    });

    test('does not fall back to private username when public handle is empty', () async {
      final user = await UserModel.fromMap(<String, dynamic>{
        'id': '43',
        'username': 'private_login_id',
        'publicUsername': '',
        'screenFirstName': 'Profile',
      });

      expect(user.username, 'private_login_id');
      expect(user.publicUsername, isEmpty);
    });

    test('supports the legacy public chat_id response alias', () async {
      final user = await UserModel.fromMap(<String, dynamic>{
        'id': '44',
        'username': 'private_login_id',
        'chat_id': 'public_alias',
        'screenFirstName': 'Profile',
      });

      expect(user.publicUsername, 'public_alias');
    });
  });
}
