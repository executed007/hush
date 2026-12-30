# Hush

Hush makes a separate copy of the WhatsApp app already on your Mac and adds a few privacy controls to it. I built it for myself after wanting something like Watusi on the desktop. It isn't made or approved by WhatsApp.

## What it does

- Opening a chat doesn't send blue ticks. Privacy > Mark as Read sends them when you want to.
- Nobody sees you typing or recording.
- Messages other people delete stay in the chat, marked "Deleted".
- The window locks at launch, after 5 minutes away and after sleep. Touch ID or your Mac password opens it.
- You can choose whether your next message says "Forwarded", "Forwarded many times" or nothing.
- You can send an audio file as a voice note.

The Privacy menu has everything, including a settings panel with a switch for each of the first four.

## Building it

You need an Apple silicon Mac, Xcode, and WhatsApp 26.49.75 in your Applications folder. The build stops on any other version, because Hush depends on WhatsApp's internal functions and those can change with an update.

```bash
./native/build.sh
open build/native/Hush.app
```

macOS asks for your password the first time you open each new build. That lets Hush read the key that encrypts your WhatsApp login. Then link it from your phone, like any other WhatsApp device.

Run the tests with `swift test`.

## Before you use it

Modified apps break WhatsApp's terms, and your account could be restricted or banned.

Hush only covers what you do in Hush. If you read a chat on your phone, the ticks still go out. A message deleted before it reaches Hush can't be kept.

I've tested ticks, typing and deleted messages in one-to-one chats. Groups and hidden status views are untested.

Keep the built app to yourself, since it contains WhatsApp's code. This repository doesn't include any of it.

## Branches

`hush-native` is the current version. `hush` is an earlier attempt built around WhatsApp Web, and `main` only has the first design.

## Licence

MIT, see [LICENSE](LICENSE). It covers the code in this repository, not WhatsApp.
