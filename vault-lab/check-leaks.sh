#!/usr/bin/env bash
# Ищет значения из Vault в файлах. Сами значения не печатает.
# Запускать в отдельном терминале: спросит пароль человека.
#   ./check-leaks.sh <папка или файл> [ещё...]
set -euo pipefail
cd_from=$PWD
. "$(dirname "$0")/common.sh"

need vault jq grep
[ $# -gt 0 ] || die "укажите, где искать: ./check-leaks.sh <папка или файл> [ещё...]"
cd "$cd_from"
for target in "$@"; do [ -r "$target" ] || die "не могу прочитать $target"; done

read -rsp "Пароль Vault для $LAB_USER: " password; echo
VAULT_TOKEN=$(printf '%s' "$password" | vault write -field=token "auth/userpass/login/$LAB_USER" password=-) ||
  die "вход в Vault не прошёл"
export VAULT_TOKEN
unset password
trap 'vault token revoke -self >/dev/null 2>&1 || true' EXIT

# Все пути секретов, включая вложенные папки.
list() {
  local keys key
  keys=$(vault kv list -mount=secret -format=json "$1" 2>/dev/null) || return 0
  while IFS= read -r key; do
    case "$key" in */) list "$1$key" ;; *) printf '%s\n' "$1$key" ;; esac
  done < <(jq -r '.[]' <<<"$keys")
}

# Значения всех версий: и как есть, и в том виде, как их записывает JSON.
values=""
count=0
while IFS= read -r path; do
  [ -n "$path" ] || continue
  count=$((count + 1))
  versions=$(vault kv metadata get -mount=secret -format=json "$path" |
    jq -r '.data.versions | to_entries[] | select(.value.destroyed == false and .value.deletion_time == "") | .key')
  for version in $versions; do
    values+=$(vault kv get -mount=secret -version="$version" -format=json "$path" |
      jq -r '.data.data | .. | strings, numbers | tostring | select(length >= 8) | split("\n")[] | select(length >= 8) | ., (tojson | .[1:-1])')$'\n'
  done
done < <(list "")

values=$(printf '%s' "$values" | sort -u | sed '/^$/d')
[ -n "$values" ] || die "в Vault нет значений от 8 символов, искать нечего"
echo "Секретов в Vault: $count. Значения короче 8 символов не ищу."

code=0
found=$(grep -rlaF -f <(printf '%s\n' "$values") -- "$@") || code=$?
[ "$code" -le 1 ] || die "часть файлов не прочитана, результату верить нельзя"
if [ -n "$found" ]; then
  echo "НАЙДЕНО в файлах:"
  sed 's/^/  /' <<<"$found"
  exit 1
fi
echo "Не найдено."
