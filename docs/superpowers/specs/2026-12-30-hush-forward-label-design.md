# Forwarder in Hush

Status: approved 2026-12-30. Brings the owner's separate Forwarder app (`~/Documents/fake-forward`) into Hush. "My call" marks choices Claude made.

## What it does
- **Label menu.** Next message: No label, Forwarded, or Forwarded many times. It applies to the next message sent from WhatsApp's own message box, including photos, videos, files and stickers, then switches off.
- **No label on real forwards.** Choosing "No label" before forwarding someone's message sends it without the "Forwarded" label.
- **Audio as a voice note.** Pick an audio file; it goes to the open chat as a voice note, with its waveform. A confirmation names the chat first.

## Rules that matter
- The choice is off by default, and a small strip above the message box shows it while it is on, with a Cancel button.
- It is used once, in the chat where it was chosen. Switching chats cancels it, so it can never land in the wrong conversation.
- If the label can't be applied, the message is not sent and Hush says why.
- One send at a time through WhatsApp's own screens and limits. No bulk or scheduled sending.
- Locked means no access to the menu.

## Approaches
1. **Set the label inside WhatsApp's own send step: recommended.** No second linked device, no web engine, and WhatsApp's own chats, media handling and message box.
2. Bundle the existing engine: works today, but adds about 148 MB, a second linked device and the version breakage of December 2026.
3. Rebuild Forwarder's window inside Hush: duplicates the chat list and message box for no gain.

## Attachment points (26.49.75)
- Label: `WAMediaItemMetadata setForwardingScore:` (1 or 127) plus `WAMessage setMessageOrigin:` 6. WhatsApp ignores the score without origin 6. Set in `WAChatSessionTransaction willCommit`, before the message is drawn, and checked again in `WAMessagingService sendMessage:`. Typed text never reaches `WAMessageSender sendMessage:transaction:`.
- Voice note: `WAMessageSender sendMessageWithAudioFilePath:outgoingWaveform:…`. Conversion to the voice note format is macOS's own (my call); carry over Forwarder's checks and waveform code from `Media.swift`.

## Order and proof
All live checks use the owner's own "Message yourself" chat, and the owner presses Send. No helper is needed.
1. Label on text, then a photo. Proof: the phone shows the right label for each choice, and the next message has none.
2. No label on a real forward.
3. Audio file as a voice note. Proof: the phone shows a playable voice note with a waveform.

The separate Forwarder app stays as it is until the owner decides.

## Results
Confirmed by the owner in their own chat on 2026-12-30: "Forwarded" on text and photos, and an audio file arriving as a voice note that plays on the phone.
Not yet tried: "No label" on a real forward. Known limit: several photos sent together label only the first.
