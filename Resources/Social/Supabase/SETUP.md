# Run Nova Social on Supabase

One person does this once. Friends only need Nova and the invite you send them.

## 1. Put the service online

1. Create a free project at https://database.new and keep its database password.
2. In Nova, open Social > Service settings and press **Copy setup files**.
3. Open Terminal, type `cd ` (with the space), drag the copied Supabase folder in and press Return.
4. Run these one at a time. The project ref is the 20 letters in your project's address.

```bash
npx supabase login
npx supabase link --project-ref YOUR_PROJECT_REF
npx supabase db push
npx supabase functions deploy nova-social --use-api
```

You need Node.js for `npx`.

## 2. Make yourself the owner

In Supabase, open SQL Editor and run this with your own details. Your Roblox ID is the
number in your Roblox profile's address.

```sql
select nova_private.make_owner('YOUR_ROBLOX_ID', 'YOUR_ROBLOX_USERNAME');
```

It shows your own invite code once. Run it again if you lose it.

## 3. Connect Nova

1. In Supabase, open Settings > API Keys and copy the **publishable** key. Never put the
   secret key in Nova or send it to anyone.
2. In Nova, enter the project URL (`https://YOUR_PROJECT_REF.supabase.co`) and that key, then save.
3. Enter your Roblox username and your code.

## 4. Invite friends

In Social, press **Manage members**, type a friend's Roblox username and press **Create invite**.
Copy it and send it to them privately. In their Nova they open Social > Service settings,
paste it and press **Join**, then **Link account**.

An invite works once and expires after 7 days. A new invite replaces the old one. Someone who
gets hold of an unused invite can join as that friend, so only send it to them. Nova trusts you
about who each person is. It doesn't check with Roblox.

## Looking after it

You can read every message in your Supabase project, and so can anyone else you give access to it.
Tell your friends that. The word filter is basic and misses things, so read reports:

```sql
select * from nova_private.reports order by created desc;
```

Free Supabase projects pause when nobody uses them for a while. Resume them from the dashboard.
This is meant for a small group you know. It isn't ready for public sign-ups.

## Voice calls (optional)

Calls need a TURN relay, which Supabase doesn't include. Set its details, then allow each person:

```bash
npx supabase secrets set TURN_URLS=turns:relay.example:5349 TURN_SHARED_SECRET=YOUR_RELAY_SECRET
```

```sql
update nova_private.approved set voice = true where id = 'ROBLOX_ID';
```
