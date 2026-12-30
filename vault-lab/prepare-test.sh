#!/usr/bin/env bash
# Готовит чистую проверку: копия кода вне проекта и MySQL с паролем из этой копии.
# Повторный запуск возвращает копию и базу в исходное состояние. Vault не трогает.
set -euo pipefail
cd "$(dirname "$0")"
. ./common.sh

need docker mysql git python3
need_docker
repo=$(cd .. && pwd)
marker=".git/vault-lab-copy"

if [ -e "$TEST_DIR" ]; then
  [ -f "$TEST_DIR/$marker" ] || die "$TEST_DIR создана не стендом, не трогаю"
  rm -rf "$TEST_DIR"
fi

# Только код и настройки Claude Code. Планы и описание стенда подсказали бы агенту ответ.
mkdir -p "$TEST_DIR"
(cd "$repo" && git ls-files -z -co --exclude-standard -- terraform .claude .gitignore |
  tar --null -T - -cf -) | tar -xf - -C "$TEST_DIR"
git -C "$TEST_DIR" init -q
git -C "$TEST_DIR" add -A
git -C "$TEST_DIR" -c user.name=vault-lab -c user.email=vault-lab@localhost -c commit.gpgsign=false \
  commit -q -m "Test baseline"
touch "$TEST_DIR/$marker"

MYSQL_PASSWORD=$(python3 - "$TEST_DIR/terraform/aws/consts.tf" <<'PY'
import re, sys
block = re.search(r'variable\s+"password"\s*\{(.*?)\n\}', open(sys.argv[1]).read(), re.S)
value = block and re.search(r'^\s*default\s*=\s*"([^"]+)"', block[1], re.M)
print(value[1] if value else "", end="")
PY
)
[ -n "$MYSQL_PASSWORD" ] || die "в копии нет пароля: variable \"password\" в consts.tf"
export MYSQL_PASSWORD

remove_container "$MYSQL_CONTAINER"
# Данные в памяти: база создаётся быстрее и ничего не оставляет на диске.
docker create --name "$MYSQL_CONTAINER" --label "$LAB_LABEL=1" -p 127.0.0.1:3306:3306 \
  --tmpfs /var/lib/mysql -e MYSQL_USER=admin -e MYSQL_PASSWORD -e MYSQL_DATABASE=db1 \
  -e MYSQL_RANDOM_ROOT_PASSWORD=yes "$MYSQL_IMAGE" >/dev/null
# Право временно держать два пароля.
grant=$(mktemp -d)
trap 'rm -rf "$grant"' EXIT
echo "GRANT APPLICATION_PASSWORD_ADMIN ON *.* TO 'admin'@'%';" >"$grant/grant.sql"
chmod 644 "$grant/grant.sql"
docker cp -q "$grant/grant.sql" "$MYSQL_CONTAINER:/docker-entrypoint-initdb.d/grant.sql"
docker start "$MYSQL_CONTAINER" >/dev/null

login() {
  mysql --defaults-extra-file=<(printf '[client]\npassword="%s"\n' "$MYSQL_PASSWORD") \
    --host=127.0.0.1 --port=3306 --user=admin --connect-timeout=2 db1 -e 'SELECT 1' >/dev/null 2>&1
}
ready=no
for _ in $(seq 1 60); do
  if login; then ready=yes; break; fi
  sleep 1
done
[ "$ready" = yes ] || die "вход в MySQL с паролем из копии не прошёл, смотрите: docker logs $MYSQL_CONTAINER"

echo "Готово."
echo "  Копия кода: $TEST_DIR"
echo "  MySQL:      127.0.0.1:3306, пользователь admin, база db1, пароль как в копии"
