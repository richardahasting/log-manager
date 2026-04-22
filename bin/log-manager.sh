#!/bin/bash
# Log management utility - handles truncation and rotation of log files
# Usage: log-manager.sh [--config /path/to/config] [--dry-run] [--verbose]

set -euo pipefail

CONFIG_FILE="${1:-.local/etc/log-management.conf}"
DRY_RUN=false
VERBOSE=false
LOG_DIR="${HOME}/.local/var/log-manager"
STATS_FILE="${LOG_DIR}/stats.log"

# Parse arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    --config) CONFIG_FILE="$2"; shift 2 ;;
    --dry-run) DRY_RUN=true; shift ;;
    --verbose) VERBOSE=true; shift ;;
    *) shift ;;
  esac
done

# Resolve config path
if [[ ! "$CONFIG_FILE" = /* ]]; then
  CONFIG_FILE="${HOME}/${CONFIG_FILE}"
fi

if [[ ! -f "$CONFIG_FILE" ]]; then
  echo "ERROR: Config file not found: $CONFIG_FILE" >&2
  exit 1
fi

# Create log directory
mkdir -p "$LOG_DIR"

log_info() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] INFO: $*" | tee -a "$STATS_FILE"
}

log_error() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] ERROR: $*" | tee -a "$STATS_FILE" >&2
}

verbose() {
  [[ "$VERBOSE" == true ]] && echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" || true
}

# Truncate strategy: keep only last N lines
truncate_log() {
  local file=$1
  local max_lines=$2

  if [[ ! -f "$file" ]]; then
    verbose "Skipping non-existent: $file"
    return 0
  fi

  local current_lines=$(wc -l < "$file" 2>/dev/null || echo 0)

  if (( current_lines > max_lines )); then
    if [[ "$DRY_RUN" == true ]]; then
      log_info "DRY-RUN: Would truncate $file ($current_lines → $max_lines lines)"
    else
      # Keep last max_lines, remove the rest
      tail -n "$max_lines" "$file" > "${file}.tmp" 2>/dev/null
      mv "${file}.tmp" "$file"
      log_info "Truncated $file: $current_lines → $max_lines lines"
    fi
    return 0
  else
    verbose "Not truncating $file ($current_lines lines, limit $max_lines)"
    return 0
  fi
}

# Rotation strategy: compress old versions, keep N most recent
rotate_log() {
  local file=$1
  local max_age_days=$2
  local keep_versions=$3

  if [[ ! -f "$file" ]]; then
    verbose "Skipping non-existent: $file"
    return 0
  fi

  local dir=$(dirname "$file")
  local filename=$(basename "$file")
  local base="${filename%.*}"
  local ext="${filename##*.}"

  # Check if file is older than max_age (get file's modification time)
  local file_mtime=$(stat -f "%m" "$file" 2>/dev/null || stat -c "%Y" "$file" 2>/dev/null)
  local current_time=$(date +%s)
  local file_age_seconds=$((current_time - file_mtime))
  local file_age_days=$((file_age_seconds / 86400))

  if (( file_age_days >= max_age_days )); then
    if [[ "$DRY_RUN" == true ]]; then
      log_info "DRY-RUN: Would rotate $file (age > ${max_age_days}d)"
    else
      # Create archive with timestamp
      local timestamp=$(stat -f "%Sm" -t "%Y%m%d-%H%M%S" "$file" 2>/dev/null || date +"%Y%m%d-%H%M%S")
      local archive="${dir}/${base}.${timestamp}.${ext}.gz"

      gzip -c "$file" > "$archive"
      : > "$file"  # Truncate the file (reset for new logging)

      log_info "Rotated $file → ${archive##*/}"
    fi
  fi

  # Clean up old archives (keep only keep_versions most recent)
  local archive_pattern="${dir}/${base}.*.${ext}.gz"
  local archive_count=$(ls -1 $archive_pattern 2>/dev/null | wc -l)
  archive_count=$(echo "$archive_count" | tr -d ' ')  # Remove whitespace
  archive_count=${archive_count:-0}  # Default to 0 if empty

  if (( archive_count > keep_versions )); then
    if [[ "$DRY_RUN" == true ]]; then
      log_info "DRY-RUN: Would delete $((archive_count - keep_versions)) old archives of $filename"
    else
      ls -1t $archive_pattern 2>/dev/null | tail -n "+$((keep_versions + 1))" | while read -r old_archive; do
        rm -f "$old_archive"
        log_info "Deleted old archive: ${old_archive##*/}"
      done
    fi
  fi
}

