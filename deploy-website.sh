#!/bin/bash
# Puts the website/ folder on the Synology NAS with rsync over SSH.
# Usage: ./deploy-website.sh [--preview]
# Shows what will change first; nothing is written or deleted without typing "ja".
# Settings come from Config/deploy-website.conf (see deploy-website.conf.example).
# Works with the bash 3.2 and openrsync that ship with macOS.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SOURCE="$ROOT/website"
CONFIG="$ROOT/Config/deploy-website.conf"
# Marks a folder on the NAS as filled by this script. Without it nothing is ever deleted there.
MARKER=".potje-jokeren-deploy"

fail() { echo "Fout: $*" >&2; exit 1; }

PREVIEW=""
case "${1:-}" in
  "") ;;
  --preview) PREVIEW=1 ;;
  *) echo "Gebruik: ./deploy-website.sh [--preview]"; exit 2 ;;
esac

[ -f "$CONFIG" ] || fail "Config/deploy-website.conf ontbreekt. Kopieer Config/deploy-website.conf.example en vul hem in."
NAS_HOST="" NAS_USER="" NAS_DIR="" NAS_PORT=22
# shellcheck disable=SC1090
source "$CONFIG"
[ -n "$NAS_HOST" ] && [ -n "$NAS_USER" ] && [ -n "$NAS_DIR" ] || fail "vul NAS_HOST, NAS_USER en NAS_DIR in in Config/deploy-website.conf."

# Only a folder inside a shared folder is accepted, never the shared folder itself:
# other websites can live there. The strict characters also make quoting on the NAS safe.
NAS_DIR="${NAS_DIR%/}"
[[ "$NAS_DIR" =~ ^/volume[0-9]+(/[A-Za-z0-9_][A-Za-z0-9._-]*){2,}$ ]] ||
  fail "NAS_DIR moet een eigen map binnen een gedeelde map zijn, zoals /volume1/web/potje-jokeren.nl."

# An incomplete source would make rsync delete the live pages.
for page in index.html en/index.html; do
  [ -s "$SOURCE/$page" ] || fail "website/$page ontbreekt of is leeg."
done

WORK="$(mktemp -d)"
SOCKET="$WORK/ssh"
TARGET="$NAS_USER@$NAS_HOST"
cleanup() {
  [ ! -S "$SOCKET" ] || ssh -S "$SOCKET" -O exit "$TARGET" 2>/dev/null || true
  rm -f "$WORK/changes" "$WORK/summary" "$SOCKET"
  rmdir "$WORK" 2>/dev/null || true
}
trap cleanup EXIT

# One shared connection, so a password is asked at most once.
# Braces are needed: bash 3.2 on macOS reads the first byte of "…" as part of the name.
echo "Verbinden met ${TARGET}…"
ssh -p "$NAS_PORT" -o ConnectTimeout=10 -o ControlMaster=yes -o ControlPath="$SOCKET" -fN "$TARGET" ||
  fail "geen SSH-verbinding met $TARGET."
on_nas() { ssh -S "$SOCKET" -p "$NAS_PORT" "$TARGET" "$@"; }

STATE="$(on_nas "
  if [ -d '$NAS_DIR' ]; then
    if [ ! -w '$NAS_DIR' ]; then echo readonly
    elif [ -e '$NAS_DIR/$MARKER' ]; then echo ours
    else echo unmarked; fi
  elif [ -e '$NAS_DIR' ]; then echo notfolder
  else echo missing; fi")"
case "$STATE" in
  ours|unmarked) ;;
  readonly) fail "$NAS_USER mag niet schrijven in $NAS_DIR. Controleer de rechten van de gedeelde map." ;;
  notfolder) fail "$NAS_DIR is geen map." ;;
  missing)
    echo "Fout: de map $NAS_DIR bestaat niet op de NAS." >&2
    echo "Mappen op de NAS die erop lijken (let op hoofdletters):" >&2
    on_nas "ls -d /volume*/[Ww][Ee][Bb] /volume*/[Ww][Ee][Bb]/* 2>/dev/null" | sed 's/^/  /' >&2 || true
    echo "Pas NAS_DIR aan in Config/deploy-website.conf, of maak de map eerst aan in File Station." >&2
    exit 1 ;;
  *) fail "onverwacht antwoord van de NAS: $STATE" ;;
esac

# Compare by content: a fresh git checkout changes every file date.
OPTIONS=(-rlc -i --exclude=.DS_Store --exclude=@eaDir --exclude="#recycle" --exclude="/$MARKER")
[ "$STATE" != ours ] || OPTIONS+=(--delete --delete-after)
sync_site() {
  rsync "$@" "${OPTIONS[@]}" -e "ssh -S $SOCKET -p $NAS_PORT" "$SOURCE/" "$TARGET:$NAS_DIR/"
}

sync_site -n > "$WORK/changes" ||
  fail "rsync lukt niet. Staat rsync aan op de NAS (Configuratiescherm > Bestandsservices > rsync)?"
awk '
  /^\*deleting/     { sub(/^\*deleting +/, ""); print "  verwijderen  " $0; next }
  /^[<>c][fL]\+\+/  { sub(/^[^ ]+ /, "");       print "  nieuw        " $0; next }
  /^[<>c][fL]/      { sub(/^[^ ]+ /, "");       print "  gewijzigd    " $0; next }
' "$WORK/changes" > "$WORK/summary"

echo
echo "Van:  $SOURCE (branch $(git -C "$ROOT" branch --show-current 2>/dev/null || echo onbekend))"
echo "Naar: $TARGET:$NAS_DIR"
[ "$STATE" = ours ] || echo "Eerste keer in deze map: er wordt niets verwijderd. Bestanden met dezelfde naam worden wel vervangen."
echo
if [ -s "$WORK/summary" ]; then
  cat "$WORK/summary"
else
  echo "De website op de NAS is al bijgewerkt."
  [ "$STATE" != ours ] || exit 0
fi
[ -z "$PREVIEW" ] || { echo; echo "Alleen een voorvertoning: er is niets gewijzigd."; exit 0; }

echo
ANSWER=""
read -r -p "Doorvoeren? Typ ja: " ANSWER || true
[ "$ANSWER" = ja ] || { echo "Gestopt: er is niets gewijzigd."; exit 1; }

sync_site > /dev/null || fail "het plaatsen is niet helemaal gelukt. Draai het script nog een keer."
on_nas "touch '$NAS_DIR/$MARKER'" || fail "de website staat er, maar het markeerbestand $MARKER kon niet worden gemaakt."
echo "Klaar: de website staat op de NAS."
