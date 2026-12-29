# Nova Social setup

Nova Social is a private, operator-managed service. It is separate from Roblox
chat. Nova cannot change the official Roblox home page or game UI. The Social
tab in Nova's floating HUD opens this service inside Nova's window.

## Local setup

1. Install Node.js 22.13 or later. Node 24 is recommended.
2. In Roblox Creator Dashboard, register an OAuth 2.0 app. Request only
   openid and profile. Set the redirect URL to
   http://localhost:8787/oauth/callback for a local test. Follow Roblox's
   review requirements before distributing the app.
3. In Nova > Social > Service settings, choose Open setup folder. Edit
   service.env with the app's client ID and secret. Keep this file private.
   Do not put credentials in screenshots, source control or chat.
4. Approve your own Roblox numeric user ID and any trusted testers. In Terminal,
   use the manage.mjs command below, substituting the actual IDs.
5. Choose Start local service, then Reload in Social. Link your account through
   the system browser and enter the confirmation code shown there in Nova.

The service files are in:
  /Applications/Nova Launcher.app/Contents/Resources/Social

Example commands, with the directory path quoted:
  cd "/Applications/Nova Launcher.app/Contents/Resources/Social"
  node manage.mjs approve ROBLOX_USER_ID
  node manage.mjs approve ROBLOX_USER_ID --voice
  node manage.mjs list
  node manage.mjs remove ROBLOX_USER_ID
  node manage.mjs reports

These commands use ~/.nova-social/social.sqlite by default. If NOVA_DB is set,
load the same environment file for commands, for example:
  node --env-file="$HOME/.nova-social/service.env" manage.mjs list

The local server is reachable only on this Mac. Other users need a shared
hosted service. Each person must have an approved Roblox ID and link it using
Roblox OAuth. The service does not request Roblox passwords or cookies.

## Hosting

Run server.mjs with Node 22.13+ on a private host behind an HTTPS reverse
proxy. Set NOVA_PUBLIC_URL to the exact HTTPS origin, PORT to an internal port,
and HOST to 127.0.0.1 when the proxy runs on the same machine. Register
NOVA_PUBLIC_URL/oauth/callback with Roblox. Use a persistent, private NOVA_DB
path, backups, TLS, and a secrets manager. Never publish the client secret.
Set TRUST_LOOPBACK_PROXY=1 only when a trusted local proxy overwrites the
forwarded client address. Otherwise rate limits use the socket address.

The operator approves accounts and handles reports. Access is private by
default. Establish age-appropriate eligibility, consent and moderation before
inviting anyone. Roblox identity scopes here do not establish age. This is a
private pilot, not a public safety or moderation service. Public rollout needs
independent security and child-safety review, moderation staffing, privacy
policy, retention/deletion procedures and applicable legal review.

## Voice

Voice is disabled unless both users are approved with --voice and a TURN
relay is configured. The users must be accepted Nova friends. Each person
explicitly accepts the call and grants microphone permission. The service
uses relay-only WebRTC with short-lived TURN credentials. It does not record
audio. Configure TURN_URLS with comma-separated TURN or TURNS URLs and
TURN_SHARED_SECRET with the same secret as your coturn use-auth-secret relay.
Use TLS and restrict relay network access and quotas. The relay and hosting
operator can observe connection metadata. Calls require a working relay and
WebRTC support. Keep the Social tab open during the call.

## Social behavior and limits

Friend requests and group invitations require acceptance. Direct game invites
can be sent to an approved account without a friendship. The recipient can
dismiss them. Roblox still controls game and private-server access.
Blocking prevents further contact. Reports go to the service operator.

The server permits ordinary mild profanity and blocks some harmful content,
links and contact details. This simple filter can miss harmful messages.
Review reports and supervise the private service. Do not treat the filter
as a substitute for moderation. Messages and reports are stored in the
service database. Establish a retention and deletion policy before use.
