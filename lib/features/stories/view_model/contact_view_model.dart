import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/features/stories/models/contact_model.dart';
import 'package:telware_cross_platform/core/feature_flags.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import '../models/story_model.dart';
import '../repository/contacts_local_repository.dart';
import '../repository/contacts_remote_repository.dart';
import '../utils/utils_functions.dart';

class ContactViewModelState {
  final List<ContactModel> contacts;
  final bool isLoading;

  ContactViewModelState({
    required this.contacts,
    required this.isLoading,
  });

  factory ContactViewModelState.initial() {
    return ContactViewModelState(contacts: [], isLoading: false);
  }

  ContactViewModelState copyWith({
    List<ContactModel>? contacts,
    bool? isLoading,
  }) {
    return ContactViewModelState(
      contacts: contacts ?? this.contacts,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

class ContactViewModel extends StateNotifier<ContactViewModelState> {
  final ContactsLocalRepository _contactsLocalRepository;
  final ContactsRemoteRepository _contactsRemoteRepository;

  ContactViewModel(
      this._contactsLocalRepository, this._contactsRemoteRepository)
      : super(ContactViewModelState.initial());

  Future<void> fetchContacts() async {
    if (!FeatureFlags.storiesEnabled) {
      state = state.copyWith(contacts: const <ContactModel>[], isLoading: false);
      return;
    }

    await _contactsLocalRepository.ensureAccountScope();

    // Hydrate the last successful Stories snapshot before attempting network.
    // Previously a cold offline launch waited for the remote repository and
    // left the persisted stories and their downloaded image bytes undisplayed.
    final localContacts = _contactsLocalRepository.getAllContactsFromHive();
    // Clear any in-memory snapshot from a previous account even when the new
    // account has no Stories or the network is currently unavailable.
    state = state.copyWith(
      contacts: List<ContactModel>.unmodifiable(localContacts),
      isLoading: true,
    );
    _queueAutomaticStoryPreloads(localContacts);

    try {
      final usersFromBackEnd =
          await _contactsRemoteRepository.fetchContactsStoriesFromBackend();
      final myUser = await _contactsRemoteRepository.fetchMyStoriesFromBackend();
      if (myUser != null) usersFromBackEnd.add(myUser);
      await _contactsLocalRepository.saveContactsToHive(usersFromBackEnd);
      final contacts = _contactsLocalRepository.getAllContactsFromHive();
      state = state.copyWith(
        contacts: List<ContactModel>.unmodifiable(contacts),
        isLoading: false,
      );
      _queueAutomaticStoryPreloads(contacts);
    } catch (error) {
      debugPrint('Stories refresh failed; retaining local snapshot: $error');
      state = state.copyWith(
        contacts: localContacts.isNotEmpty
            ? List<ContactModel>.unmodifiable(localContacts)
            : state.contacts,
        isLoading: false,
      );
    }
  }

  void _queueAutomaticStoryPreloads(List<ContactModel> contacts) {
    final client = ZenoraApiClient.instance;
    final now = DateTime.now();
    for (final contact in contacts) {
      for (final story in contact.stories) {
        if (story.storyContent != null ||
            !now.isBefore(story.createdAt.add(const Duration(hours: 24)))) {
          continue;
        }
        // Only same-origin uploaded Story media uses the authenticated
        // protected-media endpoint. External links remain demand-loaded.
        final protectedUrl =
            client.mediaDownloadUrlFromPublicUrl(story.storyContentUrl);
        if (protectedUrl.isEmpty) continue;
        final uri = Uri.tryParse(protectedUrl);
        final storedName =
            (uri?.queryParameters['path'] ?? '').split('/').last;
        final fileName = storedName.isEmpty ? 'story.jpg' : storedName;
        final cacheKey = storyMediaCacheKey(contact.userId, story.storyId);
        unawaited(() async {
          try {
            await ZenoraAutoDownloadCoordinator.schedule(
              url: protectedUrl,
              cacheKey: cacheKey,
              fileName: fileName,
              mediaType: 'stories',
              chatType: 'private',
              sizeBytes: 0,
              onDownloaded: (path) {
                unawaited(_persistPreloadedStory(
                  contact.userId,
                  story.storyId,
                  path,
                ));
              },
            );
          } catch (error) {
            debugPrint('Zenora Story preloader could not queue media: $error');
          }
        }());
      }
    }
  }

  Future<void> _persistPreloadedStory(
    String userId,
    String storyId,
    String path,
  ) async {
    try {
      final file = File(path);
      if (!await file.exists() || await file.length() <= 0) return;
      await _contactsLocalRepository.saveStoryImageLocally(
        userId,
        storyId,
        await file.readAsBytes(),
      );
    } catch (error) {
      debugPrint('Zenora Story preload cache persistence failed: $error');
    }
  }

  Future<void> deleteExpired() async {
    if (!FeatureFlags.storiesEnabled) return;
    try {
      final allContacts = state.contacts;

      final currentDateTime = DateTime.now();

      for (final contact in allContacts) {
        final updatedStories = contact.stories.where((story) {
          final storyDateTime = story.createdAt;
          return currentDateTime
              .isBefore(storyDateTime.add(const Duration(hours: 24)));
        }).toList();
        final updatedContact = contact.copyWith(stories: updatedStories);
        await _contactsLocalRepository.updateContactInHive(updatedContact);
        final updatedContacts = state.contacts.map((u) {
          if (u.userId == contact.userId) {
            return updatedContact;
          }
          return u;
        }).toList();
        state = state.copyWith(contacts: updatedContacts);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Failed to delete expired stories: $e');
      }
    }
  }

  Future<List<StoryModel>> getContactStories(String userId) async {
    return await _contactsLocalRepository.getContactStoriesFromHive(userId);
  }

  Future<ContactModel?> getContactById(String contactId) async {
    return await _contactsLocalRepository.getContactFromHive(contactId);
  }

  Future<void> deleteContact(String contactId) async {
    try {
      await _contactsLocalRepository.deleteContactFromHive(contactId);

      final updatedContacts = state.contacts
          .where((contact) => contact.userId != contactId)
          .toList();
      state = state.copyWith(contacts: updatedContacts);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Failed to delete contact: $e');
      }
    }
  }

  Future<void> markStoryAsSeen(String userId, String storyId) async {
    if (!FeatureFlags.storiesEnabled) return;
    try {
      _contactsRemoteRepository.markStoryAsSeen(storyId);
      final user = await getContactById(userId);
      if (user != null) {
        final updatedStories = user.stories.map((story) {
          if (story.storyId == storyId) {
            return story.copyWith(isSeen: true);
          }
          return story;
        }).toList();

        final updatedUser = user.copyWith(stories: updatedStories);
        await _contactsLocalRepository.updateContactInHive(updatedUser);

        final updatedUsers = state.contacts.map((u) {
          if (u.userId == userId) {
            return updatedUser;
          }
          return u;
        }).toList();

        state = state.copyWith(contacts: updatedUsers);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Failed to mark story as seen: $e');
      }
    }
  }

  Future<void> saveStoryImage(
      String userId, String storyId, Uint8List imageData) async {
    if (!FeatureFlags.storiesEnabled) return;
    try {
      await _contactsLocalRepository.saveStoryImageLocally(
          userId, storyId, imageData);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error saving story image: $e');
      }
    }
  }

  Future<bool> postStory(File storyImage, String storyCaption) async {
    if (!FeatureFlags.storiesEnabled) return false;
    return _contactsRemoteRepository.postStory(storyImage, storyCaption);
  }

  Future<bool> deleteStory(String storyId) async {
    if (!FeatureFlags.storiesEnabled) return false;
    return _contactsRemoteRepository.deleteStory(storyId);
  }

  Future<void> handleStoryImageAndSeenStatus(
      StoryModel story, ContactModel contact, Uint8List image) async {
    if (!FeatureFlags.storiesEnabled) return;
    if (story.storyContent == null) {
      saveStoryImage(contact.userId, story.storyId, image);
    }
    if (!story.isSeen) {
      markStoryAsSeen(contact.userId, story.storyId);
    }
  }

  Future<List<ContactModel>> getListOfContactsFromHive(
      List<String> contactIds) async {
    List<ContactModel> seenUsers = [];
    for (String id in contactIds) {
      ContactModel? user = await getContactById(id);
      if (user != null) seenUsers.add(user);
    }
    return seenUsers;
  }
}

final usersViewModelProvider =
    StateNotifierProvider<ContactViewModel, ContactViewModelState>((ref) {
  final contactsLocalRepository = ref.watch(contactsLocalRepositoryProvider);
  final contactsRemoteRepository = ref.watch(contactsRemoteRepositoryProvider);
  return ContactViewModel(contactsLocalRepository, contactsRemoteRepository);
});
