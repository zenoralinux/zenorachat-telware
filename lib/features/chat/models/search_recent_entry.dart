class SearchRecentEntry {
  final String kind;
  final String id;
  final String title;
  final String? photo;
  final String? username;
  final String? firstName;
  final String? lastName;
  final String roomType;
  final List<String> userIds;
  final String? messageId;

  const SearchRecentEntry({
    required this.kind,
    required this.id,
    required this.title,
    this.photo,
    this.username,
    this.firstName,
    this.lastName,
    this.roomType = 'private',
    this.userIds = const <String>[],
    this.messageId,
  });

  factory SearchRecentEntry.user({
    required String id,
    required String title,
    String? username,
    String? firstName,
    String? lastName,
    String? photo,
  }) {
    return SearchRecentEntry(
      kind: 'user',
      id: id,
      title: title,
      username: username,
      firstName: firstName,
      lastName: lastName,
      photo: photo,
    );
  }

  factory SearchRecentEntry.room({
    required String id,
    required String title,
    required String roomType,
    String? photo,
    List<String> userIds = const <String>[],
    String? messageId,
  }) {
    return SearchRecentEntry(
      kind: 'room',
      id: id,
      title: title,
      roomType: roomType,
      photo: photo,
      userIds: List<String>.unmodifiable(userIds),
      messageId: messageId,
    );
  }

  String get storageKey => '$kind:$id';

  Map<String, dynamic> toMap() => <String, dynamic>{
        'kind': kind,
        'id': id,
        'title': title,
        'photo': photo,
        'username': username,
        'first_name': firstName,
        'last_name': lastName,
        'room_type': roomType,
        'user_ids': userIds,
        'message_id': messageId,
      };

  factory SearchRecentEntry.fromMap(Map<dynamic, dynamic> map) {
    final rawUserIds = map['user_ids'];
    final userIds = rawUserIds is List
        ? rawUserIds.map((value) => value.toString()).toList(growable: false)
        : const <String>[];
    return SearchRecentEntry(
      kind: (map['kind'] ?? '').toString(),
      id: (map['id'] ?? '').toString(),
      title: (map['title'] ?? '').toString(),
      photo: _nullableString(map['photo']),
      username: _nullableString(map['username']),
      firstName: _nullableString(map['first_name']),
      lastName: _nullableString(map['last_name']),
      roomType: (map['room_type'] ?? 'private').toString(),
      userIds: userIds,
      messageId: _nullableString(map['message_id']),
    );
  }

  static String? _nullableString(dynamic value) {
    final normalized = value?.toString().trim() ?? '';
    return normalized.isEmpty ? null : normalized;
  }
}
