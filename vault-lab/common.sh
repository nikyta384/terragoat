# Общие настройки стенда. Подключается из других скриптов, сам не запускается.

VAULT_IMAGE="hashicorp/vault:2.2.2"
MYSQL_IMAGE="mysql:8.0.46"
VAULT_CONTAINER="vault-lab"
MYSQL_CONTAINER="vault-lab-mysql"
LAB_LABEL="vault-lab"
LAB_USER="human"
AGENT_ENV="$HOME/.config/vault-lab/agent.env"
TEST_DIR="$HOME/vault-lab-test/terragoat"

export VAULT_ADDR="http://127.0.0.1:8200"
# Чужие настройки Vault из окружения не должны влиять на стенд.
unset VAULT_TOKEN VAULT_NAMESPACE

# Homebrew ставит клиент mysql в стороне от PATH.
if ! command -v mysql >/dev/null && [ -x /opt/homebrew/opt/mysql-client/bin/mysql ]; then
  PATH="/opt/homebrew/opt/mysql-client/bin:$PATH"
fi

die() { echo "Ошибка: $*" >&2; exit 1; }

need() {
  local tool
  for tool in "$@"; do
    command -v "$tool" >/dev/null || die "не установлена программа $tool"
  done
}

need_docker() { docker info >/dev/null 2>&1 || die "Docker не запущен"; }

container_exists() { docker container inspect "$1" >/dev/null 2>&1; }

# Удаляет контейнер, только если его создал стенд.
remove_container() {
  container_exists "$1" || return 0
  [ "$(docker container inspect -f "{{index .Config.Labels \"$LAB_LABEL\"}}" "$1")" = "1" ] ||
    die "контейнер $1 создан не стендом, удалите его сами"
  docker rm -fv "$1" >/dev/null
}
