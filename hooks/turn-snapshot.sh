#!/usr/bin/env bash
# Append a content ID to each dirty path so equal line counts cannot hide edits.
root=$1
{
  git -C "$root" -c core.quotepath=false -c diff.relative=false diff --no-ext-diff --no-textconv --no-color --numstat HEAD -- 2>/dev/null
  git -C "$root" ls-files --others --exclude-standard | while IFS= read -r path; do
    printf 'U\t%s\t%s\n' "$(grep -Ic '' "$root/$path" 2>/dev/null)" "$path"
  done
} | while IFS=$'\t' read -r added removed path; do
  file="$root/$path"
  id=""
  if [ -f "$file" ] && [ ! -L "$file" ]; then
    id=$(git hash-object --stdin <"$file")
  fi
  printf '%s\t%s\t%s\t%s\n' "$added" "$removed" "$path" "$id"
done
