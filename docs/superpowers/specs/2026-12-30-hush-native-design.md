# Hush Native: privacy controls inside a personal copy of WhatsApp for Mac

Status: approved 2026-12-30: build separately first, then swap it in for the original. Replaces the web approach in `2026-12-30-hush-design.md`, which stays on branch `hush` as a fallback. "My call" marks choices Claude made.

## Why
The owner wants Hush in the real WhatsApp Mac app, not WhatsApp Web, for personal use.

## What it is
A build script takes the WhatsApp already installed on this Mac, makes a separate copy, adds Hush's code and re-signs it as "Hush", with its own icon, identity and storage. The installed WhatsApp is only read until the final swap, which is a separate step the owner confirms.

## What it does
| Feature | Behaviour |
|---|---|
| No blue ticks | Reading sends nothing. "Mark as read" sends ticks for the open chat. |
| Hide typing | "typing…" and "recording…" are never sent. |
| Keep deleted messages | Messages others delete stay, labelled "deleted". Deleting your own works as usual. |
| Touch ID lock | At launch, after 5 minutes away, and after sleep. Mac password as fallback. |
| Settings | One panel: a switch and a working / not working status per feature. All on by default. |

## Rules that matter
- **Never fail silently.** At launch Hush checks that every function it replaces exists with the expected shape. If a ticks or typing one does not, chats stay covered until "Continue anyway".
- **Pinned version.** The build script accepts only WhatsApp versions that have been checked (now 26.49.75) and stops on any other.
- **Login keys are encrypted.** Hush stores them itself in an encrypted file; the master key lives in the Mac's login keychain. Never plain text, never in logs. If storage fails, Hush stops instead of continuing unsaved.
- No access to the installed WhatsApp's data. No server, analytics or message contents in logs.
- No macOS protection is changed. No jailbreak-style hiding, blocked crash reports or faked identity.
- **The swap can be undone.** It runs only after the helper test passes. The original app is moved to a backup, not deleted, and its chat data is never touched. An undo command puts it back.
- The copy is never shared or uploaded, and never committed to version history.

## Limits
- Unofficial changes break WhatsApp's terms. The ban risk is probably higher than with the web version; a spare number is safer.
- No automatic updates. WhatsApp may eventually refuse the old version until Hush is rebuilt and rechecked.
- Push notifications while closed, iCloud features and system extensions will not work. Calls are untested.
- Reading on the phone or in normal WhatsApp still sends ticks.
- Messages deleted before reaching Hush cannot be kept.
- The lock hides the window; it does not encrypt chats.

## Approaches
1. **Re-signed separate copy: chosen by the owner.** Native look; more upkeep and probably more risk.
2. WhatsApp Web in our own window: further along and probably safer. Kept as the fallback.
3. Code loaded into the installed app: ruled out, because macOS rejects it.

## Attachment points (names found in 26.49.75; behaviour not yet confirmed)
| Feature | Candidate |
|---|---|
| Ticks | `XMPPConnectionMain` `sendReadReceiptsForMessagesIfNeeded:peripheralDeviceOrigin:`. The "read self" functions are left alone at first: they appear to sync your own devices. |
| Typing | `XMPPPresenceControllerMain` `reportChatState:forJID:needsChatStateUpdate:isMetaAIMentioned:mentionedAgentJID:` |
| Deleted | `WAChatStorage` `revokeIncomingMessage:triggeredByMessageWithID:onDate:outOfOrder:revokedByAdminUserJID:deferAction:` |

## How (my calls)
- One Objective-C library loaded by the copy; no third-party dependencies. Lock timing and cover rules carry over from the web version, with their tests.
- Builds go in the git-ignored `build/` folder.

## Order and proof
1. Build script and encrypted key storage. Proof, signed out: login code appears, and saved keys survive a restart.
2. Lock, cover and launch check. Proof: renaming one expected function raises the cover.
3. **Checkpoint:** ask before linking. Then, with a helper, count calls to each attachment point. Stop and report if one is wrong.
4. The three message features and settings.
5. Helper test: grey ticks stay grey after a restart, "Mark as read" turns them blue, no typing shown, deleted text and photo kept, groups included.

6. **Swap:** ask first, then back up the original app and put Hush in its place in Applications. Hush keeps its own identity and storage, so it stays linked. Turning off automatic App Store updates is asked separately. Proof: Hush opens from Applications, and undo restores an original whose signature still verifies.

## Evidence so far
A signed-out copy opened with our code inside, had none of the installed app's data files open, and showed a login code once its key requests were redirected to temporary memory. Linking, staying logged in and all features are untested.
