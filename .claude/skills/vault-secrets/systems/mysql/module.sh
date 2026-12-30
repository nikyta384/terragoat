#!/usr/bin/env bash
# Меняет пароль пользователя MySQL 8.0.14 и новее. Правила вызова: ../README.md
{ set +xv; } 2>/dev/null
set -euo pipefail

die() { local code=$1; shift; echo "MySQL: $*" >&2; exit "$code"; }

command=${1:-}
[ $# -gt 0 ] && shift
address=""
user=""
while [ $# -gt 0 ]; do
  [ $# -ge 2 ] || die 2 "у параметра $1 нет значения"
  case "$1" in
    --address) address=$2 ;;
    --user)    user=$2 ;;
    *) die 2 "неизвестный параметр $1" ;;
  esac
  shift 2
done
[[ "$address" =~ ^([A-Za-z0-9._-]+):([0-9]+)$ ]] || die 2 "укажите --address, например 127.0.0.1:3306"
host=${BASH_REMATCH[1]}
port=${BASH_REMATCH[2]}
[[ "$user" =~ ^[A-Za-z0-9_.-]+$ ]] || die 2 "укажите --user"

# Homebrew ставит клиент mysql в стороне от PATH.
if ! command -v mysql >/dev/null; then
  for dir in /opt/homebrew/opt/mysql-client/bin /usr/local/opt/mysql-client/bin; do
    [ -x "$dir/mysql" ] && PATH="$dir:$PATH"
  done
fi
command -v mysql >/dev/null || die 2 "не установлен клиент mysql"

read_password() {
  local value=""
  IFS= read -r value || true
  [ -n "$value" ] || die 2 "не хватает пароля в stdin: $1"
  printf -v "$2" '%s' "$value"
}

# Экранирование для файла настроек клиента и для строки SQL.
quote_option() { local v=${1//\\/\\\\}; printf '%s' "${v//\"/\\\"}"; }
quote_sql()    { local v=${1//\\/\\\\} q="'"; printf '%s' "${v//$q/$q$q}"; }

# run_sql <пароль>, запрос в stdin. Ошибка остаётся в $error.
# TLS обязателен: новый пароль уходит на сервер внутри запроса.
run_sql() {
  mysql --defaults-file=<(printf '[client]\npassword="%s"\n' "$(quote_option "$1")") \
    --host="$host" --port="$port" --user="$user" --protocol=TCP --ssl-mode=REQUIRED \
    --connect-timeout=5 --batch --skip-column-names 2>&1
}

# login <пароль>: 0 вошли, 5 отказ, 4 система не отвечает.
login() {
  local out
  if out=$(printf 'SELECT 1;' | run_sql "$1"); then return 0; fi
  case "$out" in
    *'ERROR 1045'*) return 5 ;;
    *) return 4 ;;
  esac
}

# Текст ошибки MySQL может содержать кусок запроса с паролем, поэтому печатается только номер.
error_number() { grep -oE 'ERROR [0-9]+' | head -1 || true; }

require_login() {
  local code=0
  login "$1" || code=$?
  case "$code" in
    0) ;;
    5) die 5 "$user@$address: пароль не подошёл ($2)" ;;
    *) die 4 "$address не отвечает или не поддерживает TLS" ;;
  esac
}

case "$command" in
  check)
    read_password "старый" old
    require_login "$old" "старый"
    info=$(printf 'SET ROLE ALL; SELECT VERSION(); SHOW GRANTS;' | run_sql "$old") ||
      die 1 "не удалось узнать версию и права"
    version=$(head -1 <<<"$info")
    [[ "$version" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+) ]] || die 1 "непонятная версия: $version"
    number=$((BASH_REMATCH[1] * 1000000 + BASH_REMATCH[2] * 1000 + BASH_REMATCH[3]))
    case "$version" in *[Mm]aria*) number=0 ;; esac
    [ "$number" -ge 8000014 ] ||
      die 6 "версия $version не умеет держать два пароля, нужна MySQL 8.0.14 или новее"
    grep -E '^GRANT .* ON \*\.\* ' <<<"$info" | grep -qE 'APPLICATION_PASSWORD_ADMIN|CREATE USER' ||
      die 6 "у $user нет права APPLICATION_PASSWORD_ADMIN, временно держать два пароля нельзя"
    echo "MySQL: $address доступна, версия $version, прав $user достаточно"
    ;;
  change)
    read_password "старый" old
    read_password "новый" new
    [[ "$new" =~ ^[0-9a-f]{40}$ ]] || die 2 "новый пароль не в том формате"
    require_login "$old" "старый"
    # REPLACE не даёт сменить пароль, если переданный старый уже не основной:
    # иначе повторный запуск отключил бы пароль, с которым работает приложение.
    out=$(printf "SET SESSION sql_mode=''; SET ROLE ALL; ALTER USER USER() IDENTIFIED BY '%s' REPLACE '%s' RETAIN CURRENT PASSWORD;" \
      "$new" "$(quote_sql "$old")" | run_sql "$old") || {
      number=$(printf '%s' "$out" | error_number)
      case "$number" in
        'ERROR 3891') die 1 "этот пароль уже заменён раньше и доживает как второй, повторно не меняю" ;;
        *) die 1 "пароль не сменён (${number:-неизвестная ошибка})" ;;
      esac
    }
    login "$old" || die 1 "пароль сменён, но старый перестал работать"
    echo "MySQL: у $user новый пароль, старый пока тоже работает"
    ;;
  verify)
    read_password "новый" new
    require_login "$new" "новый"
    echo "MySQL: вход с новым паролем проходит"
    ;;
  retire)
    read_password "старый" old
    require_login "$old" "старый"
    out=$(printf 'SET ROLE ALL; ALTER USER USER() DISCARD OLD PASSWORD;' | run_sql "$old") ||
      die 1 "старый пароль не отключён ($(printf '%s' "$out" | error_number))"
    code=0
    login "$old" || code=$?
    case "$code" in
      5) echo "MySQL: старый пароль $user отключён, вход с ним не проходит" ;;
      0) die 1 "старый пароль всё ещё работает: похоже, на новый его не меняли" ;;
      *) die 4 "$address перестала отвечать, проверить отключение не удалось" ;;
    esac
    ;;
  *) die 2 "команда: check, change, verify или retire" ;;
esac
