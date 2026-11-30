#!/bin/bash
# Copies this project, without build output, keys or private config, to a
# folder that can be pushed as its own public repository.
#   ./export-public.sh [destination]     default: ~/Desktop/skip-hybrid-public
set -e
cd "$(dirname "$0")"
DEST="${1:-$HOME/Desktop/skip-hybrid-public}"
mkdir -p "$DEST"
rsync -a --delete --delete-excluded --filter='P .git/' --exclude .git --exclude DEVPOST.md \
  --exclude build --exclude .spm --exclude .build --exclude .swiftpm --exclude benchout \
  --exclude '.env' --exclude '.env.local' --exclude '*.key' \
  --exclude 'App/Sources/Generated/Secrets.swift' \
  --exclude 'App/Resources/GoogleService-Info.plist' \
  --exclude 'resources/models' --exclude 'Resources/Models' \
  --exclude 'App/Resources/Audio/*.mp3' \
  --exclude 'TestAudio/*.mp3' --exclude 'TestAudio/*.m4a' --exclude 'TestAudio/*.wav' \
  --exclude '*.xcuserdatad' --exclude .DS_Store \
  --exclude state.json --exclude status.html --exclude statusd.py \
  ./ "$DEST/"
echo "exported to $DEST"
