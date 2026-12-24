# Changelog

All notable changes to **Azeroth Signature** are documented in this file.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [1.4.0] - 2026-12-24

### Added
- **Signature per channel:** type a signature under a channel to use a different one there. Channels left empty use the main signature.
- **Own signature for this character** switch: give a character its own signature, while the others keep using the shared one. Turning it off goes back to the shared signature and remembers the character's text. It covers the channel signatures too.
- **Battle.net** whispers can be signed. Off by default.
- **Communities:** messages sent from the Guild & Communities window are signed, and each community has its own switch and signature. Until you change them, communities follow **Custom channels**.
- **Try it** button: whispers yourself a message with your signature.
- **Sign in groups with guildmates**, **Don't sign with my own name**, **Tell me when signing is paused** and **Hide other players' signatures**, all off by default, in the new **Extras** card.
- The minimap button and the preview show when signing is paused because the game restricts chat.
- The minimap button's tooltip shows when the signature belongs to this character only.

### Changed
- Updated for Retail patch 12.1.7, so the addon is no longer flagged as out of date.
- Messages are now signed in combat too. Signing only pauses while the game itself restricts chat (boss fights, Mythic+, PvP matches).
- **Reset to defaults** also clears the channels', communities' and characters' own signatures.
- The settings scroll when they don't fit in the window.

### Fixed
- On WoW Forever, characters can be excluded by their full name ("First Surname"), and **Add current** adds the full name, so other characters with the same first name keep signing.

## [1.3.0] - 2026-12-10

### Added
- Minimap button: left-click turns the signature on or off, right-click opens the settings, and you can drag it around the minimap. Its icon is greyed out while the signature is off.
- **Minimap button** switch in the settings, and `/azsig minimap` to show or hide it.
- `/azsig on`, `/azsig off` and `/azsig toggle` to switch the signature from chat.

### Changed
- Modernised options panel: flat cards, on/off switches instead of checkboxes, flat buttons and text fields, and a chat-style live preview with a character counter.
- Settings are saved as soon as you change them; the **Save Settings** button is gone.
- Excluded characters are shown as tags that you remove with a click, and you can add names with **Add** or Enter.
- **Reset to defaults** now asks for a second click before restoring the defaults.
- Channels are laid out in three columns when there's room, and **Raid** explains its Instance Chat behaviour in a tooltip.
- README and CurseForge page now list the supported clients explicitly: Retail 12.0 – 12.1.5 and WoW Forever 1.60.1.

### Removed
- Automatic import of settings from the predecessor addon.

### Fixed
- If a client lacks the modern Settings window, the options panel falls back to the classic Interface Options list instead of failing to load.
- Excluded names written with a realm (such as `Mage123-Silvermoon`) now match the character.
- Chat text is left alone while Retail locks chat messaging, and protected (secret) chat text is never touched.

## [1.2.2] - 2026-10-25

### Changed
- Updated for Retail patch 12.1.5, so the addon is no longer flagged as out of date.
- Messages that would go over the chat length limit once signed are now sent unsigned, instead of losing their last words.

## [1.2.1] - 2026-10-25

### Changed
- No changes to how the addon works. This release is the first one published through the new automated release process.
- The version number shown in the AddOns list now follows the release tag.

## [1.2] - 2026-10-23

### Added
- `/azsig` slash command to open the settings.
- Redesigned options panel, with a live preview of your signature.
- Add current, All and None buttons, and a Reset to defaults button, with on-screen status messages.

### Changed
- Slash commands (such as `/dance` or `/roll`) are never signed.

## [1.0.2] - 2026-10-16

### Added
- Ticking **Raid** now also signs messages sent to **Instance Chat**, since WoW reports `/raid` in an instance group as Instance Chat.

### Changed
- Shorter label for custom channels: "Custom channels (/1, /2...)".
- Internal clean-up of the signing, exclusion and settings-migration code.

### Fixed
- Addon messages no longer fail if the text isn't a plain string.

## [1.0.1] - 2026-10-11

### Added
- Support for **WoW Forever** (Interface 16001).

## [1.0.0] - 2026-10-11

### Added
- Automatic signature added to your outgoing chat messages.
- Choose which channels are signed: Say, Yell, Party, Raid, Instance Chat, Guild, Officer, Whisper and custom channels.
- Excluded characters list, with comma-separated names.
- Options panel under *Options → AddOns → Azeroth Signature*.
- Messages are never signed twice, and nothing is modified during combat.
- Support for **Retail** (Interface 120000).
