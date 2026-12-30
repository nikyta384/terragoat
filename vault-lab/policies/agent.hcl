# Агент: создать новый секрет и узнать, что он есть.
# Нет read (не прочитает), нет update (не перезапишет), нет delete (не удалит).

path "secret/data/*" {
  capabilities = ["create"]
}

path "secret/metadata/*" {
  capabilities = ["read", "list"]
}
