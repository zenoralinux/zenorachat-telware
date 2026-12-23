import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';

UserModel _profile({
  String username = 'private_login',
  String? publicUsername = 'public_handle',
}) {
  return UserModel(
    username: username,
    publicUsername: publicUsername,
    screenFirstName: 'Profile',
    screenLastName: 'Test',
    email: '',
    status: '',
    bio: '',
    maxFileSize: 0,
    automaticDownloadEnable: false,
    lastSeenPrivacy: '',
    readReceiptsEnablePrivacy: false,
    storiesPrivacy: '',
    picturePrivacy: '',
    invitePermissionsPrivacy: '',
    phone: '',
    id: '42',
  );
}

void main() {
  group('Zenora profile username visibility', () {
    test('public username comes from the public profile handle', () {
      expect(
        ZenoraProfileRepository.publicUsernameOf(
          _profile(publicUsername: '@public_handle'),
        ),
        'public_handle',
      );
    });

    test('missing public username does not fall back to private username', () {
      expect(
        ZenoraProfileRepository.publicUsernameOf(
          _profile(publicUsername: null),
        ),
        isEmpty,
      );
    });

    test('private username stays hidden for reserved system accounts', () {
      expect(
        ZenoraProfileRepository.privateUsernameOf(
          _profile(username: 'stickerbot', publicUsername: 'stickerbot'),
          isCurrentUser: true,
          privacySnapshotLoaded: true,
        ),
        isEmpty,
      );
      expect(
        ZenoraProfileRepository.privateUsernameOf(
          _profile(username: 'zenora_official', publicUsername: 'zenora_official'),
          isCurrentUser: false,
          privacySnapshotLoaded: true,
        ),
        isEmpty,
      );
    });

    test('private username is visible on the owner profile', () {
      expect(
        ZenoraProfileRepository.privateUsernameOf(
          _profile(),
          isCurrentUser: true,
          privacySnapshotLoaded: false,
        ),
        'private_login',
      );
    });

    test('private username is hidden for others until privacy snapshot loads', () {
      expect(
        ZenoraProfileRepository.privateUsernameOf(
          _profile(),
          isCurrentUser: false,
          privacySnapshotLoaded: false,
        ),
        isEmpty,
      );
    });

    test('private username may render for others only after filtered snapshot', () {
      expect(
        ZenoraProfileRepository.privateUsernameOf(
          _profile(username: '@allowed_private'),
          isCurrentUser: false,
          privacySnapshotLoaded: true,
        ),
        'allowed_private',
      );
    });
  });
}
