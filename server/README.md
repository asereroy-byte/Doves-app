# Server setup (Synapse)

You need a Linux server (a VPS with 2 CPU / 4 GB RAM is enough to start),
a domain name such as `chat.example.com`, and Docker installed.

1. Copy this `server` folder to the server.
2. Generate the Synapse config:

   ```bash
   docker compose run --rm \
     -e SYNAPSE_SERVER_NAME=chat.example.com \
     -e SYNAPSE_REPORT_STATS=no \
     synapse generate
   ```

3. Open `synapse-data/homeserver.yaml` and paste in the settings from
   `homeserver-additions.yaml`. Change the database password in both files.
4. Start everything:

   ```bash
   docker compose up -d
   ```

5. Put HTTPS in front of port 8008. With Caddy, the whole config is:

   ```
   chat.example.com {
       reverse_proxy 127.0.0.1:8008
   }
   ```

6. Check it works: open `https://chat.example.com/_matrix/client/versions`
   in a browser. You should see some JSON text.
7. Put `https://chat.example.com` in `lib/config.dart` in the app.

## Before launch

- Turn off `enable_registration_without_verification` and add phone (SMS)
  verification.
- Set up daily backups of `postgres-data` and `synapse-data/media_store`.
- Get the licences required in Iraq / the Kurdistan Region before going public.
