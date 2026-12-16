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
