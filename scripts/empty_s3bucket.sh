#!/bin/bash
# CI-only (destroy workflow): purges every object version and delete marker
# from the artifacts bucket so the S3 stack can be deleted — AWS refuses to
# delete non-empty buckets. Never uploaded to the bucket itself; the runner
# executes it straight from the checkout (jq is preinstalled on runners).
#
# The AWS CLI auto-paginates list-object-versions, but delete-objects accepts
# at most 1000 objects per call, so entries are deleted in batches.

set -euo pipefail

BATCH_SIZE=1000
S3BucketName="${1:?Usage: empty_s3bucket.sh <bucket-name>}"

# Prints one JSON object per line: {"Key":...,"VersionId":...}
# field is "Versions" or "DeleteMarkers".
list_entries() {
    aws s3api list-object-versions \
        --bucket "$1" \
        --output json \
        | jq -c ".${2}[]? | {Key, VersionId}"
}

# Deletes the JSON objects passed as arguments (one per line) in a single
# delete-objects call. The caller guarantees at most BATCH_SIZE entries.
delete_batch() {
    local bucket="$1"
    shift
    local payload
    payload="$(printf '%s\n' "$@" | jq -s '{Objects: ., Quiet: true}')"
    echo -e "\nDeleting $# entries from $bucket"
    aws s3api delete-objects --bucket "$bucket" --delete "$payload" > /dev/null
}

# Purges every entry of one field ("Versions" or "DeleteMarkers") in batches
# of BATCH_SIZE so no single delete-objects call exceeds the API limit.
purge() {
    local bucket="$1" field="$2"
    local raw entries=() batch=() total=0 entry
    local label
    case "$field" in
        Versions) label="versions" ;;
        DeleteMarkers) label="delete markers" ;;
        *) label="$field" ;;
    esac

    raw="$(list_entries "$bucket" "$field")"
    if [[ -n "$raw" ]]; then
        mapfile -t entries <<< "$raw"
    fi

    if (( ${#entries[@]} == 0 )); then
        echo -e "\nNo $label in $bucket — nothing to purge\n"
        return 0
    fi

    for entry in "${entries[@]}"; do
        batch+=("$entry")
        if (( ${#batch[@]} == BATCH_SIZE )); then
            delete_batch "$bucket" "${batch[@]}"
            total=$((total + BATCH_SIZE))
            batch=()
        fi
    done
    if (( ${#batch[@]} > 0 )); then
        delete_batch "$bucket" "${batch[@]}"
        total=$((total + ${#batch[@]}))
    fi

    echo -e "\nPurged $total $label entries from $bucket\n"
}

purge "$S3BucketName" "Versions"
purge "$S3BucketName" "DeleteMarkers"
