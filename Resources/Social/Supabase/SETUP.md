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

If your server was online before Nova 3.4, press **Copy setup files** again and repeat these in the
new folder. Invites and Sign in with Roblox are gone. Members and messages stay.

## 2. Connect Nova

1. In Supabase, open Settings > API Keys and copy the **publishable** key. Never put the
   secret key in Nova or send it to anyone.
2. In Nova, open Social > Chat server, enter the project URL (`https://YOUR_PROJECT_REF.supabase.co`)
   and that key, then save. Friends enter the same two things.
3. Type your Roblox username or ID.

Anyone with the URL and publishable key can join. Nova already comes with its own server. To build a Nova that uses yours, put both
in `SocialService.builtIn` in `Sources/SocialURL.swift` and build Nova.

## Looking after it

You can read every message in your Supabase project, and so can anyone else you give access to it.
Tell your friends that. The word filter is basic and misses things, so read reports:

```sql
select created, reason, evidence, target from nova_private.reports order by created desc;
```

Each report keeps the person's name and their last 20 messages to whoever reported them. To remove
someone and everything they wrote, use the `target` number from the report:

```sql
delete from nova_private.sessions where uid = 'TARGET_NUMBER';
```

Nobody's name is checked, so a removed person can join again with another name.

Free Supabase projects pause when nobody uses them for a while. Resume them from the dashboard.
The free plan also has a monthly limit on requests. When it runs out, chat stops until the next month.
If you open it to everyone, someone has to keep reading the reports.

## Voice calls (optional)

Calls need a TURN relay, which Supabase doesn't include. Set its details, then allow each person:

```bash
npx supabase secrets set TURN_URLS=turns:relay.example:5349 TURN_SHARED_SECRET=YOUR_RELAY_SECRET
```

```sql
update nova_private.approved set voice = true where id = (select id from nova_private.users where username = 'ROBLOX_USERNAME' order by seen desc limit 1);
```
