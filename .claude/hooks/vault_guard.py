#!/usr/bin/env python3
"""Hook PreToolUse: смотрит на команду до запуска.

deny  команда читает значение секрета из Vault
ask   команда скилла vault-secrets создаёт, меняет или отключает пароль
Остальные команды проходят обычную проверку Claude Code.

Это защита от случайности, обойти её можно. Настоящий запрет чтения дают права токена в Vault.
"""
import json
import re
import sys

DENY = (
    "Чтение секретов из Vault запрещено: значение попало бы в чат. "
    "Сведения без значения показывает vault kv metadata get. "
    "Если нужно само значение, его смотрит человек. "
    "Если это только текст для файла, запиши его через Write или Edit."
)
ASK_PREFIX = "Нужно согласие человека."
ASK_SUFFIX = "Без согласия команда не запускается, и ничего не меняется."
ASK_CREATE = "Скилл создаст новый пароль в Vault, а с параметром --system ещё и сменит его в самой системе."
ASK_CHANGE = "Скилл сменит пароль в самой системе."
ASK_RETIRE = "Скилл отключит старый пароль. Приложение уже должно работать с новым."

# Эти программы только показывают или хранят текст, команда внутри него не выполняется.
TEXT_ONLY = {"cat", "head", "tail", "less", "grep", "rg", "sed", "ls", "wc", "diff", "stat", "git", "echo", "printf"}
# А эти выполняют текст, который получили.
RUNS_TEXT = {"sh", "bash", "zsh", "eval", "xargs"}

VAULT_READ = re.compile(r"(?:^|[\s/;&|(])vault\s+(?:-\S+\s+)*(?:kv\s+(?:-\S+\s+)*get|read|unwrap)(?=\s|$|[;&|)])")
HTTP_CLIENT = re.compile(r"(?:^|[\s/;&|(])(?:curl|wget)\s")
VAULT_HTTP = re.compile(r"x-vault-token|vault_addr|vault_token|:8200", re.I)
HTTP_METHOD = re.compile(r"\s(?:-X\s*|--request[ =]|--method=)([A-Za-z]+)")
HTTP_BODY = re.compile(r"\s(?:-d|--data|--data-\w+|--json|--post-data|--post-file)(?=[\s=@])")
HTTP_GET = re.compile(r"\s(?:-G|--get)(?=\s|$)")
HTTP_NO_VALUE = re.compile(r"sys/|auth/|[^/]+/metadata(?:/|$)")
MODULE = re.compile(r"module\.sh(?:\s+(\S+))?")


def split(command):
    """Делит строку на отдельные команды. Знаки внутри кавычек не делят, $( и ` делят."""
    command = command.replace("\\\n", " ")
    parts, current, quote, i = [], "", "", 0
    while i < len(command):
        char = command[i]
        if char == "\\" and quote != "'":
            current += command[i : i + 2]
            i += 2
            continue
        if quote != "'" and (char == "`" or command.startswith("$(", i)):
            parts.append(current)
            # Внутри подстановки кавычки начинаются заново.
            current, quote = "", ""
            i += 1 if char == "`" else 2
            continue
        if char in "'\"" and quote in ("", char):
            quote = "" if quote else char
        if not quote and char in ";&|\n()":
            parts.append(current)
            current = ""
        else:
            current += char
        i += 1
    parts.append(current)
    # Кавычки и \ убираем, чтобы vault "kv" get не отличался от vault kv get.
    return [re.sub(r"[\"'\\]", "", part).strip() for part in parts if part.strip()]


def program(part):
    """Имя программы без пути, присваиваний и служебных слов."""
    for word in part.split():
        if re.match(r"\w+=", word) or word in {"then", "do", "else", "if", "while", "!", "{", "sudo", "env", "time"}:
            continue
        return word.rsplit("/", 1)[-1]
    return ""


def reads_vault(part):
    if VAULT_READ.search(part):
        return True
    if not HTTP_CLIENT.search(part) or not VAULT_HTTP.search(part):
        return False
    method = HTTP_METHOD.search(part)
    if method:
        writes = method[1].upper() != "GET"
    else:
        writes = HTTP_BODY.search(part) and not HTTP_GET.search(part)
    if writes:
        return False
    paths = re.findall(r"/v1/([^\s?]*)", part)
    if not paths:
        return "x-vault-token" in part.lower()
    return any(not HTTP_NO_VALUE.match(path) for path in paths)


def changes_password(part):
    if "create-secret.sh" in part:
        return ASK_CREATE
    commands = [name.rstrip(";&|)") for name in MODULE.findall(part)]
    if "retire" in commands:
        return ASK_RETIRE
    if any(name not in ("check", "verify") for name in commands):
        return ASK_CHANGE
    return None


def decide(command):
    parts = split(command)
    if not any(program(part) in RUNS_TEXT for part in parts):
        parts = [part for part in parts if program(part) not in TEXT_ONLY]
    if any(reads_vault(part) for part in parts):
        return "deny", DENY
    reasons = [reason for reason in map(changes_password, parts) if reason]
    if reasons:
        return "ask", " ".join([ASK_PREFIX, *dict.fromkeys(reasons), ASK_SUFFIX])
    return None


def main():
    try:
        answer = decide(json.load(sys.stdin.buffer)["tool_input"]["command"])
    except Exception as error:  # код 2 останавливает команду, любой другой её пропустил бы
        print(f"vault_guard: не удалось проверить команду ({type(error).__name__})", file=sys.stderr)
        sys.exit(2)
    if answer:
        print(json.dumps({"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": answer[0],
            "permissionDecisionReason": answer[1],
        }}))


if __name__ == "__main__":
    main()
