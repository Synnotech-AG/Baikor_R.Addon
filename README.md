# Baikor_R.Addon

Deploy [Baikor_R](https://github.com/Synnotech-AG/Baikor_R) on CIVITAS/CORE
using the platform's Keycloak realm and ingress.

## Installation

**[Install Baikor_R on an existing Core platform](docs/INSTALLATION.md)**

Bring a PostgreSQL server with PostGIS and TLS. The guide walks you through
creating the database, connecting the addon and signing in for the first time.
Each addon release pins its own app image and Helm chart.

- [Example inventory](examples/customer-inventory.yml)
- [Update an existing installation](#update)
- [Windows 11 lab setup](docs/windows-core-1.6-first-install.md) for a local
  test cluster with WSL2, Docker Desktop and Core 1.6.0 (German)

## Configuration

Core loads [the addon defaults](default_inventory.yml) automatically.
Merge overrides under `all.children.controller.vars.inv_addons.baikor_r`.

- **Storage** — The app needs a 1 GiB ReadWriteOnce volume. If your cluster
  has no default StorageClass, set `helm_values.dataProtection.persistence.storageClassName`.
- **Networking** — Allow DNS and PostgreSQL from both the app and the migration
  job. The job runs before Helm creates the app's NetworkPolicy. Allow the app
  to reach Keycloak over HTTPS.
- **TLS** — For a private Keycloak CA, set Core's `inv_k8s.ingress.ca_path`
  to the CA bundle on the controller. Use `database.ca_secret` for the
  PostgreSQL CA. Both app and migration connections default to `VerifyFull`
  and skip GSS negotiation to [avoid a Kerberos crash on Alpine](docs/REVIEW_STATUS.md#exit-139-during-postgresql-connection-setup).

### Local Core database

Core's `central-db` service can be reached from inside Kubernetes. Its server
certificate must cover `central-db.<namespace>.svc.cluster.local`. Put only
the public CA bundle in `baikor-database-ca`. In a local Core lab this is
`local_deployment/.ssl/civitas.crt`.

<details>
<summary>Set up TLS on a fresh Core lab database</summary>

This example uses Core's local `selfsigned-ca` issuer and the `tst` environment.
It restarts the database pods. If your server already has a managed
certificate, check the DNS names with your DBA before making any changes.

```bash
kubectl apply -f - <<'YAML'
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: central-db-tls
  namespace: tst-database-stack
spec:
  secretName: central-db-tls
  issuerRef:
    name: selfsigned-ca
    kind: ClusterIssuer
  dnsNames:
    - central-db
    - central-db.tst-database-stack
    - central-db.tst-database-stack.svc
    - central-db.tst-database-stack.svc.cluster.local
YAML

kubectl -n tst-database-stack wait --for=condition=Ready \
  certificate/central-db-tls --timeout=180s
kubectl -n tst-database-stack patch postgresql central-db --type=merge \
  -p '{"spec":{"tls":{"secretName":"central-db-tls"}}}'
kubectl -n tst-database-stack get pods -l cluster-name=central-db \
  -o 'custom-columns=NAME:.metadata.name,READY:.status.containerStatuses[*].ready,TLS:.spec.volumes[*].secret.secretName' -w
```

Wait until **both** pods show `true` and `central-db-tls`. Stop watching with
Ctrl+C, then continue with [database setup](docs/INSTALLATION.md#2-create-the-database).

</details>

### Ingress or Gateway API

Core 1.6.0 requires `enable_gateway: false`. On Core 1.7.x with Gateway API
configured, switch routing by setting both flags together.

```yaml
inv_addons:
    baikor_r:
        enable_ingress: false
        enable_gateway: true
```

### Application environment and Helm overrides

The addon maps the Core `ENVIRONMENT` value to ASP.NET's canonical names:

| Core value (case-insensitive) | ASP.NET environment |
| --- | --- |
| `dev`, `development`, `local` | `Development` |
| `tst`, `test`, `testing`, `stg`, `stage`, `staging`, `qa` | `Staging` |
| Production names, empty values and unrecognized values | `Production` |

Authentication remains explicitly enabled by the addon in every environment.
Use `inv_addons.baikor_r.helm_values` for deliberate chart overrides.

The pinned chart configures the Baikor Ingress with a `32k` response-header
buffer and `8` proxy buffers for ingress-nginx. These defaults allow the OIDC
sign-in response cookies without changing the controller's global configuration.
Override them under `inv_addons.baikor_r.helm_values.ingress.annotations` when
needed. Other controllers need equivalent response-header settings; remove
individual nginx annotations with YAML `null`, or the entire map with
`ingress.annotations: null`. An empty map retains the chart defaults.

For example:

```yaml
inv_addons:
    baikor_r:
        helm_values:
            aspnetCore:
                environment: Staging
            migrations:
                resources:
                    requests:
                        cpu: 100m
                        memory: 256Mi
                    limits:
                        cpu: 1000m
                        memory: 512Mi
```

The chart sets requests and limits separately for the application and migration
Job. An optional `networkPolicy` restricts application traffic when explicitly
enabled; configure its rules for your platform's ingress, DNS, database and
Keycloak paths. See the application's
[Helm security guide](https://github.com/Synnotech-AG/Baikor_R/blob/main/docs/HELM_SECURITY.md)
for defaults, examples and migration-Job coverage.

### Registries

Use the checked-out addon's [software references](vars/software_references.yml)
to check which image and chart your release needs. Under
`software.addon_baikor_r.baikor_r`, the image uses `registry`, `repository`
and `tag`. Helm uses `helm_chart_reference` and `helm_chart_version`. Both
packages are public on GHCR.

When Core uses a private registry, the addon inherits that mirror for the
application and migration image. Make the pinned image available there or
configure `inv_addons.baikor_r.image_registry`. Set `inherit_core: false`
to pull directly from GHCR if your site permits it. The controller still
needs access to the OCI chart. New releases require an explicit [update](#update).

## Optional Geoportal Publication

Publication is disabled by default. When enabled, sanitized database views expose
only **Approved** and **Active** construction sites. Contacts, attachments and
metadata remain private; diversion and communication text become public.

Before setting `publication.enable: true`, obtain and record
both **business approval** from the responsible data owner and a **privacy review
of the published free-text fields**. Review representative titles, area names,
diversion and communication text for personal data, internal information and
content that is not approved for unrestricted public access. Removing structured
contact fields does not anonymize text entered by users. Record the approver,
date, reviewed scope and any required editorial rules; repeat the review when
public fields or their intended use change. A successful technical test does
not constitute either approval. Keep publication disabled until both are complete.

Complete the base installation first. Enable Core GeoServer, verify the
`geoserver-geoserver` Secret in `inv_gd.ns_name` and approve the workspace
and WMS/WFS access rules. GeoServer must reach PostgreSQL and trust its CA.
For Core 1.6.0, configure [JNDI](#existing-jdbc-datasource-jndi) before deployment.

Have the DBA create a separate, unprivileged login without role memberships
and grant read access only to the two publication views. In `psql`, connected
to `baikor_r`, run the following once for a new login.

```sql
CREATE ROLE baikor_r_publisher LOGIN;
\password baikor_r_publisher
GRANT CONNECT ON DATABASE baikor_r TO baikor_r_publisher;
GRANT USAGE ON SCHEMA public, baikor TO baikor_r_publisher;
GRANT SELECT ON baikor.public_construction_sites,
  baikor.public_construction_site_areas TO baikor_r_publisher;
```

Store its `username` and `password` in `database.publication_secret`
(default `baikor-publisher`) in `database.namespace`. Verify that this login
can read both views and cannot read base tables. Reapply the view grants
after migrations that recreate the views.

Enable publication in the Core inventory and rerun the addon playbook.
The optional Masterportal export also requires `inv_gd.portal_backend.enable`.

```yaml
inv_addons:
    baikor_r:
        publication:
            enable: true
            workspace: ds_open_data
            datastore: baikor-r
            masterportal:
                enable: true
                export_directory: /secure/operator/baikor-portal-export
```

The addon creates its GeoServer datastore, feature types and style. It exports a
Masterportal merge tool but does not overwrite your shared portal:

```shell
node /secure/operator/baikor-portal-export/configure-masterportal.cjs \
  /operator/portal/config.json /operator/portal/services.json
```

Review and deploy the resulting portal changes through your existing
portal workflow.

### Existing JDBC datasource (JNDI)

Set `publication.jndi_reference: java:comp/env/jdbc/baikor` to use an existing
operator-managed GeoServer datasource. The default is empty (direct PostGIS).
The addon then sends only `dbtype: postgis`, `jndiReferenceName` and `schema: baikor`
as connection parameters for both datastore creation and updates. It still reads
the publisher Secret. The DBA manages the grants for both connection types.

Core 1.6.0's GeoServer 2.28.0 / GeoTools 34.0 has
[GEOT-7625](https://github.com/geotools/geotools/commit/5ed80fe90ae1995cf04b14048fbb9ae5c35f926a):
the direct datastore passes the SSL enum name incorrectly to PostgreSQL JDBC.
JNDI avoids that URL construction without changing the shared GeoServer image.
Before enabling this mode, provision the datasource through
Core's GeoServer JNDI configuration, using the Baikor database and publisher login.
Its JDBC URL must include `sslmode=verify-full`, a certificate-matching hostname,
and `sslrootcert` pointing to a readable mounted PostgreSQL CA bundle (or an
equivalent verified CA setup). The addon does not install the datasource or CA,
and `database.ca_secret` does not automatically mount that CA into GeoServer.
The preflight validates the reference's format; datasource availability and TLS
are verified when GeoServer opens the published feature types.

## Native email imports

Users with the `baikor_admin` role configure the mailbox under **Import →
Email import → Settings**, including while import is active. They can test the
connection, check the saved mailbox immediately and see processed ZIP files
with a completion time and success or failure. The settings and history are
visible only to these administrators. Baikor's built-in worker processes new ZIP
attachments without a Node-RED flow or a special Keycloak import user.

### Application encryption

The addon provisions a persistent 32-byte application encryption key automatically.
A new installation uses the Kubernetes Secret `baikor-r-encryption` in the
application namespace. Baikor protects the mailbox password and future stored
credentials for their respective purposes with this root key. Back up the Secret
with the database. All app deployments that read or write encrypted data in
that database must use the same key.

Upgrades preserve the exact bytes of an existing mail encryption key.
The addon copies the default `baikor-r-mail-encryption` key to the new Secret
and retains the legacy Secret. A custom Secret reference inherited from the
existing Deployment or inventory stays in use when it contains a valid key.
If the previous release referenced a missing Secret, the addon verifies the new
application against the database before restoring that legacy reference with
the same bytes. For an operator-managed Secret,
specify its name under `encryption.secret`. The `key` field's string value is
the base64 encoding of 32 cryptographically random bytes.

```yaml
inv_addons:
    baikor_r:
        encryption:
            secret: my-existing-baikor-key
        mail_imports:
            worker_enabled: true
```

The playbook verifies the rolled-out Deployment and its ready pods. Each
application process checks the actual key against the provisioned fingerprint
and decrypts any previously saved mailbox password before becoming ready.
A missing reference, stale release, invalid key or conflicting keys fails the
deployment. A fresh installation starts with mail disabled.

#### Platform-managed encryption Secret

If cluster policy prevents the addon from creating Secrets, a platform
administrator can provision the reference printed by Ansible and rerun the
usual addon setup. The default name is `baikor-r-encryption` and the field is
`key`. With a custom inventory or Helm reference, use that exact name and
field. The addon still needs permission to read the Secret and verify the
rollout.

On a first installation with no existing key, saved credential or previous key
fingerprint, set the values below to your Core Kubernetes context and
`inv_addons.baikor_r.ns_name`. Run this from a Bash shell with a kubeconfig
that can create Secrets in that namespace. The command creates a Secret once
and leaves an existing Secret intact.

```bash
(
  set -eu
  context='YOUR-CORE-CONTEXT'
  namespace='YOUR-BAIKOR-NAMESPACE'
  name='baikor-r-encryption'
  field='key'
  umask 077
  key_file=$(mktemp)
  trap 'rm -f -- "$key_file"' EXIT
  python3 -c 'import secrets, base64, sys; sys.stdout.buffer.write(base64.b64encode(secrets.token_bytes(32)))' > "$key_file"
  kubectl --context "$context" --namespace "$namespace" create secret generic "$name" --from-file="$field=$key_file"
)
```

The file contains the base64 encoding of 32 random bytes without a trailing
newline. Kubernetes applies its own storage encoding. When an earlier Secret,
credential or fingerprint exists, supply the **original** bytes from that
Secret or its backup in this same format. If the requested reference is a
legacy alias, copy the already verified application key. Back up the Secret
with the database.

Older releases could use a different Secret reference through a Helm
override, or start a pod before its optional key was present.
If a referenced Secret already exists but its selected field is missing or
invalid, the upgrade stops. Have the Secret's
owner restore the original key into the field named in the error, preserving
the other fields. Check both the previous Deployment's `MailImports__EncryptionKey`
reference and the inventory's `mailImports.encryption.existingSecret` override,
then run the addon again.

#### Failed-upgrade recovery

If the first upgrade fails because a saved credential cannot be decrypted,
locate the original encryption Secret in the cluster or its backup. Use
`helm history` to identify the last working release. If Helm installed the
failed revision, roll back to that working revision before restoring any
Secret bytes. This removes the failed candidate's expected fingerprint.
Restore the original bytes in both the previous release's Secret and the
application Secret named by the addon, then rerun the playbook. If a key goes
missing after a successful upgrade, restore the backed-up key to the configured
Secret and rerun the playbook. The database alone cannot recover a lost key.

### Mailbox connectivity and cutover

TLS verification is mandatory. Optional NetworkPolicy installations must explicitly
allow their IMAP destination and DNS. On first activation or when switching to
a different mailbox, Baikor starts with new mail. Turning import off and back
on for the same mailbox preserves its position.

For an existing mail workflow, follow the application's [mail setup and cutover
guide](https://github.com/Synnotech-AG/Baikor_R/blob/main/docs/MAIL_IMPORTS.md).
Quiesce the dedicated workflow, preserve all completed ledger hashes with the
provided migration tool, securely transfer settings, then enable native imports
and verify a new message. Retain the old ledger/PVC for rollback and preserve
unrelated workflows. The addon never deletes operator-owned Node-RED resources.
Disabling `imports.service_account.enable` skips further management of the existing
Keycloak client and Secret. Once the native cutover is verified, revoke a client
used exclusively by the old workflow. Retain it for any independent API consumers.

## Optional Import API

Independent integrations can use the authenticated import API. Enable an
addon-managed machine client only when required by such a consumer:

```yaml
inv_addons:
    baikor_r:
        imports:
            service_account:
                enable: true
                client_id: baikor-r-import
```

Its credentials are stored in the `baikor-r-import-client` Secret in the application
namespace. On first activation, the addon creates the client directly with the
`baikor_importer` role and matching token scope. It may import construction sites,
but cannot read the workspace or edit, approve or delete records. Repeating the
deployment preserves the client's credentials and reapplies its configuration.
Use a dedicated client managed by this addon; do not add human roles or scopes
to it.

After obtaining a client-credentials access token from the existing Keycloak realm,
upload an R-KOM trench export:

```shell
curl --fail-with-body \
  --header "Authorization: Bearer ${ACCESS_TOKEN}" \
  --form "file=@/path/to/trenches.zip;type=application/zip" \
  "https://baikor-r.YOUR_DOMAIN/api/construction-sites/imports/trenches"
```

The endpoint accepts an R-KOM SHP/DBF/PRJ ZIP in WGS 84 up to 25 MiB. House
connections are skipped, and duplicate files are rejected while their imported
records still exist.

See the [OpenAPI contract and integration guide](https://github.com/Synnotech-AG/Baikor_R/blob/main/docs/openapi/README.md)
for request fields, responses, examples and authentication details.

## Troubleshooting

| Symptom | First check |
| --- | --- |
| Core 1.6.0 fails at `Delete piveau-hub-repo default resource` with HTTP 404 | Finish Core setup first. The [upstream Keycloak fix](https://gitlab.com/civitas-connect/civitas-core/civitas-core-v1/civitas-core/-/commit/8b6d335fb881b323c79b7c5bdec2cde2b1c78c0c) removes obsolete deletion tasks. Apply it in the Core lab as described in [step 6](docs/windows-core-1.6-first-install.md#6-core-16-für-den-lokalen-test-vorbereiten) and rerun Core's Keycloak setup. |
| No Baikor tasks | Verify the submodule path, `inv_addons.import` and the entry in `inv_addons.addons`. |
| Inventory fails on `storage_class` | Set `inv_k8s.storage_class.loc` in your Core inventory, even if PostgreSQL runs elsewhere. |
| Secret missing | Check the context, `database.namespace` and key names. Core's Keycloak Secret lives in `inv_access.ns_name` under `inv_access.platform.k8s_secret_name` and needs `MASTER_USERNAME` and `MASTER_PASSWORD`. |
| Migration fails | Run `kubectl -n "$APP_NS" logs job/baikor-r-migration` locally. Check DNS, TLS hostname, CA, owner login and PostGIS. |
| App stays unready | Check pod events, the PVC and writer permissions. Default grants only apply to new objects. The DBA must also grant access to existing tables and sequences. |
| App pod restarts | Check the last exit code with `kubectl -n "$APP_NS" describe pod <pod-name>` and the previous run with `kubectl -n "$APP_NS" logs <pod-name> --previous`. Keep logs private. |
| Readiness returns 502 | Wait for the ingress to pick up the ready pod. If retries fail, check the ingress and service endpoints. |
| Access denied after login | Check the tenant realm and the user's `baikor-r` client role. Sign out and back in. |

## Update

Back up the database and [encryption key](#application-encryption).
Keep the existing database logins, Secrets and inventory. Check for local
image or chart overrides. From the Core root, enter the new
[release tag](https://github.com/Synnotech-AG/Baikor_R.Addon/releases) and use
your usual inventory and Core options.

```bash
(
  set -e
  ADDON=core_platform/addons/baikor_r_addon
  read -rp 'Addon release tag: ' ADDON_TAG </dev/tty
  git -C "$ADDON" fetch origin tag "${ADDON_TAG:?}"
  git -C "$ADDON" checkout --detach "refs/tags/$ADDON_TAG"
  git add "$ADDON"
  ansible-playbook -i inventory.yml core_platform/playbook.yml --tags addons
)
```

Record the new submodule pointer in your Core repository. Repeat the checks
for database permissions, readiness and sign-in in steps 5 and 6 of the
[installation guide](docs/INSTALLATION.md). If [publication](#optional-geoportal-publication)
is enabled, verify the publisher grants after any view changes.

Changes awaiting publication are recorded in [CHANGELOG.md](CHANGELOG.md).
Released changes are documented in the
[GitHub release notes](https://github.com/Synnotech-AG/Baikor_R.Addon/releases). Maintain
database backups, monitoring and credential rotation through your operational
processes.

## Automated validation

The [review status](docs/REVIEW_STATUS.md) and [Core 1.6.0 deployment
review](docs/core-1.6.0-deployment-review.md) record tested versions and limitations.

The [Validate workflow](.github/workflows/validate.yml) runs on pushes and pull
requests. It covers Ansible lint, registry and preflight unit tests, GeoServer
templates, operator ownership, Node-RED examples, Npgsql connection strings,
database-owner privileges, namespace Pod Security Admission, the real database
bootstrap Job, native-mail encryption-key preservation and actual Keycloak first
activation and repeated provisioning.

The database and Kubernetes checks create disposable PostGIS containers and a
dedicated k3d cluster with synthetic credentials. They do not need your deployment
inventory, cluster credentials or existing database. The cluster is removed
after the job, including when a test fails. The application repository separately
tests real Keycloak logins, role permissions and persistence in its own isolated
environment before an application release can be published.

## License

[EUPL-1.2](LICENSE)
