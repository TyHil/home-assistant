#!/bin/bash
set -euo pipefail

# Paths
## Home Assistant
APP_PATH="/home/tyler-hill/home-assistant"
HOME_ASSISTANT_BACKUP_PATH="$APP_PATH/config/backups"
ESPHOME_ENV_FILE="$APP_PATH/.env"
ESPHOME_SECRETS_FILE="$APP_PATH/esphome/secrets.yaml"

## Script environment variables
ENV_FILE="$APP_PATH/.env.backup"

## Local backup
DRIVE_PATH="/mnt/Backup"
BACKUP_PATH="$DRIVE_PATH/home-assistant-backup"

## Remote backup
REMOTE_HOST="tyler-hill@tyler-hill-mimi-laptop.reedfish-triceratops.ts.net"
REMOTE_BACKUP_PATH="/home/tyler-hill/home-assistant-backup"

# Pruning
BACKUP_KEEP_COUNT=3

prune_backups() {
  local backup_path=$1
  local keep_count=$2
  local filename
  local -a backups=()

  while IFS= read -r filename; do
    if [[ "$filename" =~ ^Automatic_backup_[0-9]+\.[0-9]+\.[0-9]+_[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}\.[0-9]{2}_[[:alnum:]]+\.tar$ ]]; then
      backups+=("$filename")
    fi
  done < <(find "$backup_path" -maxdepth 1 -type f -name 'Automatic_backup_*.tar' -printf '%f\n' | sort -t_ -k4,6)

  for ((index = 0; index < ${#backups[@]} - keep_count; index++)); do
    rm -- "$backup_path/${backups[index]}"
  done
}

# Load script environment variables if file exists
if [ -f "$ENV_FILE" ]; then
  source "$ENV_FILE"
fi

# Local backup
## Check drive mount, trigger automount if configured
if ! mountpoint -q "$DRIVE_PATH"; then
    echo "Local: Backup drive not mounted, aborting" >&2
    exit 1
fi

## Copy to backup path
cp -a "$HOME_ASSISTANT_BACKUP_PATH/." "$BACKUP_PATH"

## Copy ESPHome environment variables and secrets
cp "$ESPHOME_ENV_FILE" "$BACKUP_PATH"
cp "$ESPHOME_SECRETS_FILE" "$BACKUP_PATH"

## Keep only the most recent Home Assistant backups
prune_backups "$BACKUP_PATH" "$BACKUP_KEEP_COUNT"

## Send heartbeat
if [ -n "${KUMA_PUSH_URL_LOCAL:-}" ]; then
  curl -fsS -m 10 --retry 3 -G "$KUMA_PUSH_URL_LOCAL" --data-urlencode "status=${KUMA_STATUS_LOCAL:-up}" --data-urlencode "msg=${KUMA_MSG_LOCAL:-OK}" > /dev/null
fi

# Remote backup
## Make directory if it does not exist
ssh "$REMOTE_HOST" "mkdir -p '$REMOTE_BACKUP_PATH'"

## Copy to backup path
scp -r -q "$HOME_ASSISTANT_BACKUP_PATH/." "$REMOTE_HOST:$REMOTE_BACKUP_PATH/"

## Copy ESPHome environment variables and secrets
scp -q "$ESPHOME_ENV_FILE" "$REMOTE_HOST:$REMOTE_BACKUP_PATH/"
scp -q "$ESPHOME_SECRETS_FILE" "$REMOTE_HOST:$REMOTE_BACKUP_PATH/"

## Keep only the most recent Home Assistant backups
ssh "$REMOTE_HOST" "bash -s -- '$REMOTE_BACKUP_PATH' '$BACKUP_KEEP_COUNT'" < <(
  declare -f prune_backups
  printf '%s\n' 'prune_backups "$1" "$2"'
)

## Send heartbeat
if [ -n "${KUMA_PUSH_URL_REMOTE:-}" ]; then
  curl -fsS -m 10 --retry 3 -G "$KUMA_PUSH_URL_REMOTE" --data-urlencode "status=${KUMA_STATUS_REMOTE:-up}" --data-urlencode "msg=${KUMA_MSG_REMOTE:-OK}" > /dev/null
fi
