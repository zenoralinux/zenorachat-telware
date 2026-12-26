/// Determines whether a reply header should inherit the replied-to sender's
/// identity accent. Outgoing private/group bubbles use neutral white instead;
/// channel posts and channel mirrors retain their channel identity.
bool shouldUseReplyPreviewIdentityAccent({
  required bool isOutgoing,
  required bool isChannel,
  required bool isChannelGroupMirror,
}) {
  return !isOutgoing || isChannel || isChannelGroupMirror;
}
