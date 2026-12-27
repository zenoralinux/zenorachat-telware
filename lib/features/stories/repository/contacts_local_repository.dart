import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:telware_cross_platform/features/stories/models/contact_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import '../models/story_model.dart';
import '../utils/utils_functions.dart';

part 'contacts_local_repository.g.dart';

@Riverpod(keepAlive: true)
ContactsLocalRepository contactsLocalRepository(
    ContactsLocalRepositoryRef ref) {
  final userBox = Hive.box<ContactModel>('contacts');
  return ContactsLocalRepository(userBox);
}

class ContactsLocalRepository {
  final Box<ContactModel> _userBox;

  ContactsLocalRepository(this._userBox);

  String? _activeAccountScope;
  Future<void>? _scopeTask;

  /// Stories still use a legacy Hive box. Bind its rows to the PHP session
  /// identity and clear unowned/previous-account snapshots before any read.
  Future<void> ensureAccountScope() async {
    final scope = await ZenoraApiClient.instance.offlineCacheSessionScope();
    if (_activeAccountScope == scope) return;
    final pending = _scopeTask;
    if (pending != null) {
      await pending;
      if (_activeAccountScope == scope) return;
    }
    final task = _applyAccountScope(scope);
    _scopeTask = task;
    try {
      await task;
    } finally {
      if (identical(_scopeTask, task)) _scopeTask = null;
    }
  }

  Future<void> _applyAccountScope(String scope) async {
    final sessionBox = Hive.isBoxOpen('zenora-session')
        ? Hive.box<String>('zenora-session')
        : await Hive.openBox<String>('zenora-session');
    final previous = sessionBox.get('stories_cache_scope');
    // No owner marker means legacy rows were never account-bound: discard once.
    if (previous != scope) {
      await _userBox.clear();
      await sessionBox.put('stories_cache_scope', scope);
    }
    _activeAccountScope = scope;
  }

  Future<void> saveContactsToHive(List<ContactModel> contacts) async {
    await ensureAccountScope();
    for (final contact in contacts) {
      final existingContact = _userBox.get(contact.userId);
      if (existingContact != null &&
          contact == existingContact &&
          existingContact.userImage != null) {
        continue;
      }

      final previousStories = <String, StoryModel>{
        if (existingContact != null)
          for (final story in existingContact.stories) story.storyId: story,
      };
      final mergedStories = contact.stories.map((story) {
        final previous = previousStories[story.storyId];
        if (previous == null ||
            previous.storyContent == null ||
            previous.storyContentUrl != story.storyContentUrl) {
          return story;
        }
        // Keep bytes downloaded in an earlier session and the local seen state
        // while accepting fresh server metadata for the same story identity.
        return story.copyWith(
          storyContent: previous.storyContent,
          isSeen: story.isSeen || previous.isSeen,
        );
      }).toList(growable: false);

      final retainedAvatar = existingContact != null &&
              existingContact.userImageUrl == contact.userImageUrl
          ? (contact.userImage ?? existingContact.userImage)
          : contact.userImage;
      final mergedContact = contact.copyWith(
        stories: mergedStories,
        userImage: retainedAvatar,
      );

      // Reuse a previously downloaded avatar when its URL has not changed;
      // only fetch image bytes when the account actually needs a new one.
      if (retainedAvatar != null) {
        await _userBox.put(contact.userId, mergedContact);
      } else {
        await _saveContactImageInHive(mergedContact);
      }
    }
  }

  Future<void> _saveContactImageInHive(ContactModel contact) async {
    try {
      Uint8List? imageBytes = await downloadImage(contact.userImageUrl);
      final contactWithImage = contact.copyWith(userImage: imageBytes);
      await _userBox.put(contact.userId, contactWithImage);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error updating contact in Hive: $e');
      }
    }
  }

  Future<List<StoryModel>> getContactStoriesFromHive(String userId) async {
    await ensureAccountScope();
    final contact = _userBox.get(userId);
    return contact?.stories ?? [];
  }

  Future<ContactModel?> getContactFromHive(String userId) async {
    await ensureAccountScope();
    return _userBox.get(userId);
  }

  List<ContactModel> getAllContactsFromHive() {
    return _userBox.values.toList();
  }

  Future<void> deleteContactFromHive(String userId) async {
    await ensureAccountScope();
    final box = Hive.box<ContactModel>('contacts');
    await box.delete(userId);
  }

  Future<void> updateContactInHive(ContactModel updatedContact) async {
    await ensureAccountScope();
    try {
      final existingContact = _userBox.get(updatedContact.userId);

      if (existingContact != null) {
        await _userBox.put(updatedContact.userId, updatedContact);
      } else {
        if (kDebugMode) {
          debugPrint('User not found');
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Failed to update user in Hive: $e');
      }
      throw Exception('Error updating user in Hive');
    }
  }

  Future<void> saveStoryImageLocally(
      String userId, String storyId, Uint8List imageData) async {
    try {
      final user = await getContactFromHive(userId);
      if (user != null) {
        for (var story in user.stories) {
          if (story.storyId == storyId) {
            story.storyContent = imageData;
            break;
          }
        }
        await updateContactInHive(user);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error saving story image to Hive: $e');
      }
    }
  }
}
