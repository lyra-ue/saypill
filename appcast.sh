#!/bin/zsh
# Prints the update notice for one version, signed with the update key.  ./appcast.sh <dmg> <version> <build> <download address>
# KEY_FILE=<file>  uses a key from a file instead of the keychain, for tests.
set -e
cd "$(dirname "$0")"
if [[ -n "$KEY_FILE" ]]; then KEY=(--ed-key-file "$KEY_FILE"); else KEY=(--account saypill); fi
SIGNATURE=$(.build/artifacts/sparkle/Sparkle/bin/sign_update $KEY "$1" | grep -o 'sparkle:edSignature=.*')
[[ "$SIGNATURE" == *"length=\"$(stat -f %z "$1")\""* ]] || { echo "The update key did not sign $1." >&2; exit 1; }
cat <<X
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel><title>SayPill</title>
<item>
<title>SayPill $2</title>
<pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
<sparkle:version>$3</sparkle:version>
<sparkle:shortVersionString>$2</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
<description sparkle:format="markdown"><![CDATA[$(cat RELEASE_NOTES.md)]]></description>
<enclosure url="$4" type="application/octet-stream" $SIGNATURE />
</item>
</channel>
</rss>
X
