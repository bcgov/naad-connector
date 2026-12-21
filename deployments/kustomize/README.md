# Kubernetes and OpenShift deployments

This directory contains Kustomize manifests for deploying the NAAD Connector and its MariaDB database. Run commands from the repository root unless noted otherwise.

## Layout

| Path | Purpose |
| --- | --- |
| `base/` | Shared application and database resources, persistent volumes, a migration Job, MariaDB's `create-user.sh` initialization script, weekly alert-cleanup CronJob, and log-inspection Pod template. |
| `overlays/local/` | Local Kubernetes settings, including PHPMyAdmin, local image pull policies, and a `ReadWriteOnce` patch for the logs volume. |
| `overlays/openshift/` | OpenShift overlay, including a NetworkPolicy that allows database ingress on TCP `3306`. |
| `overlays/openshift-vault/` | OpenShift overlay with Vault Agent Injector settings for the app, database, migration Job, and alert-cleanup CronJob. |
| `overlays/e2e/` | E2E socket-server resources used for Kubernetes-based integration testing. |
| `custom/` | Git-ignored, environment-specific deployment configuration. Keep it in a secured deployment repository or local workspace; do not commit credentials. |

## Deploy locally

Prerequisites: a working local Kubernetes cluster (for example Docker Desktop Kubernetes or Rancher Desktop), `kubectl` with Kustomize support, and Docker.

1. Select the cluster context you intend to use and confirm it with `kubectl config current-context`.
2. Build the application image:

   ```sh
   composer build
   ```

3. Review the local Kustomize configuration and replace its example credentials with secure local values before applying it. Then deploy:

   ```sh
   kubectl apply -k deployments/kustomize/overlays/local
   ```

   Alternatively, `composer k8s-start` selects the `rancher-desktop` context, builds the image, and applies this overlay.

4. Check the rollout and resources:

   ```sh
   kubectl get pods,statefulsets,jobs,cronjobs,pvc
   ```

PHPMyAdmin is exposed on <http://localhost:31008> by the local overlay. Use the database credentials configured for your environment.

To remove the local deployment:

```sh
kubectl delete -k deployments/kustomize/overlays/local
# or: composer k8s-delete
```

Deleting Kustomize resources can delete their persistent volume claims and permanently remove the database and stored alerts. Back up any data you need before teardown.

## Deploy to OpenShift

The OpenShift overlay is intended to be consumed by an environment-specific deployment configuration (for example, a tenant GitOps repository). The deploying configuration should set the target namespace, image registry/name/tag, and any required replica or environment-specific patches. Example:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - https://github.com/bcgov/naad-connector//deployments/kustomize/overlays/openshift?ref=main
namespace: 1234-prod
images:
  - name: bcgovgdx/naad-app
    newName: <internal-image-registry>/<project>/naad-app
    newTag: <image-tag>
```

For a direct manual deployment, authenticate with `oc`, select the target project, and apply the overlay:

```sh
oc project 1234-prod
oc apply -k deployments/kustomize/overlays/openshift
```

Ensure the image is already available in the configured registry. Configure all destination and database credentials through the platform's approved secret-management process before deployment; do not use example values or commit real secrets. The database-migration Job has Argo CD hook annotations for GitOps deployments.

## Deploy to OpenShift with Vault

The `overlays/openshift-vault/` overlay builds on `overlays/openshift/`. It adds the common Vault Agent Injector annotations to the StatefulSets, migration Job, and alert-cleanup CronJob, enables service-account token mounting for Vault authentication, and configures MariaDB to read its root password from a Vault-injected file. It does not define your project-specific Vault role, service account, secret paths, or secret values. Supply those in a secured environment-specific Kustomize overlay.

The B.C. Government Vault service documentation describes separate production and non-production accounts for eligible Silver and Gold projects. Confirm the correct account and access for your project; project technical leads manage application secrets.


Store sensitive values in Vault, not in Kustomize literals or Kubernetes `Secret` generators. The application can read files mounted under `/vault/secrets`; the filename must match the configuration key (for example, `/vault/secrets/DESTINATION_PASSWORD`). The Vault overlay uses `agent-pre-populate-only`, so injected files are populated when the Pod starts; recreate Pods after rotating a value.

Create a secured, project-specific Kustomize wrapper, for example at `deployments/kustomize/custom/1234-prod/kustomization.yaml`:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ../../overlays/openshift-vault
namespace: 1234-prod
images:
  - name: bcgovgdx/naad-app
    newName: <internal-image-registry>/<project>/naad-app
    newTag: <image-tag>
patches:
  - path: vault-workload-secrets.yaml
    target:
      group: apps
      version: v1
      kind: StatefulSet
      name: naad-socket
```

The following strategic-merge patch shows how to bind the app Pod to its service account and inject one Vault key. Add equivalent patches for the other workloads and only the keys each one needs: the `mariadb` StatefulSet, `database-migration` Job, and `alert-cleanup` CronJob. Job and StatefulSet Pod templates use `.spec.template`; a CronJob uses `.spec.jobTemplate.spec.template`.

```yaml
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: naad-socket
spec:
  template:
    metadata:
      annotations:
        vault.hashicorp.com/role: 1234-prod-vault
        vault.hashicorp.com/agent-inject-secret-DESTINATION_PASSWORD: 1234-prod/prod
        vault.hashicorp.com/agent-inject-file-DESTINATION_PASSWORD: DESTINATION_PASSWORD
        vault.hashicorp.com/agent-inject-template-DESTINATION_PASSWORD: |
          {{- with secret "1234-prod/prod" -}}
          {{- .Data.data.DESTINATION_PASSWORD -}}
          {{- end -}}
    spec:
      serviceAccountName: 1234-prod-vault
```

