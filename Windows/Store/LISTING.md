# Text for the Microsoft Store page

Copy each part into the matching box in Partner Center.

## Description

Nova needs the official Roblox app, which is a separate free download from roblox.com. Chat needs a Roblox account.

Nova is a home for the Roblox games you play. Keep your favorites in one library, look through public servers, add visual effects on top of the game window, and talk with other people who use Nova.

- Library: save games by link and start them with one click
- Servers: see public servers with their player count and ping, then join one
- Shaders: effects such as moonlight, golden hour and glass, drawn over the game window
- Background: put a color, a gradient or your own picture behind the Roblox home page
- Game HUD: a small panel on top of the game with servers, effects, notes and chat
- AFK Circle: walks your character in a circle for a time you choose
- Chat: a global chat, private chats and groups. Chat stays off until you sign in, and you can report or block people

Shaders, the background and the HUD can't show when a game runs in exclusive fullscreen.

Nova is an independent open source project. Roblox Corporation does not make, approve or support it. Roblox is a trademark of Roblox Corporation.

## Short description

A library, servers, visual effects and chat for the Roblox games you play.

## Search terms (no names of other products)

game library, game launcher, shaders, server browser, game overlay, game chat

## Properties

- Category: Entertainment
- Privacy policy: https://github.com/timmy100962/nova-roblox-launcher/blob/main/PRIVACY.md
- Website: https://github.com/timmy100962/nova-roblox-launcher
- Support: https://github.com/timmy100962/nova-roblox-launcher/issues
- It depends on other software: the Roblox app and Microsoft Edge WebView2

## Age rating questions

Answer them honestly. These are the ones where Nova is a yes:

- People can talk to each other (chat, private messages and groups)
- People can report and block others, and rules are shown in the app
- Nova shares a name and picture with other people: the Roblox name and avatar, after signing in to chat

Nova has no purchases, ads, gambling or location sharing.

## Why Nova needs runFullTrust

Nova is a normal Windows desktop app (.NET Windows Forms). It finds the Roblox window, captures it with Windows.Graphics.Capture, and draws effects in its own window on top. It also starts Roblox through its roblox: link. A sandboxed app can't do that. Nova does not inject code into Roblox, read its memory or change its files.

graphicsCaptureWithoutBorder hides the yellow frame that Windows draws while an effect is on. Nova asks Windows for permission first, and works without it.

## Notes for certification

- Everything except playing works without Roblox or an account: Home, Library, Servers, Daily Games, Appearance, Shaders settings and Guide.
- To see effects and the HUD, install Roblox from roblox.com, sign in, join any game in a window and turn on a look in Shaders.
- To test chat, open Chat, type a Roblox username, put the code Nova shows in that account's bio, make the bio visible to everyone, and press Check. No password is asked for.
- AFK Circle presses W, A, S and D only while the Roblox window is in front, and stops when you switch away.

## Picture captions

- Shaders: choose a look for the game window
- Servers: find a public server to join
- Game HUD: choose where the panel sits
- Appearance: change Nova's colors
