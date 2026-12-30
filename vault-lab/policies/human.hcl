# Человек: полная работа с секретами стенда, но без настройки самого Vault.

path "secret/data/*" {
  capabilities = ["create", "read", "update", "delete"]
}

# delete здесь убирает секрет со всеми версиями и освобождает путь.
path "secret/metadata/*" {
  capabilities = ["read", "list", "delete"]
}
