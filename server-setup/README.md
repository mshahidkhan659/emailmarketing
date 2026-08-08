# Server setup — app.emailcampaign.ai (Hetzner)

A step-by-step guide to secure and prepare the new Hetzner server
(`ubuntu-8gb-ash-2`, IP `178.156.219.106`) for hosting the email marketing app.

> **Do this first — change the root password.**
> The password Hetzner emailed you has been sent over email and shared in
> screenshots, so treat it as exposed. Hetzner forces a password change on your
> very first login — pick a long, unique password and store it in a password
> manager. After step 3 below, password logins are disabled entirely and only
> your SSH key works, which is the goal.

## 1. Create an SSH key on your computer (one time)

Open a terminal (macOS: Terminal, Windows 10/11: PowerShell) and run:

```
ssh-keygen -t ed25519
```

Press Enter to accept the defaults. Then print your **public** key:

```
cat ~/.ssh/id_ed25519.pub
```

Copy that whole line (starts with `ssh-ed25519 ...`) — you'll paste it in step 3.

## 2. First login

```
ssh root@178.156.219.106
```

Enter the password from the Hetzner email. You'll be forced to change it —
do it, and save the new one in a password manager.

## 3. Run the setup script

On the server, create the file:

```
nano setup.sh
```

Paste the full contents of [`setup.sh`](./setup.sh) (open it on GitHub, select
all, copy), then save with `Ctrl+O`, Enter, `Ctrl+X`. Now run it, substituting
your real public key from step 1:

```
SSH_PUBKEY="ssh-ed25519 AAAA...your key... you@laptop" bash setup.sh
```

This takes a few minutes and sets up:

- system updates + automatic security patches
- a `deploy` admin user (sudo + docker) with your SSH key
- SSH locked to key-only (no more passwords), brute-force protection (fail2ban)
- firewall: only SSH, HTTP (80), HTTPS (443) open
- 2G swap and Docker (the app will run in containers)

**Verify before closing your session:** open a *second* terminal and confirm
`ssh deploy@178.156.219.106` logs in without a password prompt.

## 4. Point your domain at the server

At your DNS provider for `emailcampaign.ai`, add:

| Type | Name | Value |
|------|------|-------|
| A    | app  | `178.156.219.106` |

(Optional IPv6: `AAAA` record for `app` → `2a01:4ff:f0:7019::1`.)

## 5. Before sending any campaigns — deliverability essentials

- **Hetzner blocks outgoing mail ports (25/465) on new Cloud accounts.** Either
  open a support request in the Hetzner console to unblock them (usually granted
  after your first paid invoice), or — recommended — send through an SMTP relay
  (Amazon SES, Postmark, Brevo, Mailgun) on port 587, which works immediately
  and protects your IP reputation.
- Set **reverse DNS (PTR)** for `178.156.219.106` to `app.emailcampaign.ai` in
  the Hetzner console (server → Networking → edit rDNS).
- Set up **SPF, DKIM, and DMARC** DNS records for your sending domain before
  the first campaign, or mail will land in spam.

## 6. Optional: let Claude manage this server remotely

Claude Code cloud sessions can only make HTTPS requests — SSH is never
possible from them, no matter the settings. What *does* work is the Hetzner
Cloud API plus your app's own URL. To enable that, in your Claude Code
environment settings on claude.ai:

1. **Network access:** allow `api.hetzner.cloud`, `app.emailcampaign.ai`, and
   `emailcampaign.ai` (or enable full network access).
2. **Secrets:** in the Hetzner console → project → Security → API tokens,
   create a token (read & write) and add it to the Claude environment as an
   environment variable named `HETZNER_API_TOKEN`. Don't paste tokens into chat.

With that in place, Claude can check server status, manage firewalls/rDNS,
rebuild servers, and monitor the live app over HTTPS.

## 7. Next: install the app

Once steps 1–4 are done, tell Claude which platform to set up (e.g. Mailwizz,
Mautic, or a custom app) and it will prepare the full install — Docker Compose
config, nginx reverse proxy, and free HTTPS certificates via Let's Encrypt —
in this repository, ready to run on the server.
