#!/bin/bash
set -e
export GIT_CONFIG_GLOBAL="/tmp/.gitconfig"

git config --global --add safe.directory "$GIT_WORKSPACE"
git config --global credential.helper '!f() { echo "username=${GIT_CREDENTIALS_USR}"; echo "password=${GIT_CREDENTIALS_PSW}"; }; f'

if [ -z "$GNUPGHOME" ]; then
    echo "GNUPGHOME ist nicht gesetzt. Verwende Fallback-Verzeichnis..."
    export GNUPGHOME="/tmp/gpg-home"
fi

mkdir -p "$GNUPGHOME"
chmod 700 "$GNUPGHOME"

echo "pinentry-mode loopback" > "$GNUPGHOME/gpg.conf"
echo "allow-loopback-pinentry" > "$GNUPGHOME/gpg-agent.conf"
chmod 600 "$GNUPGHOME"/*

# Check whether the Base64 variable exists
if [ -z "$GIT_GPG_SIGNKEY_BASE64" ]; then
  echo "Error: env var GIT_GPG_SIGNKEY_BASE64 is empty"
  exit 1
fi

# Reset GPG agents in the container beforehand
gpgconf --kill all || true

# Decode directly and import into GPG
echo "$GIT_GPG_SIGNKEY_BASE64" | base64 --decode --ignore-garbage | gpg --homedir "$GNUPGHOME" --batch --import 2>/dev/null

# Key-ID auslesen
GIT_GPG_KEY_ID=$(gpg --homedir "$GNUPGHOME" --list-secret-keys --with-colons 2>/dev/null | awk -F: '/^sec:/ {print $5; exit}')

if [ -z "$GIT_GPG_KEY_ID" ]; then
  echo "Error: key-id could not be evaluated..."
  exit 1
fi

echo "Exakte Maven GPG-ID: $GIT_GPG_KEY_ID"

# GPG-Wrapper direkt im .git-Verzeichnis erstellen
WRAPPER_PATH="$(pwd)/.git/gpg-wrapper.sh"

cat << EOF > "$WRAPPER_PATH"
#!/bin/bash
exec gpg --homedir "$GNUPGHOME" --batch --no-tty --yes --pinentry-mode loopback --passphrase "$GIT_GPG_PASSPHRASE" "\$@"
EOF
chmod +x "$WRAPPER_PATH"

# Sofortiger Selbsttest (bricht bei Fehlern mit klarer Meldung ab)
echo "test" | "$WRAPPER_PATH" --clearsign -u "$GIT_GPG_KEY_ID" > /dev/null
echo "GPG-Signier-Selbsttest erfolgreich!"

git config --local gpg.program "$WRAPPER_PATH"
git config --local user.signingkey "$GIT_GPG_KEY_ID"
git config --local commit.gpgsign true
git config --local tag.gpgSign true
git config --local core.fileMode false
git config --local user.name "$GIT_COMMITTER_NAME"
git config --local user.email "$GIT_COMMITTER_EMAIL"

export GIT_AUTHOR_NAME="$GIT_COMMITTER_NAME"
export GIT_AUTHOR_EMAIL="$GIT_COMMITTER_EMAIL"
export GIT_COMMITTER_NAME="$GIT_COMMITTER_NAME"
export GIT_COMMITTER_EMAIL="$GIT_COMMITTER_EMAIL"

echo "Git and GPG successfully configured for the runtime container (GIT_GPG_KEY_ID: $GIT_GPG_KEY_ID)."
