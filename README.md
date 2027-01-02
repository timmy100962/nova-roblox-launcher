# Nova Launcher 3.10

Nova is a Roblox launcher and workspace for Mac and Windows. The Mac app targets Apple Silicon and macOS 14 or later. macOS 26 uses native Liquid Glass surfaces, with a material fallback on earlier versions.

Nova is an independent project. Roblox Corporation does not make, approve or support it. It is not related to the Android app called Nova Launcher.

## Install

### Mac

Paste this into Terminal. Run it again to update. Your Nova settings are kept.

```bash
curl -fsSL https://raw.githubusercontent.com/timmy100962/nova-roblox-launcher/main/install.sh | sh
```

You need a Mac with Apple silicon (M1 or newer) and macOS 14 or later. You can read [install.sh](install.sh) first. It downloads the latest release, checks it and puts Nova in Applications.

Nova is not notarized by Apple. If you download the ZIP in a browser instead, macOS blocks it the first time. To allow it, open System Settings > Privacy & Security and choose Open Anyway.

To uninstall, delete Nova Launcher from Applications. Its settings are in ~/Library/Application Support/NovaLauncher.

### Windows

Open PowerShell from the Start menu and paste this. Run it again to update. Your Nova settings are kept.

```powershell
irm https://raw.githubusercontent.com/timmy100962/nova-roblox-launcher/main/install.ps1 | iex
```

You need 64-bit Windows 10 (version 2004) or newer. You can read [install.ps1](install.ps1) first. It downloads the latest release, checks it, puts Nova in your own Programs folder and adds it to the Start menu. It doesn't need administrator rights.

- It has the same pages and looks as the Mac app: Home, Social, Library, AFK Circle, Daily Games, Servers, Roblox Mods, Skies, Cursors, Shaders, Extras, Game HUD, Appearance, Theme Studio, Guide and Settings. Skies, FPS mode, the crosshair, mod links, mod packs, all fonts and cursors, and chat in the game are there too.
- Only on the Mac: a new sky over a game's own sky, moving shader backgrounds, Cursor Lab, shared flag presets, AI Guess, Nova helper, the friends list on Home, more than one Roblox, low FPS mode and saving clips inside Nova (use Win + Alt + G). On Windows a sky shows in games that use Roblox's normal sky.
- Roblox Mods has not been tested with a real Roblox on Windows yet. It makes a separate copy of Roblox with your changes, and leaves the installed one alone. Roblox does not support changed copies and may stop them from working.
- It is tested on Windows with a stand-in for the Roblox window, not with Roblox itself.
- Nova tells you when there's a new version. Versions 3.10 and older can't do that, so update those once by hand.
- In OBS, use Display Capture if your viewers should see the HUD. Game Capture only records Roblox itself.
- Shaders, zoom, the background and the HUD can't show when a game runs in exclusive fullscreen. Windows can draw a thin yellow border around Roblox while a shader is on.
- The Windows app isn't signed yet. If Smart App Control is on (some Windows 11 PCs), Windows blocks Nova. Other PCs may show a warning first.

To uninstall, delete the Nova Launcher folder from %LOCALAPPDATA%\Programs and its Start menu shortcut. Its settings are in %LOCALAPPDATA%\NovaLauncher.

## Code signing policy

