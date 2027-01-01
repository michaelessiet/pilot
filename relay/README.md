# The tunnel's end

Pilot serves the phone page from your Mac. For a phone to reach it from outside your network, Pilot opens a tunnel: it
dials out to this small program on Cloudflare and keeps the connection open. The phone talks to the program, and the
program passes everything on. It keeps nothing, there is nothing to sign up for in it, and it can't read what is said
([docs/phone.md](../docs/phone.md) has what it sees and what its owner could do).

It is one file, [`relay.js`](relay.js): a [Worker](https://developers.cloudflare.com/workers/) with a
[Durable Object](https://developers.cloudflare.com/durable-objects/) for each Mac.

## Put it on your Cloudflare account

For your own Mac, on the free plan, at a free `workers.dev` address. It needs [Node](https://nodejs.org) on the computer you
do this from, once. The commands get Cloudflare's own tool, Wrangler.

1. Make a [Cloudflare account](https://dash.cloudflare.com/sign-up) if you have none, and turn on **two-factor sign-in** for
   it. Whoever gets into the account could change the page your phone opens.
2. In this folder:

   ```sh
   npx wrangler@4 login
   npx wrangler@4 deploy
   ```

   The first time it asks for a `workers.dev` name for your account. It is part of the address from now on, so pick one to
   keep. The address it prints looks like `https://pilot.you.workers.dev`.
3. In Pilot, **Settings › Phone**: switch it on, choose **Pilot's tunnel**, give it that address, and copy **This Mac's
   code**.
4. Tell the tunnel to let that Mac in, and nobody else's. It asks for the code:

   ```sh
   npx wrangler@4 secret put MACS
   ```

Within half a minute Pilot says *Ready at…*. Press **Add a Phone**.

At a `workers.dev` address it takes one Mac, the first in `MACS`. `npx wrangler@4 delete` takes all of it away again.

## Update it

When `relay.js` changes, in this folder:

```sh
npx wrangler@4 deploy
```

The address, the code in `MACS` and the phones you added stay as they are. Pilot and Pilot Code connect again by themselves.
Pilot Code on a phone needs the one of January 2027 or later: it has a place of its own there, under `/code/`, beside
Pilot's and with the same name.

## What it costs

Cloudflare counts requests, not how much is sent. Twenty messages through the tunnel count as one request, and watching the
screen at 60 frames a second takes about 430,000 messages an hour; chatting takes next to none.

| Plan | What passes | Price (December 2026) |
| --- | --- | --- |
| Workers Free | 100,000 requests a day: about 4½ hours of watching a screen | $0 |
| Workers Paid | 1 million a month in the price: about 46 hours of watching. After that about 1 cent for each hour or less | from $5 a month |

These are from Cloudflare's pages for [Workers](https://developers.cloudflare.com/workers/platform/pricing/) and
[Durable Objects](https://developers.cloudflare.com/durable-objects/platform/pricing/); look there before you count on them.
`MESSAGES_A_MAC` and `MESSAGES_A_DAY` in [`wrangler.toml`](wrangler.toml) stop the tunnel for the day (UTC) before it
goes past what you allow. As they are, it stays inside the free plan.

## For everyone who uses Pilot

An address for each Mac takes a domain on Cloudflare. Settle on it before anyone adds a phone: at another address each
phone has to be added again, because its passkey and keys belong to the address.

1. Add the domain to the account. Use the domain itself, not a name under one: the free certificate covers
   `name.example.com` and not `name.pilot.example.com`.
2. In its DNS, add an `AAAA` record named `*` with the address `100::`, proxied.
3. In `wrangler.toml` set `DOMAIN` and `OPEN = "yes"`, take the `#` away from the route, raise the two limits to what you
   are ready to pay for, and deploy.
4. Leave off everything on the domain that changes pages (Rocket Loader, Email Address Obfuscation, Web Analytics): Pilot
   notices a changed page and closes the way.
5. Set `TUNNEL` in [`pilot/setup.uni`](../pilot/setup.uni) to `https://*.example.com`. That Pilot uses it by itself, and its
   users have nothing to set.

With `OPEN` any Mac may connect, but a stranger's can show only the page of a Pilot in [`pages.json`](pages.json), can't
redirect, and can take no other Mac's name. So before a Pilot with a changed page goes out, run `python3 relay/pages.py` and
deploy.

## Try it on this computer

```sh
npx wrangler@4 dev --port 8787 --var MACS:<code>
scripts/uni run tests/page_server.uni /tmp/page 8799 tunnel http://localhost:8787     # prints its code as "name"
```

[`test.mjs`](test.mjs) tries to get in where it shouldn't, and the rest. It says how to run it.
