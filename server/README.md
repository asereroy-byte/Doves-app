# Doves server setup

This turns on **phone sign-in with a WhatsApp or SMS code** (through OTPIQ, an Iraqi service), and moves
Doves off the matrix.org test server onto your own server.

You need three things:

| What | Where | Cost |
|---|---|---|
| A server (VPS): 2 CPU, 4 GB RAM, Ubuntu 24.04 | Hetzner, DigitalOcean, Contabo… | about $5–10 / month |
| A domain, e.g. `doves.chat` | Namecheap, Cloudflare, Porkbun… | about $10 / year |
| An OTPIQ account with credit | app.otpiq.com | about 80 IQD per SMS |

---

## The easy way (about 20 minutes, all from your phone)

1. **OTPIQ:** do Part 1 below and copy your API key.
2. **Domain:** buy one (Namecheap, Porkbun, Cloudflare…).
3. **Server:** create an Ubuntu 24.04 server (2 CPU / 4 GB) at Hetzner or DigitalOcean.
   Before you tap Create, find the **Cloud config** / **User data** box and paste
   everything from `cloud-init.yaml`, with your domain, your OTPIQ API key and your
   own 6-digit test code filled in.
4. **DNS:** in your domain's settings, add an **A record** pointing to the server's IP address.
5. Wait about 10 minutes, then open `https://YOUR-DOMAIN/auth/health`. When it
   shows `"ok": true`, tell Claude your domain so it switches the app over.

The long way below does the same thing by hand.

---

## Part 1: OTPIQ (sends the WhatsApp and SMS codes)

1. Sign up at **app.otpiq.com** and create a project named **Doves**.
2. Add credit (see their payment options).
3. Create an **API key** and copy it. Keep it secret, like a password: it goes only into
   the server box (`OTPIQ_API_KEY`), never into chats or the app.
4. Optional: ask OTPIQ for a **sender ID** named `Doves`, so SMS show "Doves" as the sender.
   When it's approved, put it in `.env` as `OTPIQ_SENDER_ID=Doves`.

Codes go by **WhatsApp first and fall back to SMS** automatically. The app's
"Send code by SMS" link sends SMS only.

## Part 1c (optional, not available from Iraq): Firebase SMS

1. Open **console.firebase.google.com** and sign in with your Google account.
2. **Create a project** named **Doves**. You can turn Google Analytics off.
3. **Add an Android app** (the Android icon):
   - Package name: **app.doves.doves**
   - App nickname: Doves
   - SHA-1: `AD:AF:DB:2C:03:F9:37:A4:4D:B4:8D:08:E3:6B:02:25:D2:F1:CC:03`
   - Tap Register. Skip the download and the next steps.
4. Open **Project settings → Your apps → Doves** and tap **Add fingerprint**. Add the SHA-256:
   `F2:04:19:5F:BE:DE:0A:1E:E1:F0:C1:77:D6:EA:B1:A6:71:17:9F:CE:EB:FA:7C:DE:40:0A:13:F7:DB:15:95:1C`
   (Both fingerprints belong to the Doves signing key. They let only your app ask for codes.)
5. **Authentication → Get started → Sign-in method → Phone → Enable → Save.**
6. **Upgrade to the Blaze plan** (bottom left). It needs a card. Firebase requires it for SMS.
   Set a **budget alert**, e.g. $10, in Google Cloud Billing so you're warned early.
7. **Authentication → Settings → SMS region policy → Allow** only **Iraq** (and any other
   countries you need). This blocks SMS fraud to expensive countries.
8. Send Claude these 4 values from **Project settings → General → Your apps → Doves**
   (they're not secret, every app that uses Firebase contains them):
   **Web API key** (on the General tab, called "API key" or "Web API Key"),
   **App ID** (starts with `1:`), **Project number** (Sender ID), and **Project ID**.
9. Optional for testing without paying per SMS: **Authentication → Sign-in method → Phone →
   Phone numbers for testing**, add e.g. `+964 750 000 0000` with code `123456`.

## Part 1b (optional, later): WhatsApp codes through Meta

You need a Facebook account. A phone number that is **not** already on WhatsApp
(a new SIM works) becomes the number Doves sends codes from.

1. Go to **developers.facebook.com**, log in with Facebook, and tap
   **My Apps → Create app**. Choose **Business** (or "Other → Business"), name it
   **Doves**, and connect or create a **Business portfolio**.
2. In the app, add the **WhatsApp** product. Under **WhatsApp → API Setup**, Meta
   gives you a free **test number** straight away. Add your own WhatsApp number as
   a recipient there, so you can test right away.
3. **Make the code message.** Open **WhatsApp Manager → Message templates →
   Create template**:
   - Category: **Authentication**
   - Name: **doves_code**
   - Language: **English (US)**
   - Code delivery: **Copy code**
   - Turn on the security warning and set the code to expire in **10 minutes**.
   Submit it. Authentication templates are usually approved within minutes.
4. **Get a permanent token.** In **Business settings → Users → System users**, add a
   system user (Admin). Tap **Add assets**, choose your Doves app (full control),
   then **Generate token** with the permissions **whatsapp_business_messaging** and
   **whatsapp_business_management**, set to never expire. Copy the token.
   (The token on the API Setup page only lasts 24 hours.)
5. Write down two values for Part 2:
   - **Phone number ID**: on **WhatsApp → API Setup**, under your number.
   - **The token** from step 4. Keep it secret, like a password.
6. **Before launch:** under **WhatsApp → API Setup → Add phone number**, add your
   real sending number, verify your business in **Business settings → Security
   Center**, and add a payment method in WhatsApp Manager. Until then, the test
   number only sends to the few numbers you added in step 2.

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
   (POSTGRES_PASSWORD, JWT_SECRET, PHONE_HASH_SECRET) and your OTPIQ_API_KEY.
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
   - `https://YOUR-DOMAIN/auth/health` should show `"otpiq": true`.

## Part 3: Point the app at your server

Tell Claude your domain, and it will change `defaultHomeserver` in
`lib/config.dart` to `https://YOUR-DOMAIN`. The next build then uses phone
sign-in on your server.

To test before WhatsApp is ready, use the test number in `.env`
(`TEST_NUMBERS=+9647000000001:246810`). In the app, enter `7000000001` with
`+964` and the code `246810`.

---

## How phone sign-in works

1. The app sends the phone number to `/auth/phone/start`. The sign-in service
   (`auth/app.py`) makes a 6-digit code and sends it with your WhatsApp
   template. The code expires after 10 minutes or 5 wrong tries.
2. The app sends the code to `/auth/phone/check`. If it's right, the service
   gives the app a token that lasts 2 minutes.
3. The app logs in to Synapse with that token (`org.matrix.login.jwt`). Synapse
   creates the account the first time.

Privacy: phone numbers are never used as usernames. Each number gets a random
username, and the service stores only keyed hashes of numbers and codes.

SMS: not connected yet. When you pick an Iraqi SMS provider, its code goes in
`send_sms()` in `auth/app.py`. Until then, the app's SMS link says to use WhatsApp.

Limits against abuse: 1 code per number every 30 seconds, 5 per hour,
8 code tries per 10 minutes, and 20 requests per hour from one internet address.

## Before launch

- Remove TEST_NUMBERS from `.env`, or keep only one for Google Play reviewers.
- Set up daily backups of `postgres-data`, `synapse-data` and `auth-data`.
  `auth-data` links phone numbers to accounts: without it, people get new,
  empty accounts.
- Get the licences required in Iraq and the Kurdistan Region before going public.
