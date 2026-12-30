#!/usr/bin/env bash
# Создаёт новый случайный пароль, кладёт его в Vault и, если указана система, меняет его в ней.
# Сам пароль никогда не печатает.
#
#   create-secret.sh --path myapp/db [--field password] [--mount secret]
#   <старый пароль> | create-secret.sh --path myapp/db --system mysql --address 127.0.0.1:3306 --user admin
#
# Старый пароль передаётся только через stdin. Системы лежат в ../systems.
#
# Доступ к Vault берётся из файла, путь к которому задан в VAULT_AGENT_ENV.
# В файле две строки: VAULT_ADDR=... и VAULT_TOKEN=...
#
# Коды выхода: 0 создан, 2 неверный вызов, 3 путь занят, 4 Vault недоступен,
#              5 нет токена или прав, 6 система не может держать два пароля,
#              7 секрет в Vault есть, но в системе он не действует, 1 другая ошибка.

# Запуск через bash -x показал бы пароль, поэтому трассировка выключается сразу.
{ set +xv; } 2>/dev/null
set -euo pipefail

die() { local code=$1; shift; echo "Ошибка: $*" >&2; exit "$code"; }

mount=secret
path=""
field=password
system=""
address=""
user=""
while [ $# -gt 0 ]; do
  [ $# -ge 2 ] || die 2 "у параметра $1 нет значения"
  case "$1" in
    --mount) mount=$2 ;;
    --path)  path=$2 ;;
    --field) field=$2 ;;
    --system)  system=$2 ;;
    --address) address=$2 ;;
    --user)    user=$2 ;;
    *) die 2 "неизвестный параметр $1" ;;
  esac
  shift 2
done
[[ "$path" =~ ^[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*$ ]] || die 2 "укажите --path, например myapp/db (буквы, цифры, _ и -)"
[[ "$mount" =~ ^[A-Za-z0-9_-]+$ ]] || die 2 "неверное имя хранилища: $mount"
[[ "$field" =~ ^[A-Za-z0-9_-]+$ ]] || die 2 "неверное имя поля: $field"

old=""
if [ -n "$system" ]; then
  [[ "$system" =~ ^[a-z0-9-]+$ ]] || die 2 "неверное имя системы: $system"
  module="$(cd "$(dirname "$0")/.." && pwd)/systems/$system/module.sh"
  [ -x "$module" ] || die 2 "для системы $system нет модуля, пароль в ней меняет человек"
  [ -n "$address" ] && [ -n "$user" ] || die 2 "для --system нужны --address и --user"
  [ ! -t 0 ] || die 2 "передайте старый пароль через stdin"
  IFS= read -r old || true
  [ -n "$old" ] || die 2 "старый пароль в stdin пустой"
elif [ -n "$address$user" ]; then
  die 2 "--address и --user нужны только вместе с --system"
fi

for tool in vault jq openssl; do
  command -v "$tool" >/dev/null || die 2 "не установлена программа $tool"
done

[ -n "${VAULT_AGENT_ENV:-}" ] || die 5 "не задана VAULT_AGENT_ENV: путь к файлу с адресом Vault и токеном"
[ -r "$VAULT_AGENT_ENV" ] || die 5 "не могу прочитать файл $VAULT_AGENT_ENV"
# Файл читается как текст, а не выполняется.
VAULT_ADDR=$(sed -n 's/^VAULT_ADDR=//p' "$VAULT_AGENT_ENV" | tail -1)
VAULT_TOKEN=$(sed -n 's/^VAULT_TOKEN=//p' "$VAULT_AGENT_ENV" | tail -1)
[ -n "$VAULT_ADDR" ] || die 5 "в $VAULT_AGENT_ENV нет VAULT_ADDR"
[ -n "$VAULT_TOKEN" ] || die 5 "в $VAULT_AGENT_ENV нет VAULT_TOKEN"
export VAULT_ADDR VAULT_TOKEN VAULT_MAX_RETRIES=0 VAULT_CLIENT_TIMEOUT=10

code=0
vault status >/dev/null 2>&1 || code=$?
case "$code" in
  0) ;;
  2) die 4 "Vault $VAULT_ADDR закрыт (sealed) или не настроен" ;;
  *) die 4 "Vault $VAULT_ADDR не отвечает" ;;
esac

# exists, missing или текст ошибки. Значение секрета этот запрос не возвращает.
secret_state() {
  local out
  if out=$(vault kv metadata get -mount="$mount" "$path" 2>&1); then echo exists
  elif grep -q 'No value found' <<<"$out"; then echo missing
  else printf '%s\n' "$out"; fi
}

state=$(secret_state)
case "$state" in
  missing) ;;
  exists) die 3 "по пути $mount/$path уже есть секрет, ничего не меняю" ;;
  *'Code: 403'*) die 5 "Vault отказал: токен недействителен или нет прав на $mount/$path" ;;
  *) die 1 "не удалось проверить путь $mount/$path: $(tail -1 <<<"$state")" ;;
esac

# Всё, что может помешать смене, выясняем до записи в Vault.
if [ -n "$system" ]; then
  code=0
  printf '%s\n' "$old" | "$module" check --address "$address" --user "$user" || code=$?
  [ "$code" = 0 ] || die "$code" "система не готова к смене пароля, в Vault ничего не создано"
fi

# 40 символов 0-9a-f: 160 бит и ни одного знака, который запрещает RDS.
secret=$(openssl rand -hex 20)
[ "${#secret}" = 40 ] || die 1 "не удалось создать пароль"

# printf встроен в bash, поэтому пароль не виден в списке процессов.
# -cas=0: записать, только если по этому пути ещё ничего нет.
if ! result=$(printf '%s' "$secret" |
  vault kv put -mount="$mount" -cas=0 -format=json "$path" "$field=-" 2>&1); then
  if [ "$(secret_state)" = exists ]; then
    die 1 "Vault вернул ошибку, но секрет $mount/$path теперь есть. Проверьте его сами, система и код не менялись"
  fi
  case "$result" in
    *'Code: 403'*) die 5 "Vault отказал в записи: нет прав на $mount/$path" ;;
    *) die 1 "Vault не записал секрет: $(tail -1 <<<"$result")" ;;
  esac
fi

echo "Vault: секрет создан, путь $mount/$path, поле $field, версия $(jq -r '.data.version' <<<"$result")"

if [ -n "$system" ]; then
  changed=yes
  printf '%s\n%s\n' "$old" "$secret" | "$module" change --address "$address" --user "$user" || changed=no
  # Проверяем вход и после ошибки: связь могла оборваться уже после смены.
  if ! printf '%s\n' "$secret" | "$module" verify --address "$address" --user "$user"; then
    die 7 "вход с новым паролем не прошёл. Секрет $mount/$path в Vault есть, но в системе не действует: удалите его или выберите другой путь"
  fi
  [ "$changed" = yes ] || die 1 "новый пароль действует, но смена прошла с ошибкой: проверьте, работает ли приложение"
fi
