import 'package:telware_cross_platform/core/models/message_model.dart';

/// Removes persisted server messages hidden by the current viewer's DM clear
/// watermark while retaining pending local sends that do not have a server ID.
List<MessageModel> filterCachedMessagesAfterWatermark(
  List<MessageModel> messages,
  int watermark,
) {
  if (watermark <= 0) return List<MessageModel>.from(messages);
  return messages.where((message) {
    final id = int.tryParse(message.id ?? '') ?? 0;
    return id <= 0 || id > watermark;
  }).toList(growable: false);
}