The example assumes a KV v2 secret at `1234-prod/prod`; update the path, role, and key names to match the Vault configuration for the project. The shared overlay sets `vault.hashicorp.com/namespace: platform-services`. That value identifies the Vault service's Vault namespace; it is separate from the OpenShift project namespace (`1234-prod`) and should only be changed if the platform's Vault configuration requires it.

Review the fully rendered manifests before applying them. Confirm the OpenShift namespace is `1234-prod`, that the Pods reference the intended service account and Vault role, and that no real values or unintended generated Secrets appear in the output. Apply the secured wrapper, not the shared Vault overlay by itself:

```sh
oc project 1234-prod
oc kustomize deployments/kustomize/custom/1234-prod
oc apply -k deployments/kustomize/custom/1234-prod
```

`oc apply -k` does not wait for the migration Job to complete before starting the app StatefulSet. If the app requires the migrated schema at startup, deploy the database, wait for it to be ready, run and wait for the migration Job, then deploy the app.

For Vault service access, setup, and platform-specific guidance, see:

- [Vault Secrets Management](https://digital.gov.bc.ca/technology/cloud/private/products-tools/vault/)
- [Vault Secrets Management Service](https://developer.gov.bc.ca/docs/default/component/platform-developer-docs/docs/secrets-management/vault-secrets-management-service/)
- [Vault Getting Started Guide](https://developer.gov.bc.ca/docs/default/component/platform-developer-docs/docs/secrets-management/vault-getting-started-guide/)

## Resources and lifecycle

- The application runs as a StatefulSet and connects to the NAAD streaming host on TCP `8080`.
- MariaDB runs as a single-replica StatefulSet with persistent storage. The application stores alerts there and uses it to avoid processing duplicate alert IDs.
- MariaDB creates the application database user by running [`create-user.sh`](base/create-user.sh) from the `database-init` ConfigMap mounted at `/docker-entrypoint-initdb.d`. The MariaDB image runs initialization scripts when it initializes an empty data directory; it does not rerun this script just because an existing database Pod restarts. Schema migrations run separately in the `database-migration` Job, and the migration script retries transient failures.
- The `alert-cleanup` CronJob runs weekly and keeps the configured number of recent alerts (`ALERTS_TO_KEEP`, default `100`).
- Application logs are written to the `naad-logs` persistent volume. The base requests `ReadWriteMany`; the local overlay changes this to `ReadWriteOnce` for local clusters that do not support shared access.
- The local overlay includes PHPMyAdmin on NodePort `31008`; it is not included in the OpenShift overlay.
- The OpenShift overlay includes a NetworkPolicy permitting ingress to the database on TCP `3306`. Apply any additional network policies required by your cluster.

Kustomize's `secretGenerator` and `configMapGenerator` in `base/kustomization.yaml` create the app and database configuration resources. The values there are examples for local use, not production credentials. Replace or securely manage them through your deployment workflow.

## Logs and inspection

The app's `LOG_PATH` is a base directory. Logs are written to per-component subdirectories, including:

- `/var/log/app/naad/app/socket-<feed-id>/app.log` for a socket feed.
- `/var/log/app/naad/app/database/app.log` for database and cleanup activity.

The directory is backed by the `naad-logs` PVC. For container output and recent events:

```sh
oc get pods
oc logs <pod-name> -c naad-app
oc describe pod <pod-name>
oc get events --sort-by=.lastTimestamp
```

The application log files are on the PVC rather than necessarily in the container's standard output. To inspect them on OpenShift, an authorized administrator can start the on-demand sidecar Pod:

```sh
oc apply -f deployments/kustomize/base/sidecar.yaml
oc get pod sidecar
```

Open the `sidecar` Pod terminal in the OpenShift console and inspect `/var/log/app/naad/app/` (for example, `socket-1/app.log` or `database/app.log`). Remove the Pod when finished:

```sh
oc delete pod sidecar
```

The sidecar mounts the same log PVC as the application. It is an administrative utility; do not leave it running.

## Troubleshooting

| Symptom | Checks |
| --- | --- |
| Application Pod is not ready or repeatedly restarts | Check `oc describe pod <pod-name>`, Pod events, and the socket log. The liveness probe checks `heartbeat.log`, which is updated by NAAD heartbeat messages; verify NAAD connectivity and feed configuration if it is failing. |
| Database connection or migration errors | Confirm the MariaDB Pod is ready, the `mariadb` Service is available, and database configuration and credentials match. Check MariaDB Pod logs for initialization and user-creation output; inspect the migration Job with `oc get jobs` and `oc logs job/database-migration`. |
| Alerts are received but not delivered | Review the socket log for destination HTTP status and error messages. Verify `DESTINATION_URL`, credentials, network access, and the database record's delivery state. |
| Missing alerts after a socket interruption | Check for heartbeat and repository-fetch errors in the socket log; heartbeat references are used to recover alerts from the NAAD repository. |
| PVC remains pending | Inspect `oc describe pvc <claim-name>` and confirm the cluster has a StorageClass that supports the requested access mode. Local deployments patch logs to `ReadWriteOnce`; the base logs claim requests `ReadWriteMany`. |
| PHPMyAdmin is inaccessible | Confirm the local overlay is deployed and the NodePort `31008` is available. The OpenShift overlay does not deploy PHPMyAdmin. |

Useful commands:

```sh
oc get pods,statefulsets,services,jobs,cronjobs,pvc
oc get events --sort-by=.lastTimestamp
oc logs <pod-name> -c <container-name>
oc describe pvc <claim-name>
```

For application configuration and development test commands, see the [main README](../../README.md).