The Windows app is not signed yet. Nova plans to use free code signing provided by [SignPath.io](https://about.signpath.io), certificate by [SignPath Foundation](https://signpath.org).

- Committers and reviewers: [timmy100962](https://github.com/timmy100962)
- Approvers: [timmy100962](https://github.com/timmy100962)
- Only files that GitHub builds from this repository ([windows.yml](.github/workflows/windows.yml)) will be signed. A person approves each release first.
- [Privacy policy](PRIVACY.md)

## License

Nova is open source under the [MIT License](LICENSE). Parts made by others are listed in [THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt). Roblox belongs to Roblox Corporation and is not part of Nova.

## Get started

1. Install the official Roblox app in Applications.
2. Open Nova and add a game in Library with the + button.
3. Open Appearance to preview sidebar or top navigation, cards or lists, compact spacing, and a color, gradient, image or looping muted video. Apply saves the layout to Nova.
4. Theme Studio and Cursor Lab style Nova's colors, fonts, shaders and pointer effects.
5. In Roblox Mods, choose a TTF/OTF font (a .zip from a font site is fine) or an OGG sound. Skies, Cursors and Shaders have their own tabs. Brick Clatter targets the legacy death sound. Build a modded copy, quit any running Roblox, and launch the copy from Nova. Building a new copy deletes the older ones. A copy that is open is deleted the next time you build. The crosshair, the game shaders and the opening animation need no build.
6. Servers lists public servers by place ID. Quick join remembers the last game you played and the last public server you were in. If Roblox is already open, Join sends it to the new server, so you leave the game you're in. Servers may fill or close.

## Region lookup

Roblox's public server list does not include locations. Optional region searches contact the third-party RoValra service after you enable it. The service receives the place ID, requested location and your network address. Nova does not upload server contributions or send Roblox credentials. The service may deny access or have incomplete or stale data. Region searches can fail even when public servers are available. Disable lookup at any time in Servers.

## Roblox assets and limitations

Nova builds a separate, locally signed Roblox copy under Application Support. It leaves the original Roblox installation intact. It checks that the installed one is signed by Roblox (or was already signed again on your Mac) before copying it. **The copy loses Roblox's own signature. Roblox warns that changed copies can lead to account action, and it may stop them from opening at any time.** After a Roblox update, build the copy again. The crosshair, game shaders, the Roblox background and the opening animation don't need a copy. Roblox updates can change asset paths or prevent a copy from working. Nova does not modify game code. Games may supply their own fonts, cursors and sounds, so some changes will not appear in every game. Theme Studio shaders and backgrounds apply to Nova's window. Game shaders are drawn on top of Roblox.

Optional graphics flags affect all Roblox launches on this Mac. Nova asks before applying them and backs up the previous settings. Restore refuses to overwrite changes made by another app. Roblox may ignore unsupported flags.

## Assets and guide

The Guide page includes a walkthrough and links to Google Fonts, OpenGameArt, Kenney and Freesound. Check each asset's license and attribution requirements. Nova's cursor art and sound effects are original, and so are 39 of its 76 fonts. The other 37 are free fonts with [their own licenses](Resources/Presets/Fonts/Open/LICENSES.txt). The font presets cover basic Latin characters.

## Build and test

Install Apple's Xcode Command Line Tools, then run:

    ./build.sh
    ./test.sh

The build signs Nova with the release key if it is on this Mac, or ad hoc if not. The app is not notarized by Apple. Tests cover saved settings, input validation, bundled assets, mod packs and graphics flag backup and restore.

Settings, imported files and managed Roblox copies live in ~/Library/Application Support/NovaLauncher. Thumbnails are fetched from Roblox when enabled. Nova never requests your Roblox password. Background images and videos are copied to Nova's settings folder. Videos are limited to 150 MB and images to 20 MB.

Command–1 through Command–9 switch sections. Command–F searches the library.

## Game HUD and Studio kit

Drag the HUD by its top bar to move it. Pick a corner in its settings to put it back.

Game HUD provides a separate macOS panel over the Roblox window when launched
from Nova. Choose its position, top tabs or side menu, size and colors. The
panel includes quick join and public server search. Nova must remain open.
The panel does not change the game's own interface. macOS or fullscreen
behavior may prevent the overlay from appearing in some window modes.

For an actual in-game HUD in an experience you own, use Game HUD > Export
Studio scripts. The export includes a LocalScript, a server Script and setup
instructions. Your layout, colors, font and optional Roblox asset IDs are
written into the LocalScript. The server directory uses MemoryStore and
TeleportService for public servers of the same place. Region labels must be
supplied by a deployment that knows them. Roblox does not provide hosting
region through this script. Published servers are required for teleport tests.

Save Brick Clatter WAV exports the original sound. Upload it to Roblox with
appropriate permissions and enter the resulting asset ID for death audio.
The Studio kit plays that sound on Humanoid.Died. The image asset ID is optional.

Roblox's built-in menus and other creators' game HUDs cannot be rearranged by
Nova. The loading background can be replaced in the separate managed copy.
Roblox warns that modified clients may lead to account action. See
https://en.help.roblox.com/hc/en-us/articles/24275616578708-Anti-cheat-Messages

## Nova helper

Open the helper from AI Guess or the HUD's AI tab. Ask about your screen, or
tell it what to do. It circles the place it wants to click, shows exactly what it
wants to type, and waits until you press Do it. It won't type into password
boxes. It is told not to buy, send or delete things, or play Roblox for you, but
AI makes mistakes, so read each step first.

- **Free:** the Apple On-Device model answers questions and does one step at a
  time. It reads the words on your screen and only gets a rough idea of pictures,
  so it can't play a game. It needs macOS 26 and Apple Intelligence. Your screen stays on your Mac.
- **Claude:** pick Claude and save your own API key in AI Guess for jobs with
  several steps. Each step sends a picture of your screen to Anthropic and costs
  money on your key.

It needs Screen Recording permission to see and Accessibility permission to click
and type.

## AI Guess

AI Guess offers Apple On-Device as a free text-only option on eligible Macs
with macOS 26 or later and Apple Intelligence enabled. Nova displays model
availability and counts attempted guesses against a configurable daily limit
(default 25), resetting at local midnight. This is a local app preference.
Apple may require time to download its model. No API key is needed.

Alternatively, choose OpenAI or Claude, enter a provider API key, and save it
to macOS Keychain. API access and billing are separate from chat subscriptions.
The model ID can be edited if your account uses a different model.

Ask AI for a clue guess, optionally attach a local image, and mark misses to
try again. The Game HUD has a text-only AI tab for use alongside Roblox.
Number guessing and hangman play automatically in Nova, with visible limits
of eight and twelve API calls respectively. Stop a game to cancel further
requests. API calls may incur charges.

Nova sends clues, selected images and game feedback to the chosen provider
only when you request a guess or start a game. It does not capture the screen
or control Roblox. The built-in games check secret answers locally.

## Skies, FPS mode, crosshair and mod links

**Skies** and **Cursors** (with the crosshair) have their own tabs. FPS mode and Get mods are in Roblox Mods.

- **Sky changer** (under works) has 12 skies that Nova draws on your graphics chip, like a galaxy, a black hole and northern lights. Pick one and press **Build and open Roblox**. Your sky replaces the files of Roblox's built-in sky inside a modded copy. Many games download a sky of their own, and a copy can't change those. For them, Nova reads the game's six sky pictures from Roblox's downloads, works out where the camera points, and paints your sky exactly where the old one shows, clouds included. It only reads those pictures and never changes them. This starts when Nova has seen enough of the old sky, so look up at it for a moment after you join. It needs Screen Recording permission. This part isn't finished: the old sky can flash while you move, and in some games yours doesn't show at all. In games whose sky it can't recognize, or while only a little of it is in view, the game's own sky stays. You can turn it off with **Also cover the sky in games that bring their own**.
- **FPS mode** makes plastic, studs and water flat, and asks Roblox for the lowest texture quality and graphics level, no grass and less detail far away. It only uses settings on Roblox's public list, and only in the copy. Roblox decides which ones it follows.
- **Crosshair** draws one of 16 shapes on the middle of the game, in a window that clicks go through. It doesn't aim, click or read the game. Use as cursor too turns it into Roblox's cursor.
- **Roblox cursor** has 20 cursors, a colored arrow and your own PNG. The red dot in the preview shows the spot that clicks. Arrows click with their tip, also those from downloaded mods, and you can switch that. Cursors need a built copy.
- **Get mods** installs a Roblox mod from a [GameBanana](https://gamebanana.com/games/2879) link. Nova checks that the mod is for Roblox and that the site's virus scan marked it clean, unpacks it with macOS's own tools, and keeps only pictures and sounds that Roblox already has a place for. From a big collection it downloads only the look you pick. **Open a file** does the same with a .zip, .rar or .7z you already have, also when it's just a sky's six loose files, like `bk.tex` or `night_bk.tex`. The mods belong to their makers and aren't part of Nova. Your downloaded mods are right below it, under **Your mods**: switch one on, then press **Build and open Roblox**. Only one sky can be on at a time, and **More from this mod** lets you pick another one from the same download.

## Extras (Mac)

The Extras tab shows a clock, FPS, clicks and keys over Roblox, saves the last 30 seconds as a clip, takes screenshots, remembers a shader and crosshair for each game and can show which city your server is in. Your library shows how long you played each game while Nova was open.

It can also let Nova's own Roblox copy open up to three times. Roblox only allows one, so this can get accounts banned. Your installed Roblox isn't changed. Low FPS mode covers the Robloxes in the back with a black screen and gives them less of the Mac.

Extras also has:

- **Party:** sends your game to one of your Nova chats. Everyone there with Nova open gets a notification with a Join button. It can also do this by itself when you join a game.
- **Music:** plays songs from your Mac. Control–Option–P plays or pauses, and Control–Option–N skips.
- **Zoom:** Control–Option–Z in a game. It stays off in shooters.
- **Discord status:** shows your game on your profile. It needs the ID of a free Discord application that you make.
- **Seasons** and **setup codes**, which share your look with a friend as a short text.

Roblox Mods has sounds for jumping, walking, swimming and more, other emoji colors and plain textures.

## Fake Verify

Roblox Mods has a switch that puts a pretend blue check next to your name, on the Roblox home page and on the player list in games. It is a picture on your own screen: other players don't see it, and your account doesn't change. Nova finds your name by reading the words in the Roblox window on your computer. Nothing is saved or sent. Don't use it to trick people.

## Opening animation

Roblox Mods > Opening animation plays a short animation over Roblox's window when you open Roblox: Warp, Portal, Blocks or Neon, in the colors of your Nova theme. It lasts about three seconds, clicks go through it, and Roblox loads behind it. Roblox itself isn't changed. Nova has to be open. If your computer is set to reduce motion, you see a still picture. Pick Off to stop it.

## Shader and font galleries

Theme Studio includes 24 GPU shader looks and 76 fonts: 37 free ones made by
other people, from cartoon and handwriting to horror and pixels, and 39 of
Nova's own. The free ones are under the SIL Open Font License or the Apache
License, listed in Resources/Presets/Fonts/Open/LICENSES.txt.
Choose a shader to apply its colors and effect to Nova. Appearance offers an
icon rail with dot-matrix labels inspired by retro sidebars. Select a font
in the gallery for Nova or for the Roblox mod profile. Press Add your own to put
your own font in the gallery, as a TTF, OTF or .zip. It stays on your computer.
Seven popular fonts from DaFont, like Starborn and Minecraftia, are in the gallery
too. They are free for personal use only, so they aren't part of Nova's download:
Nova gets them from DaFont by itself the first time it opens.
Nova's fonts cover basic
Latin characters and are available in the preset gallery too.

Those looks change the launcher window. To change how Roblox looks, open
Shaders and pick Deep Shadows, Everything Glass, Cinematic, Golden
Hour, Moonlight or Vivid. Nova records only the Roblox window and draws the look
on top of it while Roblox is in front. It needs macOS Screen Recording
permission. Nothing is saved or sent, and Roblox itself is not changed. You can
also switch looks in game from the HUD's Shaders tab.

Because these work on the finished picture, they can't add real light, real
shadows or real reflections. They stay off on the Roblox home page. In a game,
Nova finds menus and text by watching what stays still while the game moves, and
leaves those parts alone, so a look starts once you move or look around. It can
miss some, mostly big menus that open over the whole game. They use more battery, add a small delay and run at up to the display's refresh rate, capped at 120 frames a second.

Roblox Mods > Roblox background changes the flat color behind the games and
friends in the Roblox app to a color, a gradient or your own picture. It is drawn
the same way, on top of the window. Very bright choices are darkened so the text
stays readable. Very dark game pictures can let some of it show through.

To know whether a game or the home page is showing, Nova reads the newest Roblox
log in ~/Library/Logs/Roblox. From the same log it sees which game and server you
join, also when you start it from Roblox itself, and puts the game under Recent.
That list stays on your computer. Nova asks Roblox for the game's name.

For an experience you own, Game HUD
can export an optional Roblox Studio lighting script with eight looks. These
use Roblox ColorCorrection, Bloom and SunRays effects. Install the script in
ServerScriptService as described in the Studio kit. Existing lighting scripts
may override or conflict with the preset. Nova does not install shaders into
the Roblox client.

To regenerate the additional fonts, run Tools/generate-font-gallery.py with
Python 3 and fonttools. The generated TTF files are included.

## Daily Games

Daily Games includes a word scramble, riddle and number pattern. Challenges rotate at local midnight and work offline. Completing all three maintains a daily streak.

## AFK Circle

Open AFK Circle, request Accessibility permission, and enable Nova in
System Settings → Privacy & Security → Accessibility. After updating
from 3.1.1 or earlier, request it once more, even if the switch looks on. Later
updates keep it. Choose a speed and how long to walk, or Until turned off. Arm the walk, and switch to the Roblox game within 30 seconds.
The walk follows an eight-direction WASD loop and stops when Roblox loses
focus, the timer expires, or you use the menu bar stop control. Control–Option–X
also stops it when the global shortcut registers successfully. Your Mac stays
awake while the walk runs.

Keep chat and menus closed and the camera steady. Movement depends on the
experience's controls and obstacles. Roblox may ignore synthetic input or
disconnect idle players. Check the experience rules before using automation.
Nova does not bypass idle disconnections or change Roblox's game code.

## Persistent HUD

While Nova is running and Show HUD whenever Roblox is open is enabled, Nova
watches for the Roblox window. The overlay hides when you leave Roblox and
returns when a Roblox window is in front again. Nova must remain open.
The HUD is a separate macOS window, and fullscreen behavior can vary.

Game HUD settings let you show, hide and reorder tabs, choose the opening tab,
and apply Minimal, Explorer or All tabs profiles. Quick includes searchable
favorites and recent games, and the game you're in. Servers includes saved and recent server joins.
Tools includes a session clock, countdown, stopwatch and laps, plus HUD
appearance controls. Skies and Cursors have the same choices as Roblox Mods.
Notes stores a local checklist on this Mac. The AFK
and AI tabs expose their existing controls. Server bookmarks can expire.

On the Roblox home page, Nova also shows a HUD settings button under Me in the
side menu. It opens Nova. It is a small Nova window on top of Roblox, not part of
Roblox's own menu, and it hides when the Roblox window is small.

## Nova Home and Social

Home provides a separate Nova dashboard with game cards and accepted Nova
friends. Use Background to choose a color, gradient, image or looping muted
video behind the feed. These settings do not change Roblox's official app or
website.

Social is Nova Chat. In a game it is a round button next to the HUD. Press it, or Chat
in the HUD, to open the chat right there. Drag it by its top bar to move it. Game HUD
settings can hide the button or put it back. To join, type your Roblox
username or ID and Nova gives you a code. Put it in your Roblox bio, press Check,
and Nova makes your profile. You can take the code out again afterwards. There is
no password or invite.

New messages put a red number on Nova's icon, on the Social tab and on the chat
button in games, and show a notification while Nova is open. Nova looks for new
messages about every 30 seconds. Turn the notifications off in Settings.

Everyone starts in Global chat, where each message shows who wrote it. Click a name
to chat privately instead. New group makes a group from people you already chat with:
they get an invitation, old messages are not copied, and your private chats stay as
they are. You can also add friends and send game invites. An invite starts with the
server you're in. In a private or reserved server it starts with the game's page,
and when you aren't playing, with the game you played last.

Private chats and groups can have voice calls. They go through a relay, so players
never see each other's internet address. The Call button is hidden until the person
running the server adds a relay. Keep Social open to see a call come in, and stay on
that page while you talk. If you block someone, you stop seeing each other's messages,
and neither of you sees groups you were both in.

The code shows that you own the Roblox account. Roblox lets Nova read your bio
only while everyone can see it, so if the check can't find it, change who can see
your bio in Roblox's privacy settings. Codes last 30 minutes. Your chats belong to
a private key that Nova keeps in your Mac's Keychain, so they don't follow you to
another Mac. Signing out deletes your chat profile
and messages.

Everyone shares Nova's own free server, so there is nothing to set up. It has a
monthly limit. If that runs out, chat stops until the next month. To run your
own instead, open Social > Chat server > Setup guide, or see
Resources/Social/Supabase/SETUP.md. The person who runs a server can read its
messages and handles reports. The basic text filter permits mild profanity and blocks some
harmful content and contact details. A busy public server needs people watching
the reports, and its own safety and privacy review.

The older local service (core.mjs, server.mjs and manage.mjs) is no longer part
of the app.

test.sh includes the Social tests. The Supabase tests run the real database
migration and service code in an in-process Postgres. To include them, install
@electric-sql/pglite in any folder and point NOVA_PGLITE at it:

    NOVA_PGLITE=/path/to/folder ./test.sh

## Windows source

The Windows app is in Windows/Nova (C#, .NET 10, WebView2 and Direct3D 11). It
also builds on a Mac:

    dotnet publish Windows/Nova -c Release -o "out/Nova Launcher"
    dotnet run --project Windows/Tests

Windows/AppTests needs Windows. GitHub runs it, and the install command, after
every change (.github/workflows/windows.yml).
