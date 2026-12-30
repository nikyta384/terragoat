#!/usr/bin/env bash
# Поднимает и настраивает локальный Vault. Запускать в отдельном терминале: спросит пароль.
#   ./setup.sh             первый запуск
#   ./setup.sh --recreate  удалить стенд вместе с секретами и создать заново
set -euo pipefail
cd "$(dirname "$0")"
. ./common.sh

recreate=no
case "${1:-}" in
  "") ;;
  --recreate) recreate=yes ;;
  *) die "неизвестный параметр $1" ;;
esac

need docker vault jq
need_docker

if container_exists "$VAULT_CONTAINER" && [ "$recreate" = no ]; then
  echo "Vault уже создан, ничего не меняю."
  echo "Создать заново (все секреты в нём пропадут): ./setup.sh --recreate"
  exit 0
fi

echo "Придумайте пароль для входа в Vault (логин: $LAB_USER). Ввод не отображается."
read -rsp "Пароль: " password; echo
read -rsp "Ещё раз: " password2; echo
[ -n "$password" ] || die "пароль пустой"
[ "$password" = "$password2" ] || die "пароли не совпали"

remove_container "$VAULT_CONTAINER"
rm -f "$AGENT_ENV"

# Если что-то сорвётся, недонастроенный Vault не остаётся.
trap 'echo "Настройка не завершена, убираю контейнер." >&2; remove_container "$VAULT_CONTAINER"; rm -f "$AGENT_ENV"' EXIT

# Хранение в памяти: после остановки контейнера данные пропадают.
docker run -d --name "$VAULT_CONTAINER" --label "$LAB_LABEL=1" --cap-add=IPC_LOCK \
  -p 127.0.0.1:8200:8200 \
  -e VAULT_LOCAL_CONFIG='{"storage":{"inmem":{}},"listener":{"tcp":{"address":"0.0.0.0:8200","tls_disable":true}},"ui":true,"disable_mlock":true}' \
  "$VAULT_IMAGE" server >/dev/null

# Код 2 значит «отвечает, но ещё закрыт».
for _ in $(seq 1 30); do
  code=0; vault status >/dev/null 2>&1 || code=$?
  [ "$code" = 2 ] && break
  sleep 1
done
[ "$code" = 2 ] || die "Vault не ответил за 30 секунд"

# Ключ и root-токен живут только в переменных этого скрипта.
# printf, а не <<<: старый bash в macOS для <<< создаёт временный файл.
init=$(vault operator init -key-shares=1 -key-threshold=1 -format=json)
printf '%s' "$init" | jq -rj '.unseal_keys_b64[0]' | vault write sys/unseal key=- >/dev/null
VAULT_TOKEN=$(printf '%s' "$init" | jq -r '.root_token'); export VAULT_TOKEN
unset init

for _ in $(seq 1 30); do
  vault token lookup >/dev/null 2>&1 && break
  sleep 1
done

vault secrets enable -path=secret -version=2 kv >/dev/null
vault policy write agent policies/agent.hcl >/dev/null
vault policy write human policies/human.hcl >/dev/null
vault auth enable userpass >/dev/null
printf '%s' "$password" | vault write "auth/userpass/users/$LAB_USER" password=- token_policies=human >/dev/null
unset password password2

# orphan: иначе токен исчезнет вместе с root-токеном.
agent_token=$(vault token create -orphan -policy=agent -display-name=agent -ttl=768h -field=token)
mkdir -p "$(dirname "$AGENT_ENV")"
(umask 077; printf 'VAULT_ADDR=%s\nVAULT_TOKEN=%s\n' "$VAULT_ADDR" "$agent_token" >"$AGENT_ENV")

vault token revoke -self >/dev/null
if vault token lookup >/dev/null 2>&1; then die "root-токен не отозван"; fi
unset VAULT_TOKEN

trap - EXIT
echo "Готово."
echo "  Веб-интерфейс: $VAULT_ADDR (способ входа Userpass, логин $LAB_USER)"
echo "  Токен агента:  $AGENT_ENV (действует 32 дня)"
echo "  Root-токен отозван, ключ распечатывания не сохранён."
