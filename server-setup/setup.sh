#!/usr/bin/env bash
#
# First-time setup for a fresh Hetzner Cloud Ubuntu server (22.04 / 24.04).
# Hardens SSH, sets up a deploy user, firewall, fail2ban, auto security
# updates, swap, and Docker — a safe base for hosting the email marketing app.
#
# Usage (run as root on the server):
#
#   SSH_PUBKEY="ssh-ed25519 AAAA... you@laptop" bash setup.sh
#
# Optional overrides:
#   NEW_USER=deploy                 name of the admin user to create
#   SERVER_FQDN=app.emailcampaign.ai  hostname to set on the machine
#
# If SSH_PUBKEY is not provided, the script still runs but SKIPS disabling
# password logins, so you cannot lock yourself out.

set -euo pipefail

NEW_USER="${NEW_USER:-deploy}"
SSH_PUBKEY="${SSH_PUBKEY:-}"
SERVER_FQDN="${SERVER_FQDN:-app.emailcampaign.ai}"

if [ "$(id -u)" -ne 0 ]; then
  echo "ERROR: run this script as root." >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive
APT_OPTS=(-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)

echo "==> Updating system packages"
apt-get update
apt-get "${APT_OPTS[@]}" upgrade
apt-get "${APT_OPTS[@]}" install ufw fail2ban unattended-upgrades curl git ca-certificates

echo "==> Setting hostname to ${SERVER_FQDN}"
hostnamectl set-hostname "$SERVER_FQDN"

echo "==> Creating admin user '${NEW_USER}'"
if ! id "$NEW_USER" >/dev/null 2>&1; then
  adduser --disabled-password --gecos "" "$NEW_USER"
fi
usermod -aG sudo "$NEW_USER"
echo "$NEW_USER ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/90-$NEW_USER"
chmod 440 "/etc/sudoers.d/90-$NEW_USER"
visudo -c >/dev/null

if [ -n "$SSH_PUBKEY" ]; then
  echo "==> Installing SSH key for root and ${NEW_USER}"
  for u in root "$NEW_USER"; do
    home=$(getent passwd "$u" | cut -d: -f6)
    install -d -m 700 -o "$u" -g "$u" "$home/.ssh"
    touch "$home/.ssh/authorized_keys"
    grep -qF "$SSH_PUBKEY" "$home/.ssh/authorized_keys" || echo "$SSH_PUBKEY" >> "$home/.ssh/authorized_keys"
    chown "$u:$u" "$home/.ssh/authorized_keys"
    chmod 600 "$home/.ssh/authorized_keys"
  done

  echo "==> Disabling SSH password logins (key-only from now on)"
  # 00- prefix so this file wins over cloud-init's 50-cloud-init.conf
  # (sshd uses the first value it reads for each option).
  install -d /etc/ssh/sshd_config.d
  cat > /etc/ssh/sshd_config.d/00-hardening.conf <<'EOF'
PermitRootLogin prohibit-password
PasswordAuthentication no
KbdInteractiveAuthentication no
EOF
  sshd -t
  systemctl reload ssh 2>/dev/null || systemctl reload sshd
else
  echo "WARNING: SSH_PUBKEY not set — skipping key install and password-login lockdown."
  echo "         Re-run with SSH_PUBKEY=\"...\" once you have a key."
fi

echo "==> Configuring firewall (SSH rate-limited, HTTP/HTTPS open)"
ufw default deny incoming
ufw default allow outgoing
ufw limit OpenSSH
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable

echo "==> Enabling fail2ban (blocks SSH brute-force attempts)"
cat > /etc/fail2ban/jail.local <<'EOF'
[sshd]
enabled = true
backend = systemd
EOF
systemctl enable --now fail2ban
systemctl restart fail2ban

echo "==> Enabling automatic security updates"
cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF

echo "==> Adding 2G swap file"
if ! swapon --show | grep -q /swapfile; then
  fallocate -l 2G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  grep -qF '/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

echo "==> Installing Docker"
if ! command -v docker >/dev/null 2>&1; then
  curl -fsSL https://get.docker.com | sh
fi
usermod -aG docker "$NEW_USER"

echo
echo "=========================================================="
echo " Setup complete."
echo
echo "   Hostname : $SERVER_FQDN"
echo "   Admin    : $NEW_USER (sudo, docker)"
if [ -n "$SSH_PUBKEY" ]; then
  echo "   SSH      : key-only, passwords disabled, brute-force protected"
  echo
  echo " From your computer, log in with:  ssh $NEW_USER@$(curl -fsS -4 https://ip.hetzner.com 2>/dev/null || hostname -I | awk '{print $1}')"
else
  echo "   SSH      : PASSWORD LOGIN STILL ENABLED (no key provided)"
fi
echo "=========================================================="
