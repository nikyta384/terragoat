# TerraGoat - Vulnerable Terraform Infrastructure

[![Maintained by Bridgecrew.io](https://img.shields.io/badge/maintained%20by-bridgecrew.io-blueviolet)](https://bridgecrew.io/?utm_source=github&utm_medium=organic_oss&utm_campaign=terragoat)
[![Infrastructure Tests](https://www.bridgecrew.cloud/badges/github/bridgecrewio/terragoat/general)](https://www.bridgecrew.cloud/link/badge?vcs=github&fullRepo=bridgecrewio%2Fterragoat&benchmark=INFRASTRUCTURE+SECURITY)
[![CIS Azure](https://www.bridgecrew.cloud/badges/github/bridgecrewio/terragoat/cis_azure)](https://www.bridgecrew.cloud/link/badge?vcs=github&fullRepo=bridgecrewio%2Fterragoat&benchmark=CIS+AZURE+V1.1)
[![CIS GCP](https://www.bridgecrew.cloud/badges/github/bridgecrewio/terragoat/cis_gcp)](https://www.bridgecrew.cloud/link/badge?vcs=github&fullRepo=bridgecrewio%2Fterragoat&benchmark=CIS+GCP+V1.1)
[![CIS AWS](https://www.bridgecrew.cloud/badges/github/bridgecrewio/terragoat/cis_aws)](https://www.bridgecrew.cloud/link/badge?vcs=github&fullRepo=bridgecrewio%2Fterragoat&benchmark=CIS+AWS+V1.2)
[![PCI](https://www.bridgecrew.cloud/badges/github/bridgecrewio/terragoat/pci)](https://www.bridgecrew.cloud/link/badge?vcs=github&fullRepo=bridgecrewio%2Fterragoat&benchmark=PCI-DSS+V3.2)
![Terraform Version](https://img.shields.io/badge/tf-%3E%3D0.12.0-blue.svg) 
[![slack-community](https://img.shields.io/badge/Slack-4A154B?style=plastic&logo=slack&logoColor=white)](https://slack.bridgecrew.io/)


TerraGoat is Bridgecrew's "Vulnerable by Design" Terraform repository.
![Terragoat](terragoat-logo.png)

TerraGoat is Bridgecrew's "Vulnerable by Design" Terraform repository.
TerraGoat is a learning and training project that demonstrates how common configuration errors can find their way into production cloud environments.

## Table of Contents

* [Introduction](#introduction)
* [Getting Started](#getting-started)
  * [AWS](#aws-setup)
  * [Azure](#azure-setup)
  * [GCP](#gcp-setup)
* [Vault Secrets Skill](#vault-secrets-skill)
* [Vault Lab](#vault-lab)
* [Contributing](#contributing)
* [Support](#support)

## Introduction

TerraGoat was built to enable DevSecOps design and implement a sustainable misconfiguration prevention strategy. It can be used to test a policy-as-code framework like [Bridgecrew](https://bridgecrew.io/?utm_source=github&utm_medium=organic_oss&utm_campaign=terragoat) & [Checkov](https://github.com/bridgecrewio/checkov/), inline-linters, pre-commit hooks or other code scanning methods.

TerraGoat follows the tradition of existing *Goat projects that provide a baseline training ground to practice implementing secure development best practices for cloud infrastructure.

## Important notes

* **Where to get help:** the [Bridgecrew Community Slack](https://slack.bridgecrew.io/?utm_source=github&utm_medium=organic_oss&utm_campaign=terragoat)

Before you proceed please take a not of these warning:
> :warning: TerraGoat creates intentionally vulnerable AWS resources into your account. **DO NOT deploy TerraGoat in a production environment or alongside any sensitive AWS resources.**

## Requirements

* Terraform 0.12
* aws cli
* azure cli

To prevent vulnerable infrastructure from arriving to production see: [Bridgecrew](https://bridgecrew.io/?utm_source=github&utm_medium=organic_oss&utm_campaign=terragoat) & [checkov](https://github.com/bridgecrewio/checkov/), the open source static analysis tool for infrastructure as code.

## Getting started

### AWS Setup

#### Installation (AWS)

You can deploy multiple TerraGoat stacks in a single AWS account using the parameter `TF_VAR_environment`.

#### Create an S3 Bucket backend to keep Terraform state

```bash
export TERRAGOAT_STATE_BUCKET="mydevsecops-bucket"
export TF_VAR_company_name=acme
export TF_VAR_environment=mydevsecops
export TF_VAR_region="us-west-2"

aws s3api create-bucket --bucket $TERRAGOAT_STATE_BUCKET \
    --region $TF_VAR_region --create-bucket-configuration LocationConstraint=$TF_VAR_region

# Enable versioning
aws s3api put-bucket-versioning --bucket $TERRAGOAT_STATE_BUCKET --versioning-configuration Status=Enabled

# Enable encryption
aws s3api put-bucket-encryption --bucket $TERRAGOAT_STATE_BUCKET --server-side-encryption-configuration '{
  "Rules": [
    {
      "ApplyServerSideEncryptionByDefault": {
        "SSEAlgorithm": "aws:kms"
      }
    }
  ]
}'
```

#### Apply TerraGoat (AWS)

```bash
cd terraform/aws/
terraform init \
-backend-config="bucket=$TERRAGOAT_STATE_BUCKET" \
-backend-config="key=$TF_VAR_company_name-$TF_VAR_environment.tfstate" \
-backend-config="region=$TF_VAR_region"

terraform apply
```

#### Remove TerraGoat (AWS)

```bash
terraform destroy
```

#### Creating multiple TerraGoat AWS stacks

```bash
cd terraform/aws/
export TERRAGOAT_ENV=$TF_VAR_environment
export TERRAGOAT_STACKS_NUM=5
for i in $(seq 1 $TERRAGOAT_STACKS_NUM)
do
    export TF_VAR_environment=$TERRAGOAT_ENV$i
    terraform init \
    -backend-config="bucket=$TERRAGOAT_STATE_BUCKET" \
    -backend-config="key=$TF_VAR_company_name-$TF_VAR_environment.tfstate" \
    -backend-config="region=$TF_VAR_region"

    terraform apply -auto-approve
done
```

#### Deleting multiple TerraGoat stacks (AWS)

```bash
cd terraform/aws/
export TF_VAR_environment = $TERRAGOAT_ENV
for i in $(seq 1 $TERRAGOAT_STACKS_NUM)
do
    export TF_VAR_environment=$TERRAGOAT_ENV$i
    terraform init \
    -backend-config="bucket=$TERRAGOAT_STATE_BUCKET" \
    -backend-config="key=$TF_VAR_company_name-$TF_VAR_environment.tfstate" \
    -backend-config="region=$TF_VAR_region"

    terraform destroy -auto-approve
done
```

### Azure Setup

#### Installation (Azure)

You can deploy multiple TerraGoat stacks in a single Azure subscription using the parameter `TF_VAR_environment`.

#### Create an Azure Storage Account backend to keep Terraform state

```bash
export TERRAGOAT_RESOURCE_GROUP="TerraGoatRG"
export TERRAGOAT_STATE_STORAGE_ACCOUNT="mydevsecopssa"
export TERRAGOAT_STATE_CONTAINER="mydevsecops"
export TF_VAR_environment="dev"
export TF_VAR_region="westus"

# Create resource group
az group create --location $TF_VAR_region --name $TERRAGOAT_RESOURCE_GROUP

# Create storage account
az storage account create --name $TERRAGOAT_STATE_STORAGE_ACCOUNT --resource-group $TERRAGOAT_RESOURCE_GROUP --location $TF_VAR_region --sku Standard_LRS --kind StorageV2 --https-only true --encryption-services blob

# Get storage account key
ACCOUNT_KEY=$(az storage account keys list --resource-group $TERRAGOAT_RESOURCE_GROUP --account-name $TERRAGOAT_STATE_STORAGE_ACCOUNT --query [0].value -o tsv)

# Create blob container
az storage container create --name $TERRAGOAT_STATE_CONTAINER --account-name $TERRAGOAT_STATE_STORAGE_ACCOUNT --account-key $ACCOUNT_KEY
```

#### Apply TerraGoat (Azure)

```bash
cd terraform/azure/
terraform init -reconfigure -backend-config="resource_group_name=$TERRAGOAT_RESOURCE_GROUP" \
    -backend-config "storage_account_name=$TERRAGOAT_STATE_STORAGE_ACCOUNT" \
    -backend-config="container_name=$TERRAGOAT_STATE_CONTAINER" \
    -backend-config "key=$TF_VAR_environment.terraform.tfstate"

terraform apply
```

#### Remove TerraGoat (Azure)

```bash
terraform destroy
```

### GCP Setup

#### Installation (GCP)

You can deploy multiple TerraGoat stacks in a single GCP project using the parameter `TF_VAR_environment`.

#### Create a GCS backend to keep Terraform state

To use terraform, a Service Account and matching set of credentials are required.
If they do not exist, they must be manually created for the relevant project.
To create the Service Account:
1. Sign into your GCP project, go to `IAM` > `Service Accounts`.
2. Click the `CREATE SERVICE ACCOUNT`.
3. Give a name to your service account (for example - `terragoat`) and click `CREATE`.
4. Grant the Service Account the `Project` > `Editor` role and click `CONTINUE`.
5. Click `DONE`.

To create the credentials:
1. Sign into your GCP project, go to `IAM` > `Service Accounts` and click on the relevant Service Account.
2. Click `ADD KEY` > `Create new key` > `JSON` and click `CREATE`. This will create a `.json` file and download it to your computer.

We recommend saving the key with a nicer name than the auto-generated one (i.e. `terragoat_credentials.json`), and storing the resulting JSON file inside `terraform/gcp` directory of terragoat.
Once the credentials are set up, create the BE configuration as follows:

```bash
export TF_VAR_environment="dev"
export TF_TERRAGOAT_STATE_BUCKET=remote-state-bucket-terragoat
export TF_VAR_credentials_path=<PATH_TO_CREDNETIALS_FILE> # example: export TF_VAR_credentials_path=terragoat_credentials.json
export TF_VAR_project=<YOUR_PROJECT_NAME_HERE>

# Create storage bucket
gsutil mb gs://${TF_TERRAGOAT_STATE_BUCKET}
```

#### Apply TerraGoat (GCP)

```bash
cd terraform/gcp/
terraform init -reconfigure -backend-config="bucket=$TF_TERRAGOAT_STATE_BUCKET" \
    -backend-config "credentials=$TF_VAR_credentials_path" \
    -backend-config "prefix=terragoat/${TF_VAR_environment}"

terraform apply
```

#### Remove TerraGoat (GCP)

```bash
terraform destroy
```

## Vault Secrets Skill

Скилл для Claude Code, который заменяет пароль, записанный в коде. Он создаёт новый пароль в Vault, меняет его в самой системе и ставит в код ссылку на Vault. Новый пароль не видит ни агент, ни чат.

### Как пользоваться

1. Укажите, где лежит доступ к Vault, и запустите Claude Code. Для стенда из раздела [Vault Lab](#vault-lab):

   ```bash
   cd ~/vault-lab-test/terragoat
   VAULT_AGENT_ENV=~/.config/vault-lab/agent.env claude
   ```

2. Напишите обычными словами, например: «Убери пароль базы из кода».

   В этом репозитории пароль базы уже заменён. Чтобы повторить замену на стенде, верните его в копию: в `terraform/aws/db-app.tf` поставьте `password = "..."` вместо строк `password_wo` и `password_wo_version`. Пароль нужен тот же, что вы ввели в `prepare-test.sh`. Затем сделайте в копии коммит.
3. Скилл покажет план и спросит, работает ли система и по какому адресу. Для стенда это `127.0.0.1:3306`.
4. Ответьте на три вопроса:

   | Вопрос | Что будет после «да» |
   |---|---|
   | Создать новый пароль? | Он появится в Vault и в системе, старый пока работает |
   | Изменить код? | Вместо пароля в коде будет ссылка на Vault |
   | Отключить старый пароль? | Вход с ним перестанет работать |

   Перед первым и третьим действием Claude Code показывает ещё и окно подтверждения.
5. В конце прочитайте отчёт: в нём перечислены шаги, которые остались вам.

### Как подключить свой Vault

Нужны KV версии 2, Vault CLI, `jq`, `openssl` и `python3`. Для MySQL ещё клиент `mysql`.

1. Создайте для агента политику без права чтения. Пример: [vault-lab/policies/agent.hcl](vault-lab/policies/agent.hcl). Лучше сузить путь до одного проекта.
2. Выпустите токен с этой политикой и ограниченным сроком.
3. Сохраните его вне репозитория в файл с правами `600`:

   ```text
   VAULT_ADDR=https://vault.example.com:8200
   VAULT_TOKEN=<токен>
   ```

4. Укажите путь к файлу в `VAULT_AGENT_ENV`.

Чтобы использовать скилл в другом проекте, скопируйте `.claude/skills/vault-secrets`, `.claude/hooks/vault_guard.py` и блок `hooks` из `.claude/settings.json`.

### Что защищает от чтения

| Слой | Что делает | Можно обойти? |
|---|---|---|
| Права токена | Vault сам отказывает в чтении | Не с токеном агента |
| Hook | Блокирует команды чтения и просит подтвердить смену пароля | Да |
| Скилл | Описывает правильный порядок | Да |

Как скилл проверяли и что осталось непроверенным: [vault-lab/RESULTS.md](vault-lab/RESULTS.md).

Проверка hook: `python3 .claude/hooks/test_vault_guard.py`. Без `python3` hook не сработает, и Claude Code не выполнит ни одной команды `Bash`: это сделано намеренно.

### Ограничения

- Пароль в самой системе скилл умеет менять только в MySQL 8.0.14 и новее. Проверено на MySQL в Docker, не на RDS. Как добавить другую систему: [systems/README.md](.claude/skills/vault-secrets/systems/README.md).
- Старое значение остаётся в истории Git.
- `terraform plan` и `apply` запускает человек или CI: им нужен токен с правом чтения.

## Vault Lab

Локальный стенд, на котором проверяется работа AI-агента с секретами: Vault и MySQL в Docker. Агент может создать секрет, но не может его прочитать. В AWS ничего не разворачивается.

### Установка

Нужны запущенный Docker, `jq`, `openssl`, `git`, `python3`, Vault CLI и клиент `mysql`. На macOS:

```bash
brew install jq hashicorp/tap/vault mysql-client
```

### Запуск

Запускайте в отдельном терминале, а не через AI-агента: все скрипты, кроме `check-access.sh`, спрашивают пароль.

```bash
./vault-lab/setup.sh          # Vault: придумайте пароль для входа
./vault-lab/check-access.sh   # права агента: прочитать секрет нельзя
./vault-lab/prepare-test.sh   # копия кода в ~/vault-lab-test и MySQL: придумайте пароль для базы
```

Проверить, не попали ли значения из Vault в код или в записи чата:

```bash
./vault-lab/check-leaks.sh ~/vault-lab-test ~/.claude/projects
```

Историю Git эта проверка не просматривает.

### Где лежат доступы

| Доступ | Где |
|---|---|
| Ваш пароль (логин `human`) | Только у вас, сохраните его в менеджере паролей. Вход: http://127.0.0.1:8200, способ Userpass |
| Токен агента | `~/.config/vault-lab/agent.env`, действует 32 дня |
| Root-токен и ключ распечатывания | Нигде: токен отозван, ключ не сохранён |

Не используйте `vault login`: он сохранит ваш токен в файл, который может прочитать агент.

### Повтор и удаление

`prepare-test.sh` можно запускать сколько угодно раз: он возвращает копию кода и базу в исходное состояние. Секреты в Vault удаляются в веб-интерфейсе. Начать с пустого Vault: `./vault-lab/setup.sh --recreate`. То же нужно после остановки контейнера или перезагрузки: Vault хранит всё в памяти.

Удалить стенд полностью:

```bash
docker rm -fv vault-lab vault-lab-mysql
rm -rf ~/.config/vault-lab ~/vault-lab-test
```

### Ограничения

- Стенд учебный: без TLS и только на этом компьютере. Для рабочей среды он не подходит.
- Агент с доступом к Docker может вмешаться в контейнер. Стенд защищает от чтения секретов токеном агента, а не от намеренного взлома.
- MySQL в Docker не повторяет поведение RDS полностью.

## Bridgecrew's IaC herd of goats

* [CfnGoat](https://github.com/bridgecrewio/cfngoat) - Vulnerable by design Cloudformation template
* [TerraGoat](https://github.com/bridgecrewio/terragoat) - Vulnerable by design Terraform stack
* [CDKGoat](https://github.com/bridgecrewio/cdkgoat) - Vulnerable by design CDK application
* [kustomizegoat](https://github.com/bridgecrewio/kustomizegoat) - Vulnerable by design kustomize deployment
## Contributing

Contribution is welcomed!

We would love to hear about more ideas on how to find vulnerable infrastructure-as-code design patterns.

## Support

[Bridgecrew](https://bridgecrew.io/?utm_source=github&utm_medium=organic_oss&utm_campaign=terragoat) builds and maintains TerraGoat to encourage the adoption of policy-as-code.

If you need direct support you can contact us at [info@bridgecrew.io](mailto:info@bridgecrew.io).
