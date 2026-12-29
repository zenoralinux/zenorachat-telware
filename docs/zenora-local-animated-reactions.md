# Local animated message reactions

## Scope

This feature adds Telegram-inspired, one-shot reaction animations to the existing
Telware Flutter client. The message reaction contract, API endpoints, database
schema, web client and room reaction policies are unchanged.

## Runtime behavior

- Local animations start only after the existing reaction write succeeds.
  Removing the current user's reaction does not play an activation effect.
- Newly observed remote reaction count increases in update-only message deltas
  trigger the matching visible reaction chip.
- Initial history hydration, unchanged snapshots and failed optimistic writes
  do not trigger effects.
- Effects are transient in-memory UI events; they are never persisted or sent
  to Zenora Web/API.
- The animated glyph appears in a composited overlay above the reaction chip.
  Flutter draws a short scale/bounce and deterministic particle burst while
  the system emoji font renders the center glyph.
- Custom room emojis use the same generic vector effect without asset downloads.
- The overlay ignores input, does not alter message geometry and removes itself
  after one animation cycle.

## Offline and compatibility

The animation is generated locally by Flutter and has no network, CDN, Lottie
asset, or native Android dependency. Existing message_react.php and
message_reaction_details.php contracts remain authoritative. Channel identity
privacy and optimistic rollback behavior are preserved.

Third-party Telegram TGS files are not bundled because the inspected asset
collection did not declare an explicit redistribution license. Licensed
TGS/Lottie assets can be added later without changing the API contract.
