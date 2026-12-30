# Telegram-style local message reaction animations

## Runtime behavior

- Reaction writes remain server-authoritative. The local animation is emitted only after the existing reaction callback completes successfully; removing an already-selected reaction does not play an activation animation.
- Newly observed remote reaction count increases continue to use transient in-memory events. Initial history hydration, unchanged snapshots and failed writes do not trigger effects.
- Picker selection records the pointer's global position. The animation travels from that point to the matching message reaction chip.
- Local selection plays a large, one-shot TGS emoji animation with Telegram's reusable custom-emoji reaction effect as a separate visual layer.
- Newly observed remote reactions use a smaller, compact one-shot treatment.
- The chip retains its normal static emoji glyph, layout, count and selected-state styling. The overlay never changes message geometry and ignores input.

## Offline asset catalog

- A curated set of 15 common Telegram animated-emoji TGS assets is bundled under `assets/tgs/reactions/`.
- Telegram's `custom_emoji_reaction.json` source animation is bundled as `assets/json/telegram_custom_emoji_reaction.json` and rendered as a separate effect layer.
- `ZenoraReactionAssetCatalog` normalizes presentation variation selectors, maps emoji to local assets and keeps a safe effect-only fallback for unsupported emoji.
- The renderer uses the existing `lottie` dependency and gzip TGS decoder already used by the sticker renderer. No additional runtime dependency or CDN request is introduced.

## Compatibility

- Existing `message_react.php` and `message_reaction_details.php` contracts are unchanged.
- Reaction policy, group/channel permissions, identity privacy, optimistic rollback and polling synchronization remain unchanged.
- No new screen, picker category or user-facing setting is introduced.
