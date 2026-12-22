/// Direct messages are disabled whenever either participant has blocked
/// the other. The server remains authoritative; this helper maps that state
/// to the native composer permission.
bool canSendZenoraDirectMessage({
  required bool blockedByMe,
  required bool blockedMe,
}) {
  return !blockedByMe && !blockedMe;
}
