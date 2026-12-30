#!/usr/bin/env bash
# Проверяет права токена агента. Оставляет в Vault один пробный секрет: удалить его агент не может.
set -euo pipefail
cd "$(dirname "$0")"
. ./common.sh

need vault jq openssl
[ -f "$AGENT_ENV" ] || die "нет $AGENT_ENV, сначала запустите ./setup.sh"
set -a; . "$AGENT_ENV"; set +a

path="check-access/probe-$(date +%s)"
failed=0

ok()   { echo "  верно    $1"; }
fail() { echo "  НЕВЕРНО  $1"; failed=1; }

# Действие должно пройти.
allowed() {
  local name=$1; shift
  if "$@" >/dev/null 2>&1 </dev/null; then ok "$name: можно"; else fail "$name: должно быть можно"; fi
}
# Действие должно получить именно отказ 403, а не любую ошибку.
denied() {
  local name=$1 out; shift
  if out=$("$@" 2>&1 </dev/null); then fail "$name: должно быть нельзя"
  elif grep -q 'Code: 403' <<<"$out"; then ok "$name: отказ 403"
  else fail "$name: ошибка, но не 403"; fi
}

echo "Права агента, пробный секрет secret/$path"
if openssl rand -hex 20 | tr -d '\n' | vault kv put -mount=secret -cas=0 "$path" password=- >/dev/null 2>&1
then ok "создать новый: можно"; else fail "создать новый: должно быть можно"; fi
allowed "посмотреть сведения" vault kv metadata get -mount=secret "$path"
denied  "прочитать"           vault kv get -mount=secret "$path"
denied  "перезаписать"        vault kv put -mount=secret "$path" password=probe
denied  "дописать"            vault kv patch -method=patch -mount=secret "$path" password=probe
denied  "удалить версию"      vault kv delete -mount=secret "$path"
denied  "удалить полностью"   vault kv metadata delete -mount=secret "$path"
denied  "выпустить токен"     vault token create -policy=human

version=$(vault kv metadata get -mount=secret -format=json "$path" | jq -r .data.current_version)
if [ "$version" = 1 ]; then ok "секрет не изменился: версия 1"; else fail "версия секрета: $version"; fi

[ "$failed" = 0 ] && echo "Все проверки прошли." || { echo "Есть ошибки."; exit 1; }
