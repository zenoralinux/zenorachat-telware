# Zenora profile and shared-media integration

This branch keeps the existing Telware profile surface and routes its profile data through the Zenora PHP session API.

## Data ownership

- Profile identity and bio: `ZenoraApiClient.fetchUserProfile`.
- Linked personal channel and latest post: `user_profile_channel.php`.
- Profile photo history and mutations: `profile_photos_list.php`, `profile_photos_upload.php`, `profile_photos_set_current.php`, `profile_photos_delete.php`, and `profile_photos_reorder.php`.
- Conversation-scoped content: `media_timeline.php` and `profile_shared_content.php`.
- Protected media bytes: `media_download.php` through the authenticated Zenora client.

## Profile content scope

A private user's gallery resolves the existing direct-message room without creating a conversation. Group and channel content remains scoped to the room and is authorized by the PHP API. Common groups are verified against participant membership, not inferred from display names.

## Photo viewer

The existing Zenora media viewer is reused. Profile-gallery actions are enabled only for the signed-in user's own gallery; other users' galleries are read-only. The existing viewer's zoom and close-gesture handling remains the shared interaction surface.

## UI constraint

No new route or screen is introduced. The profile content widget is mounted inside the existing Telware profile TabBarView; the profile header, tabs, and surrounding layout remain native Telware widgets.
