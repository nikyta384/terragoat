# Пароль в ресурсе Terraform

Обычные `data` и `resource` сохраняют прочитанный пароль в state. Поэтому значение берётся через `ephemeral`, а передаётся в поле с окончанием `_wo` (write-only): такие значения в state и plan не попадают.

## Минимальные версии

| Что | Версия | Почему |
|---|---|---|
| Terraform | 1.11 | Появились поля write-only |
| Провайдер `hashicorp/vault` | 5.0.0 | Появился ephemeral `vault_kv_secret_v2` |
| Провайдер `hashicorp/aws` | 5.89.0 | `password_wo` для `aws_db_instance` есть с 5.88.0, проверка пары с `password_wo_version` с 5.89.0 |

Если в проекте закреплены версии старше, не обновляй их молча: скажи об этом в плане. Переход на новую основную версию провайдера может сломать другой код.

## Пример для базы

```hcl
terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.89.0"
    }
    vault = {
      source  = "hashicorp/vault"
      version = ">= 5.0.0"
    }
  }
}

# Адрес и токен берутся из VAULT_ADDR и VAULT_TOKEN того, кто запускает plan.
provider "vault" {}

ephemeral "vault_kv_secret_v2" "db" {
  mount = "secret"
  name  = "myapp/db"
}

resource "aws_db_instance" "main" {
  identifier          = "myapp"
  engine              = "mysql"
  instance_class      = "db.t3.micro"
  allocated_storage   = 20
  username            = "app"
  password_wo         = ephemeral.vault_kv_secret_v2.db.data.password
  password_wo_version = 1
  skip_final_snapshot = true
}
```

## Что изменить в коде

1. Добавь провайдер и `ephemeral`. Если блок `required_providers` уже есть, дополни его: второй такой блок в модуле запрещён.
2. Замени `password` на `password_wo` и `password_wo_version`.
3. Убери `password` из `ignore_changes`: на новые поля эта строка не действует.
4. Удали переменную со старым значением, если она больше нигде не используется. Проверь также файлы `*.tfvars`.
5. Если пароль передаётся в модуль, у его переменной нужен `ephemeral = true`, а внутри модуля поле `_wo`.

Если у ресурса нет поля `_wo`, остановись и спроси человека: любой другой способ запишет пароль в state.

## Проверка

```bash
terraform init -backend=false
terraform validate
```

`validate` не обращается к Vault, поэтому не покажет ошибку в пути или в имени поля. Сверь их с тем, что напечатал `create-secret.sh`.

## Ручные шаги для отчёта

- Для `plan` и `apply` нужен токен Vault с правом `read` на этот путь. Его задаёт человек или CI, не агент.
- Если ресурс уже развёрнут, первый `apply` ещё раз запишет в базу пароль из Vault. Это то же значение, что уже действует.
- При следующей смене пароля увеличь `password_wo_version`, иначе Terraform не заметит изменения.
- Старые версии state всё ещё содержат старый пароль.
