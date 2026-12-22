[![Lifecycle: Experimental](https://img.shields.io/badge/Lifecycle-Experimental-339999)]()
[![Quality Gate Status](https://sonarcloud.io/api/project_badges/measure?project=bcgov_naad-connector&metric=alert_status)](https://sonarcloud.io/summary/new_code?id=bcgov_naad-connector)

# NAAD Connector

## What the NAAD connector service is

The NAAD Connector is a PHP service that maintains a TCP socket connection to the National Alert Aggregation & Dissemination (NAAD) feed. It receives CAP 1.2 alert messages, stores them in MariaDB, and forwards them to a configured destination REST API (currently the NAAD endpoint provided by a WordPress site).

The service also processes NAAD heartbeats. When a heartbeat references alerts that were missed during a disconnect, the connector retrieves those alerts from the NAAD repository and processes them. Persisting alerts allows the service to deduplicate incoming messages and retry destination deliveries.

## Local Development, Testing, and Configuring

### Development environment

The recommended environment is the included dev container. It provides PHP, Composer, MariaDB, and PHPMyAdmin.

1. Install Docker and the VS Code Dev Containers extension.
2. Optionally copy `.devcontainer/sample.override.env` to `.devcontainer/override.env` and set your local destination URL and credentials. Do not commit credentials.
3. In VS Code, run **Dev Containers: Reopen in Container**. The container runs database migrations when it is created.
4. In the container terminal, start the connector:

   ```sh
   php src/start.php
   ```

PHPMyAdmin is available at <http://localhost:8082>. Its local database credentials are configured by `.devcontainer/devcontainer.env` and `.devcontainer/override.env`.

### Tests and code quality

Run these commands from the repository root (or the dev container terminal):

```sh
composer test           # PHPUnit test suite
composer test-coverage  # Coverage summary
composer test-report    # HTML coverage report in coverage/
composer phpcs          # PHP_CodeSniffer
composer phpcbf         # Automatically fix supported coding standard issues
```

### Configuration

The application reads configuration from environment variables. `.devcontainer/devcontainer.env` provides development database and logging defaults; `.devcontainer/override.env` can override them locally. `sample-env` lists the app and database variables used by the deployment configuration.

| Variable | Purpose |
| --- | --- |
| `DESTINATION_URL` | Destination REST API URL. |
| `DESTINATION_USER`, `DESTINATION_PASSWORD` | Credentials for the destination API. |
| `FEED_ID` | Feed identifier; defaults to `1`. Values greater than `1` select the second NAAD streaming and repository hosts. |
| `NAAD_URL`, `NAAD_REPO_URL` | Streaming and repository hosts for feed 1; defaults are provided by the application. |
| `MARIADB_SERVICE_HOST`, `MARIADB_SERVICE_PORT` | MariaDB address; the default port is `3306`. |
| `MARIADB_DATABASE`, `MARIADB_SERVICE_USER`, `MARIADB_SERVICE_PASSWORD` | Database name and application credentials. |
| `LOG_PATH`, `LOG_LEVEL`, `LOG_RETENTION_DAYS` | Log directory, minimum log level, and retention. |
| `ALERTS_TO_KEEP` | Number of recent alerts retained when scheduled cleanup runs; defaults to `100`. |

Required values must be supplied by the environment or as secret files. In deployments, files named for each variable can be mounted under `/vault/secrets` (for example `/vault/secrets/DESTINATION_PASSWORD`); a secret file takes precedence over its environment variable. Keep real credentials out of source control and use the deployment platform's approved secret management.

#### Vault secrets in deployed workloads

The [OpenShift Vault overlay](deployments/kustomize/overlays/openshift-vault/kustomization.yaml) adds Vault Agent Injector annotations to the pod templates for the app, alert-cleanup, database-migration, and MariaDB. The injector writes the requested Vault fields to files in `/vault/secrets`; each workload's pod template must also use the Vault role and service account configured for its OpenShift namespace. The shared overlay provides the common injector settings, while the environment-specific overlay supplies the secret path, role, service account, and requested keys. See the [Kustomize deployment guide](deployments/kustomize/README.md) for an example.

The PHP workloads use [`BaseConfig`](src/Config/BaseConfig.php), which checks `/vault/secrets/<VARIABLE_NAME>` before falling back to the environment variable. For example, `MARIADB_SERVICE_PASSWORD` is read from `/vault/secrets/MARIADB_SERVICE_PASSWORD` when that file exists. Vault-injected files therefore need to use the exact configuration key as their filename; the secret value itself is the file content, not a path stored in an environment variable.

| Workload | Vault files needed | How the workload reads them |
| --- | --- | --- |
| `naad-socket` app StatefulSet | `DESTINATION_URL`, `DESTINATION_USER`, `DESTINATION_PASSWORD`, `MARIADB_SERVICE_USER`, `MARIADB_SERVICE_PASSWORD` | `ApplicationConfig` reads destination credentials; `DatabaseConfig` reads the database service credentials. Both use `BaseConfig` file-first lookup. |
| `alert-cleanup` CronJob | `MARIADB_SERVICE_USER`, `MARIADB_SERVICE_PASSWORD` | `src/alert-cleanup.php` creates a `DatabaseConfig`; `ALERTS_TO_KEEP` and non-secret database settings come from normal configuration. |
| `database-migration` Job | `MARIADB_SERVICE_USER`, `MARIADB_SERVICE_PASSWORD` | `run-migrations.sh` runs Doctrine migrations; [`migrations-db.php`](migrations-db.php) creates a `DatabaseConfig` for the database connection. The migration account needs the database privileges required by the migrations. |
| MariaDB StatefulSet | `MARIADB_ROOT_PASSWORD`, `MARIADB_SERVICE_USER`, `MARIADB_SERVICE_PASSWORD` | The MariaDB entrypoint reads the root password through `MARIADB_ROOT_PASSWORD_FILE`. The [`create-user.sh`](deployments/kustomize/base/create-user.sh) initialization script reads the root and service credentials from `/vault/secrets/<VARIABLE_NAME>` (falling back to environment variables). |

For example, pod-template annotations can map one Vault KV v2 field to the filename PHP expects:

```yaml
vault.hashicorp.com/agent-inject-secret-MARIADB_SERVICE_PASSWORD: 1234-prod/prod
vault.hashicorp.com/agent-inject-file-MARIADB_SERVICE_PASSWORD: MARIADB_SERVICE_PASSWORD
vault.hashicorp.com/agent-inject-template-MARIADB_SERVICE_PASSWORD: |
  {{- with secret "1234-prod/prod" -}}
  {{- .Data.data.MARIADB_SERVICE_PASSWORD -}}
  {{- end -}}
```

This injects the `MARIADB_SERVICE_PASSWORD` field from the example Vault path into `/vault/secrets/MARIADB_SERVICE_PASSWORD`. Use the real path and field names configured for the environment. Apply equivalent secret annotations to each workload that needs the field; the alert-cleanup CronJob uses the nested `jobTemplate.spec.template` pod template.

MariaDB uses a different file-ingestion mechanism from the PHP workloads. The [MariaDB Docker Official Image](https://mariadb.com/docs/server/server-management/automated-mariadb-deployment-and-administration/docker-and-mariadb/mariadb-server-docker-official-image-environment-variables) supports `MARIADB_ROOT_PASSWORD_FILE`; the OpenShift Vault overlay sets it to `/vault/secrets/MARIADB_ROOT_PASSWORD`. The image consumes that root-password file during first-time initialization, and the mounted [`create-user.sh`](deployments/kustomize/base/create-user.sh) script reads the service-user credentials from files. These initialization steps do not change passwords in an existing persistent database; rotate those passwords in MariaDB as well as updating Vault and restarting workloads.

### End-to-end testing

The E2E socket server sends the sample `tests/data/earthquake-1.xml` alert to a connected client. In the dev container, set `NAAD_URL=127.0.0.1` in `.devcontainer/override.env`, rebuild/reopen the container, then start the test server and connector in separate terminals:

```sh
php tests/e2e/start.php
php src/start.php
```

The connector still needs a working database and destination configuration. The E2E server listens on port `8080`, the same port used by the NAAD socket client.

### Project documentation

Run `composer phpdoc` to generate phpDocumentor output under `docs/`. Run `composer phpdoc-view` to open it.

## Flow of system

1. `src/start.php` loads configuration, creates the database and HTTP clients, and starts the NAAD socket connection.
2. `NaadSocketConnection` listens for socket data and passes incoming chunks to `NaadSocketClient`.
3. `NaadSocketClient` assembles and validates CAP XML. It identifies heartbeats, updates the heartbeat file used by the liveness check, and fetches referenced missing alerts from the NAAD repository.
4. New alerts are parsed and inserted into MariaDB. Duplicate alert identifiers are ignored by the database layer.
5. The connector retrieves pending alerts and posts them as JSON to the configured destination API. Successful and failed delivery attempts are recorded so pending alerts can be retried.

For Kubernetes and OpenShift deployment, logging, operational commands, and troubleshooting, see the [Kustomize deployment guide](deployments/kustomize/README.md).
