#!/bin/bash
#
# Starkfin for iOS: checks that the iOS copies of the Apple TV's non-screen code are in step with their
# originals (iOS foundation spec, section 1).
#
# Each copy in Swiftfin/Starkfin/Copied/ has, below its licence header, the line
#   // Copied from Swiftfin tvOS/Starkfin/<path> at <commit>. Keep in step: Scripts/Starkfin/check-ios-copies.sh
# For every copy whose original has changed since <commit> (committed or not), this prints the original's path
# and those commits, and exits 1. Otherwise it prints "copies in step".
#
# A file under Swiftfin/Starkfin/ that restates logic of another file (not a copy of it) has, below its licence
# header, one line per original:
#   // Mirrors <repo path of the original> at <commit>. Keep in step: Scripts/Starkfin/check-ios-copies.sh
# A mirror is reported exactly like a copy: behind when its original changed since <commit>, gone when it is missing.
#
# When a copy is brought back in step, its <commit> becomes the commit it now matches. A fix to either file names
# the other in its commit message: either it's mirrored, or a line says why not.

set -euo pipefail

root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
cd "$root"

copies_dir="Swiftfin/Starkfin/Copied"
starkfin_dir="Swiftfin/Starkfin"
header_re='^// Copied from (Swiftfin tvOS/Starkfin/[^ ].*\.swift) at ([0-9a-f]{7,40})\. Keep in step: Scripts/Starkfin/check-ios-copies\.sh$'
mirror_re='^// Mirrors ([^ ].*\.swift) at ([0-9a-f]{7,40})\. Keep in step: Scripts/Starkfin/check-ios-copies\.sh$'

status=0
count=0

# Reports a copy or mirror whose original is gone, unknown or changed since its commit.
# $1 = kind (copy or mirror), $2 = the iOS file, $3 = the original, $4 = the commit.
check_original() {
    local kind=$1 file=$2 original=$3 commit=$4

    if [[ ! -f $original ]]; then
        echo "$file: its original $original is gone"
        status=1
        return
    fi

    if ! git cat-file -e "$commit^{commit}" 2> /dev/null; then
        echo "$file: commit $commit isn't in this repository"
        status=1
        return
    fi

    local log
    log=$(git log --oneline "$commit..HEAD" -- "$original")
    if ! git diff --quiet HEAD -- "$original"; then
        log+="${log:+$'\n'}(uncommitted changes)"
    fi

    if [[ -n $log ]]; then
        echo "$original changed since $commit ($kind: $file):"
        sed 's/^/  /' <<< "$log"
        status=1
    fi
}

# SwiftFormat wraps the line at 130 columns, so a long one is joined from its two lines first.
header_of() {
    local head
    head=$(head -n 12 "$1")
    local wrapped="step:"$'\n'"// Scripts/"
    printf '%s\n' "${head//"$wrapped"/step: Scripts/}"
}

while IFS= read -r -d '' file; do
    head=$(header_of "$file")

    if [[ $file == "$copies_dir"/* ]]; then
        count=$((count + 1))
        header=$(grep -m 1 '^// Copied from ' <<< "$head" || true)

        if [[ ! $header =~ $header_re ]]; then
            echo "$file: no copy line in its first 12 lines"
            status=1
            continue
        fi

        check_original copy "$file" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
    fi

    # A mirror: iOS code anywhere under Swiftfin/Starkfin/ that restates logic of another file, so a fix to that
    # file reaches it (one line per original).
    while IFS= read -r line; do
        [[ -n $line ]] || continue
        if [[ ! $line =~ $mirror_re ]]; then
            echo "$file: malformed mirror line: $line"
            status=1
            continue
        fi

        count=$((count + 1))
        check_original mirror "$file" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
    done < <(grep '^// Mirrors ' <<< "$head" || true)
done < <(find "$starkfin_dir" -type f -name '*.swift' -print0 2> /dev/null | sort -z)

if ((count == 0)); then
    echo "no copies in $copies_dir"
    exit 1
fi

if ((status == 0)); then
    echo "copies in step"
fi
exit "$status"
