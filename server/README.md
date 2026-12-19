# Doves server setup

This turns on **phone sign-in with a WhatsApp code** (SMS as backup) and moves
Doves off the matrix.org test server onto your own server.

You need three things:

| What | Where | Cost |
|---|---|---|
| A server (VPS): 2 CPU, 4 GB RAM, Ubuntu 24.04 | Hetzner, DigitalOcean, Contabo… | about $5–10 / month |
| A domain, e.g. `doves.chat` | Namecheap, Cloudflare, Porkbun… | about $10 / year |
| A Twilio account with Verify | twilio.com | a small fee per code sent |

---

## The easy way (about 20 minutes, all from your phone)

1. **Twilio:** do Part 1 below and note the three values (AC…, Auth Token, VA…).
2. **Domain:** buy one (Namecheap, Porkbun, Cloudflare…).
3. **Server:** create an Ubuntu 24.04 server (2 CPU / 4 GB) at Hetzner or DigitalOcean.
   Before you tap Create, find the **Cloud config** / **User data** box and paste
   everything from `cloud-init.yaml`, with your domain, the Twilio values and your
   own 6-digit test code filled in.
4. **DNS:** in your domain's settings, add an **A record** pointing to the server's IP address.
5. Wait about 10 minutes, then open `https://YOUR-DOMAIN/auth/health`. When it
   shows `"ok": true`, tell Claude your domain so it switches the app over.

The long way below does the same thing by hand.

---

## Part 1: Twilio (sends the WhatsApp and SMS codes)

1. Sign up at **twilio.com** and verify your email and phone.
2. In the Twilio Console, open **Verify → Services → Create new**.
   - Friendly name: **Doves**
   - Turn on the channels **WhatsApp** and **SMS**. Follow Twilio's on-screen
     steps for WhatsApp if it asks for any.
3. Write down three values. You'll put them in `.env` in Part 2:
   - **Account SID** (starts with `AC`) and **Auth Token**: on the Console home page.
   - **Service SID** (starts with `VA`): on your Doves Verify service page.
4. Add some credit (Billing). Look up the WhatsApp and SMS prices for Iraq on
   Twilio's Verify pricing page.
5. Under **Verify → Fraud Guard** and **Messaging → Geo permissions**, allow only
   the countries you need (Iraq, plus wherever your users' family lives). This
   stops people from running up your bill with SMS to expensive countries.

## Part 2: The server

1. Buy the server and the domain. In your domain's DNS settings, add an
   **A record**: name `@` (or e.g. `chat`), value = your server's IP address.
2. Log in to the server (Termius on Android works) and install Docker:

   ```bash
   curl -fsSL https://get.docker.com | sh
   ```

3. Get the Doves code and go into the server folder:

   ```bash
   git clone https://github.com/asereroy-byte/Doves-app.git
   cd Doves-app/server
   cp .env.example .env
   ```

4. Make random secrets (run this 3 times, and copy each result):

   ```bash
   openssl rand -hex 32
   ```

5. Edit `.env` (`nano .env`): fill in your domain, the three random secrets
   (POSTGRES_PASSWORD, JWT_SECRET, PHONE_HASH_SECRET), and the three Twilio values.
   Press Ctrl+O, Enter, Ctrl+X to save.

6. Create the chat server's settings (put your domain in place of `chat.example.com`):

   ```bash
   docker compose run --rm -e SYNAPSE_SERVER_NAME=chat.example.com \
     -e SYNAPSE_REPORT_STATS=no synapse generate
   ```

7. Open `synapse-data/homeserver.yaml` (`nano synapse-data/homeserver.yaml`):
   - Delete its `database:` section.
   - Paste in everything from `homeserver-additions.yaml`.
   - Put your POSTGRES_PASSWORD and JWT_SECRET (the same values as in `.env`)
     where it says `SAME_AS_…`.

8. Start everything:

   ```bash
   docker compose up -d --build
   ```

9. Check it works. Open these in your phone's browser:
   - `https://YOUR-DOMAIN/_matrix/client/versions` should show some JSON text.
   - `https://YOUR-DOMAIN/auth/health` should show `"twilio": true`.

## Part 3: Point the app at your server

Tell Claude your domain, and it will change `defaultHomeserver` in
`lib/config.dart` to `https://YOUR-DOMAIN`. The next build then uses phone
sign-in on your server.

To test before Twilio is ready, use the test number in `.env`
(`TEST_NUMBERS=+9647000000001:246810`). In the app, enter `7000000001` with
`+964` and the code `246810`.

---

## How phone sign-in works

1. The app sends the phone number to `/auth/phone/start`. The sign-in service
   (`auth/app.py`) asks Twilio Verify to send a code by WhatsApp or SMS.
2. The app sends the code to `/auth/phone/check`. If Twilio says it's right, the
   service gives the app a token that lasts 2 minutes.
3. The app logs in to Synapse with that token (`org.matrix.login.jwt`). Synapse
   creates the account the first time.

Privacy: phone numbers are never used as usernames. Each number gets a random
username, and the service stores only a keyed hash of the number.

Limits against abuse: 1 code per number every 30 seconds, 5 per hour,
8 code tries per 10 minutes, and 20 requests per hour from one internet address.

## Before launch

- Remove TEST_NUMBERS from `.env`, or keep only one for Google Play reviewers.
- Set up daily backups of `postgres-data`, `synapse-data` and `auth-data`.
  `auth-data` links phone numbers to accounts: without it, people get new,
  empty accounts.
- Get the licences required in Iraq and the Kurdistan Region before going public.