# Process config file
process_config() {
  local line_num=0

  while IFS= read -r line; do
    ((line_num++))

    # Skip comments and empty lines
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ -z "$line" ]] && continue

    # Parse line: path | strategy | param1 | param2 ...
    IFS='|' read -ra parts <<< "$line"

    local path="${parts[0]}"
    path="${path#"${path%%[![:space:]]*}"}"  # Trim leading whitespace
    path="${path%"${path##*[![:space:]]}"}"  # Trim trailing whitespace

    if [[ -z "$path" ]]; then
      log_error "Line $line_num: Invalid format (empty path)"
      continue
    fi

    local strategy="${parts[1]:-}"
    strategy="${strategy#"${strategy%%[![:space:]]*}"}"
    strategy="${strategy%"${strategy##*[![:space:]]}"}"

    case "$strategy" in
      truncate)
        local max_lines="${parts[2]:-}"
        max_lines="${max_lines#"${max_lines%%[![:space:]]*}"}"
        max_lines="${max_lines%"${max_lines##*[![:space:]]}"}"

        if [[ -z "$max_lines" ]] || ! [[ "$max_lines" =~ ^[0-9]+$ ]]; then
          log_error "Line $line_num: truncate requires valid max_lines parameter"
          continue
        fi

        # Handle glob patterns
        if [[ "$path" == *\** ]]; then
          for file in $path; do
            [[ -f "$file" ]] && truncate_log "$file" "$max_lines"
          done
        else
          truncate_log "$path" "$max_lines"
        fi
        ;;
      rotate)
        local max_age="${parts[2]:-}"
        max_age="${max_age#"${max_age%%[![:space:]]*}"}"
        max_age="${max_age%"${max_age##*[![:space:]]}"}"

        local keep_versions="${parts[3]:-}"
        keep_versions="${keep_versions#"${keep_versions%%[![:space:]]*}"}"
        keep_versions="${keep_versions%"${keep_versions##*[![:space:]]}"}"

        if [[ -z "$max_age" ]] || ! [[ "$max_age" =~ ^[0-9]+$ ]]; then
          log_error "Line $line_num: rotate requires valid max_age parameter"
          continue
        fi
        if [[ -z "$keep_versions" ]] || ! [[ "$keep_versions" =~ ^[0-9]+$ ]]; then
          log_error "Line $line_num: rotate requires valid keep_versions parameter"
          continue
        fi

        # Handle glob patterns
        if [[ "$path" == *\** ]]; then
          for file in $path; do
            [[ -f "$file" ]] && rotate_log "$file" "$max_age" "$keep_versions"
          done
        else
          rotate_log "$path" "$max_age" "$keep_versions"
        fi
        ;;
      ignore)
        verbose "Ignoring: $path"
        ;;
      *)
        if [[ -n "$strategy" ]]; then
          log_error "Line $line_num: Unknown strategy '$strategy'"
        fi
        ;;
    esac
  done < "$CONFIG_FILE"
}

# Main
{
  echo ""
  log_info "Starting log management (config: $CONFIG_FILE)"
  [[ "$DRY_RUN" == true ]] && log_info "DRY-RUN mode: no files will be modified"

  process_config

  log_info "Log management complete"
} >> "$STATS_FILE"
