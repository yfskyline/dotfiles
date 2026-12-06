#!/bin/bash
set -euo pipefail

SUDO_LOCAL=/etc/pam.d/sudo_local
PAM_PATTERN='^[[:space:]]*auth[[:space:]]+sufficient[[:space:]]+pam_tid\.so([[:space:]]|$)'

# Skip if already configured
if [ -f "$SUDO_LOCAL" ] &&
    grep -Eq "$PAM_PATTERN" "$SUDO_LOCAL"; then
    echo "[SUCCESS] Touch ID for sudo already enabled"
    exit 0
fi

# Verify that sudo includes sudo_local
if ! grep -Eq \
    '^[[:space:]]*auth[[:space:]]+include[[:space:]]+sudo_local([[:space:]]|$)' \
    /etc/pam.d/sudo; then
    echo "[FAILED] sudo_local is not supported" >&2
    exit 1
fi

sudo /bin/bash <<'ROOT'
set -euo pipefail

SUDO_LOCAL=/etc/pam.d/sudo_local
TEMPLATE=/etc/pam.d/sudo_local.template
PAM_LINE='auth       sufficient     pam_tid.so'
PAM_PATTERN='^[[:space:]]*auth[[:space:]]+sufficient[[:space:]]+pam_tid\.so([[:space:]]|$)'

if [ -L "$SUDO_LOCAL" ]; then
    echo "[FAILED] sudo_local is a symbolic link" >&2
    exit 1
fi

if [ -f "$SUDO_LOCAL" ]; then
    if grep -Eq "$PAM_PATTERN" "$SUDO_LOCAL"; then
        exit 0
    fi

    if grep -Eq '^[[:space:]]*auth[[:space:]]+.*pam_tid\.so' "$SUDO_LOCAL"; then
        echo "[FAILED] Conflicting pam_tid.so configuration" >&2
        exit 1
    fi

    printf '\n%s\n' "$PAM_LINE" >> "$SUDO_LOCAL"
else
    T=$(mktemp /etc/pam.d/.sudo_local.XXXXXX)
    trap 'rm -f "$T"' EXIT

    if [ -f "$TEMPLATE" ]; then
        sed "s/^#auth.*pam_tid\.so.*/$PAM_LINE/" \
            "$TEMPLATE" > "$T"
    fi

    if ! grep -Eq "$PAM_PATTERN" "$T"; then
        printf '\n%s\n' "$PAM_LINE" >> "$T"
    fi

    chown root:wheel "$T"
    chmod 644 "$T"
    mv "$T" "$SUDO_LOCAL"
fi
ROOT

echo "[SUCCESS] Touch ID for sudo enabled"
