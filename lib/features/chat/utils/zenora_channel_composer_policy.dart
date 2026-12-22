/// Presentation decision for the bottom bar of a channel conversation.
/// Regular posters keep the normal composer; read-only members get only the
/// per-account notification toggle.
enum ZenoraChannelComposerMode { message, mute, unmute }

ZenoraChannelComposerMode zenoraChannelComposerMode({
  required bool isChannel,
  required bool canSendMessages,
  required bool isMuted,
}) {
  if (!isChannel || canSendMessages) {
    return ZenoraChannelComposerMode.message;
  }
  return isMuted
      ? ZenoraChannelComposerMode.unmute
      : ZenoraChannelComposerMode.mute;
}

/// Channels use the same monotonic read cursor as DMs and Saved Messages.
/// Groups keep their additional visible-range receipt protocol.
bool supportsZenoraVisibleReadState({
  required bool isGroup,
  required bool isPrivate,
  required bool isChannel,
}) {
  return isGroup || isPrivate || isChannel;
}
