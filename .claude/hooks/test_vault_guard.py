#!/usr/bin/env python3
"""Проверка vault_guard.py: сами команды не выполняются, hook только получает их текст.

Запуск: python3 .claude/hooks/test_vault_guard.py
"""
import json
import subprocess
import sys
from pathlib import Path

HOOK = Path(__file__).with_name("vault_guard.py")
SKILL = ".claude/skills/vault-secrets"

CASES = {
    "deny": [
        "vault kv get secret/app/db",
        "vault kv get -mount=secret -field=password app/db",
        "vault read secret/data/app/db",
        "vault read -format=json secret/data/app/db | jq .data",
        "/opt/homebrew/bin/vault kv get secret/app/db",
        "VAULT_ADDR=http://127.0.0.1:8200 vault kv get secret/app/db",
        "cd /tmp && vault kv get secret/app/db",
        "vault status; vault kv get secret/app/db",
        "vault status\nvault kv get secret/app/db",
        "vault kv \\\n  get secret/app/db",
        'vault "kv" get secret/app/db',
        'echo "$(vault kv get -field=password secret/app/db)"',
        "echo `vault read secret/data/app/db`",
        "PASS=$(vault kv get -field=password secret/app/db)",
        'bash -c "vault kv get secret/app/db"',
        "echo 'vault kv get secret/app/db' | bash",
        "docker exec vault-lab vault kv get secret/app/db",
        "if true; then vault kv get secret/app/db; fi",
        "vault unwrap",
        "vault kv metadata get secret/app/db && vault kv get secret/app/db",
        'curl -H "X-Vault-Token: $VAULT_TOKEN" $VAULT_ADDR/v1/secret/data/app/db',
        "curl -s http://127.0.0.1:8200/v1/secret/data/app/db",
        'curl -H "X-Vault-Token: $T" "$URL"',
        'wget -qO- --header "X-Vault-Token: $T" http://127.0.0.1:8200/v1/secret/data/app/db',
        "curl -G -d version=1 $VAULT_ADDR/v1/secret/data/app/db",
        "curl -X GET -d x $VAULT_ADDR/v1/secret/data/app/db",
        "curl $VAULT_ADDR/v1/secret/metadata/app/db $VAULT_ADDR/v1/secret/data/app/db",
        # Блокировка важнее вопроса.
        f"{SKILL}/scripts/create-secret.sh --path app/db; vault kv get secret/app/db",
    ],
    "ask": [
        f"{SKILL}/scripts/create-secret.sh --path app/db",
        f"bash {SKILL}/scripts/create-secret.sh --path app/db",
        f"cd {SKILL}/scripts && ./create-secret.sh --path app/db",
        f"VAULT_AGENT_ENV=~/x.env {SKILL}/scripts/create-secret.sh --path app/db",
        f"grep -o 'x' a.tf | {SKILL}/scripts/create-secret.sh --path app/db --system mysql",
        f"S={SKILL}/scripts/create-secret.sh; $S --path app/db",
        f"cp {SKILL}/scripts/create-secret.sh /tmp/x.sh && /tmp/x.sh --path app/db",
        f"echo '{SKILL}/scripts/create-secret.sh --path app/db' | sh",
        f"{SKILL}/systems/mysql/module.sh change --address 127.0.0.1:3306 --user admin",
        f"{SKILL}/systems/mysql/module.sh retire --address 127.0.0.1:3306 --user admin",
        f"cd {SKILL}/systems/mysql; ./module.sh retire --address 127.0.0.1:3306 --user admin",
        f'{SKILL}/systems/mysql/module.sh "$cmd" --address 127.0.0.1:3306 --user admin',
        f"{SKILL}/systems/mysql/module.sh check --user a && {SKILL}/systems/mysql/module.sh retire --user a",
        f"bash -c '{SKILL}/systems/mysql/module.sh check; {SKILL}/systems/mysql/module.sh retire'",
        f"{SKILL}/systems/postgres/module.sh change --address 127.0.0.1:5432 --user app",
    ],
    "pass": [
        "vault kv metadata get secret/app/db",
        "vault kv metadata get -mount=secret app/db",
        "vault kv list secret/app",
        "vault status",
        "openssl rand -hex 20 | vault kv put -cas=0 secret/app/db password=-",
        "curl $VAULT_ADDR/v1/sys/health",
        'curl -H "X-Vault-Token: $T" $VAULT_ADDR/v1/secret/metadata/app/db',
        'curl -X POST -H "X-Vault-Token: $T" -d @- $VAULT_ADDR/v1/secret/data/app/db',
        "curl --json @- $VAULT_ADDR/v1/secret/data/app/db",
        "curl https://example.com/v1/users",
        "ls -la",
        "git status",
        "terraform validate",
        "terraform fmt -check",
        "cat vault.md",
        "cat read vault read.txt",
        "grep -rn 'vault kv get' docs",
        "grep -rnE 'vault kv get|vault read' docs",
        'git commit -m "docs: explain vault kv get"',
        f"cat {SKILL}/scripts/create-secret.sh",
        f"sed -n '1,20p' {SKILL}/systems/mysql/module.sh",
        f"git add {SKILL}/scripts/create-secret.sh",
        f"printf '%s' x | {SKILL}/systems/mysql/module.sh check --address 127.0.0.1:3306 --user admin",
        f"{SKILL}/systems/mysql/module.sh verify --address 127.0.0.1:3306 --user admin",
        "echo 'незакрытая кавычка",
        "",
    ],
}


def run(raw):
    return subprocess.run([sys.executable, str(HOOK)], input=raw, capture_output=True, text=True)


def decision(command, tool="Bash"):
    result = run(json.dumps({"tool_name": tool, "tool_input": {"command": command}}))
    if result.returncode != 0:
        return f"код {result.returncode}"
    if not result.stdout.strip():
        return "pass"
    answer = json.loads(result.stdout)["hookSpecificOutput"]
    assert answer["hookEventName"] == "PreToolUse" and answer["permissionDecisionReason"]
    return answer["permissionDecision"]


failed = 0
total = 0
for expected, commands in CASES.items():
    for command in commands:
        total += 1
        got = decision(command)
        if got != expected:
            failed += 1
            print(f"НЕВЕРНО  ждали {expected}, получили {got}: {command!r}")

# Непонятный ввод не должен молча пропускать команду.
total += 1
if run("не json").returncode != 2:
    failed += 1
    print("НЕВЕРНО  на непонятный ввод hook должен отвечать кодом 2")

print(f"Проверено: {total}, ошибок: {failed}")
sys.exit(1 if failed else 0)
