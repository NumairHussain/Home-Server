#!/usr/bin/env bash
set -euo pipefail

# 1. Configuration. The workflow supplies these two environment variables.
#    This script rebuilds the ENTIRE Home Server knowledge base from Git.
: "${POTTER_WEBUI_API_KEY:?Set POTTER_WEBUI_API_KEY}"
: "${POTTER_KNOWLEDGE_ID:?Set POTTER_KNOWLEDGE_ID}"
URL="https://chat.nhstudio.dev"
KB="$URL/api/v1/knowledge/$POTTER_KNOWLEDGE_ID"

# Dry-run is the default. Only the explicit --apply option may reset the KB.
MODE="${1:---dry-run}"
case "$MODE" in
    --dry-run|--apply) ;;
    *) echo "Usage: $0 [--dry-run|--apply]"; exit 1 ;;
esac

command -v jq >/dev/null || { echo "Install jq first: sudo apt install jq"; exit 1; }

# 2. A helper for authenticated requests through Nginx on this Ubuntu server.
#    -f = fail on HTTP errors, -sS = quiet except errors.
#    Reading the header from stdin avoids putting the key in curl's arguments.
api() {
    printf 'Authorization: Bearer %s\n' "$POTTER_WEBUI_API_KEY" |
        curl --disable -fsS --noproxy '*' \
            --resolve chat.nhstudio.dev:443:127.0.0.1 \
            --max-time 120 --header @- "$@"
}

# 3. Sanity check: never reset a different knowledge base.
#    jq reads JSON and -e fails when the result is false.
api "$KB" | jq -e --arg id "$POTTER_KNOWLEDGE_ID" \
    '.id == $id and .name == "Home Server"' >/dev/null

# 4. Export selected files from the current Git commit, NOT the working tree.
#    Prepare every document before making any changes to Open WebUI.
cd "$(git rev-parse --show-toplevel)"
REVISION=$(git rev-parse HEAD)
TEMP=$(mktemp -d)
trap 'rm -rf -- "$TEMP"' EXIT
mkdir "$TEMP/documents"

if ! git ls-tree -r --name-only "$REVISION" |
    grep -E '(^|/)docker-compose\.yml$|^scripts/.*\.sh$|^\.github/workflows/.*\.yml$|^nginx/nginx\.conf$|\.md$'    > "$TEMP/paths.txt"; then
    echo "No matching source files (or Git failed). Nothing was reset."
    exit 1
fi

while IFS= read -r path; do
    # Flatten the repository path into a single filename.
    filename="${path//\//__}"
    filename="${filename#.}"

    # Only append .md if the source isn't already Markdown.
    if [[ "$filename" != *.md ]]; then
        filename="$filename.md"
    fi

    # Protect against two source paths producing the same filename.
    document="$TEMP/documents/$filename"
    if [[ -e "$document" ]]; then
        echo "Duplicate document name: $filename"
        exit 1
    fi

    # Store the original path, revision and exact source text.
    {
        printf '# %s\n\nRepository: Home-Server\n\nCommit: %s\n\n~~~\n' "$path" "$REVISION"
        git show "$REVISION:$path"
        printf '\n~~~\n'
    } > "$document"
    echo "Prepared $path"
done < "$TEMP/paths.txt"

# Bash expands this glob into an array of all prepared documents.
documents=("$TEMP/documents/"*.md)
if [[ ! -f "${documents[0]}" ]]; then
    echo "No prepared documents. Nothing was reset."
    exit 1
fi

# 5. A dry run shows what would be uploaded and makes no changes.
COUNT="${#documents[@]}"
echo "Prepared $COUNT documents from commit $REVISION."
if [[ "$MODE" == "--dry-run" ]]; then
    echo "DRY RUN: apply would reset every file in Home Server and upload $COUNT documents."
    exit 0
fi

# 6. Full rebuild: reset this knowledge base's files, NOT the knowledge base itself.
#    WARNING: any manually added files in this collection will also be removed.
echo "Resetting Home Server knowledge base..."
api -X POST "$KB/reset" | jq -e --arg id "$POTTER_KNOWLEDGE_ID" '.id == $id' >/dev/null

# 7. Upload each Markdown document and ask Open WebUI to index it.
#    metadata associates the upload with this knowledge base.
metadata=$(jq -nc --arg id "$POTTER_KNOWLEDGE_ID" '{knowledge_id: $id}')
for document in "${documents[@]}"; do
    echo "Uploading $(basename "$document")"
    result=$(api \
        -F "file=@$document;type=text/markdown" \
        --form-string "metadata=$metadata" \
        "$URL/api/v1/files/?process_in_background=false")

    # The HTTP upload can succeed even if text extraction/indexing fails.
    # Check processing status before continuing to the next document.
    file_id=$(jq -er '.id' <<< "$result")
    api "$URL/api/v1/files/$file_id/process/status" |
        jq -e '.status == "completed"' >/dev/null
done

# 8. Confirm that the collection now contains the expected number of files.
actual=$(api "$KB/files?page=1" | jq -er 'if type == "array" then length else .total end')
if [[ "$actual" != "$COUNT" ]]; then
    echo "Expected $COUNT documents, but found $actual. Rerun after investigating."
    exit 1
fi
echo "SUCCESS: Home Server rebuilt with $actual documents."
