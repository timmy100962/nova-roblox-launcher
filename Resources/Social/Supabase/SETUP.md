# Run Nova Social on Supabase

One person does this once. Everyone else only needs Nova.

## 1. Put the service online

1. Create a free project at https://database.new and keep its database password.
2. In Nova, open Social > Chat server and press **Copy setup files**.
3. Open Terminal, type `cd ` (with the space), drag the copied Supabase folder in and press Return.
4. Run these one at a time. The project ref is the 20 letters in your project's address.

```bash
npx supabase login
npx supabase link --project-ref YOUR_PROJECT_REF
npx supabase db push
npx supabase functions deploy nova-social --use-api
```

You need Node.js for `npx`.

Nova checks who someone is with a code in their Roblox bio. Roblox only shows bios to services with
a free Roblox key:

1. Open https://create.roblox.com/dashboard/credentials?prefill=1&scope=user.social%3A%3Aread and
   sign in. Name the key, leave the other settings alone, press **Create** and copy the key.
2. In Supabase, open Edge Functions > Secrets. Add `ROBLOX_API_KEY` and paste the key as its value.
   Never put it in Nova or send it to anyone.

Roblox switches a key off after 60 days without use. If joining says "Roblox lookup is unavailable",
turn the key off and on again on the same Roblox page.

If your server was online before Nova 3.5, press **Copy setup files** again and repeat these in the
new folder. Everyone who joined before 3.5 is signed out and their messages are deleted, because
nobody checked their names.

## 2. Connect Nova

1. In Supabase, open Settings > API Keys and copy the **publishable** key. Never put the
   secret key in Nova or send it to anyone.
2. In Nova, open Social > Chat server, enter the project URL (`https://YOUR_PROJECT_REF.supabase.co`)
   and that key, then save. Friends enter the same two things.
3. Type your Roblox username or ID, put the code in your Roblox bio and press **Check**.

Anyone with the URL and publishable key can join. Nova already comes with its own server. To build a Nova that uses yours, put both
in `SocialService.builtIn` in `Sources/SocialURL.swift` and build Nova.

## Looking after it

You can read every message in your Supabase project, and so can anyone else you give access to it.
Tell your friends that.
Global chat messages are deleted after a week. The word filter is basic and misses things, so read reports:

```sql
select created, reason, evidence, target from nova_private.reports order by created desc;
```

Each report keeps the person's name and their last 20 messages to whoever reported them. To remove
someone and everything they wrote, use the `target` number from the report:

```sql
delete from nova_private.sessions where uid = 'TARGET_NUMBER';
```

A removed person can join again, because Nova has no ban list.

Free Supabase projects pause when nobody uses them for a while. Resume them from the dashboard.
The free plan also has a monthly limit on requests. When it runs out, chat stops until the next month.
If you open it to everyone, someone has to keep reading the reports.

## Voice calls (optional)

Calls always go through a TURN relay, so players never see each other's internet address. Supabase
doesn't include one, and the Call button stays hidden until you add one. Any TURN service works.
In Supabase, open Edge Functions > Secrets and add:

- `TURN_URLS`: the relay's address, for example `turn:relay.example:3478`. Separate several with commas.
- Either `TURN_USERNAME` and `TURN_PASSWORD`, or `TURN_SHARED_SECRET` if your relay supports it.

A username and password are given to everyone who joins a call, so use ones made only for this and
change them if someone else uses up your relay. With a shared secret, Nova makes a new password for
each person that stops working after four hours.
