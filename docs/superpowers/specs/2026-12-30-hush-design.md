# Hush: privacy controls for WhatsApp on the Mac

Status: awaiting approval. "Hush" is a working name. "My call" marks choices Claude made.

## Why
Watusi-style control over WhatsApp on a Mac, for the owner's personal use.

## What it does
| Feature | Behaviour |
|---|---|
| No blue ticks | Reading a chat sends nothing. A "Mark as read" button sends ticks for the open chat. Chats may stay unread on the phone until then. |
| Hide typing | "typing…" and "recording…" are never sent. |
| Keep deleted messages | A message someone else deletes stays, labelled "deleted". Deleting your own messages works as usual. |
| Touch ID lock | Covers the window at launch, after 5 minutes away, and after sleep (sleep is my call). Mac password as fallback. |
| Settings | One panel with a switch and a working / not working status per feature. All on by default (my call). |

## Rules that matter
- **Never fail silently.** If the ticks or typing block cannot attach, the chats stay covered by a warning until the user chooses "Continue anyway" (my call).
- Chats go only between this Mac and WhatsApp. No server, analytics or message contents in logs.
- WhatsApp's page is loaded live from web.whatsapp.com; none of its code or artwork is bundled. Hush has its own name and icon.
- The installed WhatsApp app and macOS protections are not touched.

## Limits
- Only covers reading in Hush. Reading on the phone or in the normal WhatsApp app still sends ticks.
- Deleted messages are kept only if they reached Hush first, and it was running when they were deleted. Media not yet downloaded may be lost.
- The lock hides the window; it does not encrypt chats.
- WhatsApp Web updates can break features.
- Unofficial changes break WhatsApp's terms; the account could be restricted or banned.

## Not included
Notifications, calls, the other ten listed features, view-once saving, faking messages, automatic updates, distribution to others. "Played" marks on voice notes and status views still behave normally.

## Approaches
1. **Own Mac app around WhatsApp Web: chosen direction.** Adding code is supported by macOS. Trade-off: weaker notifications and calls.
2. Re-signed copy of WhatsApp: native feel, but may not open or log in, and needs rebuilding after updates. Not tested.
3. Load code into the installed app: ruled out. macOS ignored it at launch; its signature check refused the same method on a protected test program.

## How (my calls)
- Swift app with one WKWebView and one injected script. No third-party dependencies.
- The script uses the page's own module loader; the lock uses Apple's LocalAuthentication.
- Needed for normal use: attaching and saving files, microphone for voice notes, web links opening in the default browser, staying logged in.

## Order and proof
1. Window, login and lock. The owner links the account.
2. **Checkpoint:** find the attachment points for ticks, typing and deletions. If one is missing, stop and report before building further.
3. The three message features and the settings panel.
4. Check with a second person or number who has agreed to help: no blue ticks, "Mark as read" sends them, no typing shown, deleted message kept.
Automated check: feature logic runs against a fake page, including the "cannot attach" warning.

## Evidence so far
A signed-out throwaway window reached the login screen, ran our script before the page loaded, and saw a module loader. Login and all four features are untested.
