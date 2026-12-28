#!/usr/bin/env bash
set -e

VERSION="1.0.0"
REPO="jdjdhdh82727/dnshe-tool-lua"
BASE_URL="https://github.com/${REPO}/releases/download/v${VERSION}"

OS="$(uname -s | tr '[:upper:]' '[:lower:]')"
ARCH="$(uname -m)"

case "$ARCH" in
    aarch64|arm64) ARCH="arm64" ;;
    x86_64|amd64) ARCH="amd64" ;;
    *)
        echo "Unsupported architecture: $ARCH"
        exit 1
        ;;
esac

case "$OS" in
    linux)
        FILE="dnshe-tool-1.0.0-linux_${ARCH}.tar.gz"
        ;;
    darwin)
        FILE="dnshe-tool-1.0.0-darwin_${ARCH}.tar.gz"
        ;;
    *)
        echo "Unsupported OS: $OS"
        echo "For Windows, run install.ps1 in PowerShell."
        exit 1
        ;;
esac

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading DNSHE Tool v${VERSION}..."

if command -v curl >/dev/null 2>&1; then
    curl -fL "$BASE_URL/$FILE" -o "$TMP/$FILE"
    curl -fL "$BASE_URL/SHA256SUMS.txt" -o "$TMP/SHA256SUMS.txt"
else
    wget -O "$TMP/$FILE" "$BASE_URL/$FILE"
    wget -O "$TMP/SHA256SUMS.txt" "$BASE_URL/SHA256SUMS.txt"
fi

cd "$TMP"

EXPECTED="$(grep -F "$FILE" SHA256SUMS.txt | head -n 1 | awk '{print $1}')"

if [ -z "$EXPECTED" ]; then
    echo "Checksum entry not found for $FILE"
    exit 1
fi

ACTUAL="$(sha256sum "$FILE" | awk '{print $1}')"

if [ "$EXPECTED" != "$ACTUAL" ]; then
    echo "Checksum verification failed!"
    exit 1
fi

echo "SHA256 verification successful."

mkdir extracted
tar -xzf "$FILE" -C extracted

BIN="$(find extracted -type f -name 'dnshe-tool' -print -quit)"

if [ -z "$BIN" ]; then
    BIN="$(find extracted -type f -perm -u+x -print -quit)"
fi

if [ -z "$BIN" ]; then
    echo "Could not find executable in archive."
    find extracted -type f
    exit 1
fi

chmod +x "$BIN"

if [ -n "${PREFIX:-}" ] && [ -d "$PREFIX/bin" ]; then
    DEST="$PREFIX/bin"
elif [ -w /usr/local/bin ]; then
    DEST="/usr/local/bin"
else
    DEST="$HOME/.local/bin"
    mkdir -p "$DEST"
fi

cp "$BIN" "$DEST/dnshe-tool"

echo
echo "DNSHE Tool installed to: $DEST/dnshe-tool"
echo "Run: dnshe-tool --version"

if [ "$DEST" = "$HOME/.local/bin" ]; then
    echo 'Add this to your shell profile if needed:'
    echo 'export PATH="$HOME/.local/bin:$PATH"'
fi
