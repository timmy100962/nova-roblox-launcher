# Nova Launcher 3.2

Nova is a native macOS Roblox launcher and workspace. This build targets Apple Silicon and macOS 14 or later. macOS 26 uses native Liquid Glass surfaces, with a material fallback on earlier versions.

Nova is an independent project. Roblox Corporation does not make, approve or support it. It is not related to the Android app called Nova Launcher.

## Install

Paste this into Terminal. Run it again to update. Your Nova settings are kept.

```bash
curl -fsSL https://raw.githubusercontent.com/timmy100962/nova-roblox-launcher/main/install.sh | sh
```

You need a Mac with Apple silicon (M1 or newer) and macOS 14 or later. You can read [install.sh](install.sh) first. It downloads the latest release, checks it and puts Nova in Applications.

Nova is not notarized by Apple. If you download the ZIP in a browser instead, macOS blocks it the first time. To allow it, open System Settings > Privacy & Security and choose Open Anyway.

To uninstall, delete Nova Launcher from Applications. Its settings are in ~/Library/Application Support/NovaLauncher.

## Get started

1. Install the official Roblox app in Applications.
2. Open Nova and add a game in Library with the + button.
3. Open Appearance to preview sidebar or top navigation, cards or lists, compact spacing, and a color, gradient, image or looping muted video. Apply saves the layout to Nova.
4. Theme Studio and Cursor Lab style Nova's colors, fonts, shaders and pointer effects.
5. In Roblox Mods, select a preset or choose a TTF/OTF font, PNG cursor or OGG sound. Brick Clatter targets the legacy death sound. Build a modded copy, quit any running Roblox, and launch the copy from Nova.
6. Servers lists public servers by place ID. Quick join remembers games launched through Nova and the last public server selected in Nova. Servers may fill or close.

## Region lookup

Roblox's public server list does not include locations. Optional region searches contact the third-party RoValra service after you enable it. The service receives the place ID, requested location and your network address. Nova does not upload server contributions or send Roblox credentials. The service may deny access or have incomplete or stale data. Region searches can fail even when public servers are available. Disable lookup at any time in Servers.

## Roblox assets and limitations

Nova builds a separate, locally signed Roblox copy under Application Support. It leaves the original Roblox installation intact. It only builds from a verified ad-hoc-signed Roblox installation and refuses developer-signed builds. Roblox updates can change asset paths or prevent a copy from working. Nova does not modify game code. Games may supply their own fonts, cursors and sounds, so some changes will not appear in every game. Launcher shaders and backgrounds apply to Nova's window.

Optional graphics flags affect all Roblox launches on this Mac. Nova asks before applying them and backs up the previous settings. Restore refuses to overwrite changes made by another app. Roblox may ignore unsupported flags.

## Assets and guide

The Guide page includes a walkthrough and links to Google Fonts, OpenGameArt, Kenney and Freesound. Check each asset's license and attribution requirements. Nova's bundled fonts, cursor art, textures and sound effects are original. The font presets cover basic Latin characters.

## Build and test

Install Apple's Xcode Command Line Tools, then run:

    ./build.sh
    ./test.sh

The build signs Nova with the release key if it is on this Mac, or ad hoc if not. The app is not notarized by Apple. Tests cover saved settings, input validation, bundled assets, mod packs and graphics flag backup and restore.

Settings, imported files and managed Roblox copies live in ~/Library/Application Support/NovaLauncher. Thumbnails are fetched from Roblox when enabled. Nova never requests your Roblox password. Background images and videos are copied to Nova's settings folder. Videos are limited to 150 MB and images to 20 MB.

Command–1 through Command–9 switch sections. Command–F searches the library.

## Game HUD and Studio kit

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

## Shader and font galleries

Theme Studio includes 24 GPU shader looks and 39 original display fonts.
Choose a shader to apply its colors and effect to Nova. Appearance offers an
icon rail with dot-matrix labels inspired by retro sidebars. Select a font
in the gallery for Nova or for the Roblox mod profile. The fonts cover basic
Latin characters and are available in the preset gallery too.

Nova shaders affect the launcher window. For an experience you own, Game HUD
can export an optional Roblox Studio lighting script with eight looks. These
use Roblox ColorCorrection, Bloom and SunRays effects. Install the script in
ServerScriptService as described in the Studio kit. Existing lighting scripts
may override or conflict with the preset. Arbitrary shaders cannot be installed
into the Roblox client by Nova.

To regenerate the additional fonts, run Tools/generate-font-gallery.py with
Python 3 and fonttools. The generated TTF files are included.

## Daily Games

Daily Games includes a word scramble, riddle and number pattern. Challenges rotate at local midnight and work offline. Completing all three maintains a daily streak.

## AFK Circle

Open AFK Circle, request Accessibility permission, and enable Nova in
System Settings → Privacy & Security → Accessibility. After updating
from 3.1.1 or earlier, request it once more, even if the switch looks on. Later
updates keep it. Choose a speed and duration, arm the walk, and switch to the Roblox game within 30 seconds.
The walk follows an eight-direction WASD loop and stops when Roblox loses
focus, the timer expires, or you use the menu bar stop control. Control–Option–X
also stops it when the global shortcut registers successfully.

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
favorites and recent games. Servers includes saved and recent server joins.
Tools includes a session clock, countdown, stopwatch and laps, plus HUD
appearance controls. Notes stores a local checklist on this Mac. The AFK
and AI tabs expose their existing controls. Server bookmarks can expire.

## Nova Home and Social

Home provides a separate Nova dashboard with game cards and accepted Nova
friends. Use Background to choose a color, gradient, image or looping muted
video behind the feed. These settings do not change Roblox's official app or
website.

Social is a private chat for people you invite, embedded in Nova and available
from the HUD's Social tab. One person runs the service on their own Supabase
project and invites friends by Roblox username. Each friend pastes a one-time
invite into Nova. Members can request friendships, open DMs, invite friends to
groups, send game invites and make opt-in voice calls with accepted friends
when a TURN relay is configured. A game invite can be sent without a
friendship, and the recipient chooses whether to open it. Roblox controls
access to private servers.

The owner can also turn on Sign in with Roblox, so Roblox confirms who each
invited person is. They log in on Roblox's own page, and Nova never sees a
password or cookie. The owner has to register an app with Roblox first. Without
it, Nova does not check that a person owns the account. The owner vouches for it
by choosing who gets each invite.

Open Social > Service settings > Setup guide to run the service, or see
Resources/Social/Supabase/SETUP.md. The service owner can read messages and
handles reports. The basic text filter permits mild profanity and blocks some
harmful content and contact details. Public use needs independent safety,
privacy and security review and staffed moderation.

The older local service, which uses a registered Roblox OAuth application and
Node.js 22.13+, is still available under Local / existing service. See
Resources/Social/SETUP.md.

test.sh includes the Social tests. The Supabase tests run the real database
migration and service code in an in-process Postgres. To include them, install
@electric-sql/pglite in any folder and point NOVA_PGLITE at it:

    NOVA_PGLITE=/path/to/folder ./test.sh
