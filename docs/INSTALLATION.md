# Install Baikor_R on CIVITAS/CORE

You create the database and two logins. The addon runs migrations, deploys the
app and sets up Keycloak. Start with a working Core platform and check these
prerequisites.

- PostgreSQL with PostGIS available, TLS and DBA access.
- DNS for `baikor-r.<INGRESS_DOMAIN>` (defaults to `DOMAIN`) and a cert-manager ClusterIssuer.
- A Keycloak tenant realm reachable over HTTPS from the controller and pods. Reserve client ID `baikor-r`.
- Access to the [chart and image](../README.md#registries) pinned by your addon release.

## 1. Add Baikor_R to Core

Use Bash in the Core root. Check that `kubectl config current-context`
matches `inv_k8s.config.context`. Pick an [addon release](https://github.com/Synnotech-AG/Baikor_R.Addon/releases)
and enter its tag below. Core ignores addon folders in Git, so you need `--force`.

If Core already pins the addon, skip this block and run
`git submodule update --init core_platform/addons/baikor_r_addon`.

```bash
(
  set -e
  ADDON=core_platform/addons/baikor_r_addon
  read -rp 'Addon release tag: ' ADDON_TAG </dev/tty
  git submodule add --force https://github.com/Synnotech-AG/Baikor_R.Addon.git "$ADDON"
  git -C "$ADDON" checkout --detach "refs/tags/${ADDON_TAG:?}"
  git add .gitmodules "$ADDON"
  git -C "$ADDON" describe --tags --exact-match
)
```

Check the printed tag and commit the submodule pointer in Core.

## 2. Create the database

Save [baikor-db.sql](../examples/baikor-db.sql) from **this guide** in the Core
root. Older release tags may lack the script.
Run it **once** as a DBA. It creates `baikor_r`, enables PostGIS and grants the
writer access to future tables. Enter a different password for each login and
keep both for step 3.

Replace the host, CA path and DBA login. For Core's internal database, skip
this command and open the local example below.

```bash
export PGHOST=db.example.org PGPORT=5432 PGSSLMODE=verify-full
export PGSSLROOTCERT=/secure/baikor/database-ca-bundle.pem
psql -X -U dba -v ON_ERROR_STOP=1 -d postgres -f baikor-db.sql
```

<details>
<summary>Using a local Core central-db cluster</summary>

With local DBA access, run the script on the primary pod. Replace
`tst-database-stack` with your namespace. Check the [server certificate](../README.md#local-core-database)
before you start.

```bash
DB_NS=tst-database-stack
primary=$(kubectl -n "$DB_NS" get pods -l cluster-name=central-db,spilo-role=master -o name)
kubectl -n "$DB_NS" exec -i "$primary" -c postgres -- \
  sh -c 'cat > /tmp/baikor-db.sql' < baikor-db.sql
kubectl -n "$DB_NS" exec -it "$primary" -c postgres -- \
  psql -X -U postgres -v ON_ERROR_STOP=1 -d postgres -f /tmp/baikor-db.sql
```

In step 4 use `central-db.tst-database-stack.svc.cluster.local` and port `5432`.

</details>

The last line should show `baikor_r` and the PostGIS version.

## 3. Store the logins in Kubernetes

Create these Secrets in an existing namespace of your choice. Keep passwords
out of Git and the inventory.

| Secret | Keys |
| --- | --- |
| `baikor-owner` | `username` = `baikor_r_owner`, `password` = migration password |
| `baikor-writer` | `username` = `baikor_r_writer`, `password` = app password |
| `baikor-database-ca` | `ca.crt` = public CA bundle in PEM format |

If the app and migration containers already trust the CA, skip the CA Secret
and set `ca_secret: ""` below.

<details>
<summary>Using kubectl instead of a secret manager</summary>

Set the namespace and CA path, then enter the two passwords from step 2.
For a local Core lab use `tst-database-stack` and `local_deployment/.ssl/civitas.crt`.
This block stops if a Secret already exists.

```bash
(
  set -eo pipefail
  SECRET_NS=tenant-database-stack
  CA=/secure/baikor/database-ca-bundle.pem  # Leave empty to skip the CA Secret.
  for role in owner writer; do
    IFS= read -rs -p "Password for baikor_r_$role: " password </dev/tty
    printf '\n'
    test -n "$password" || { echo 'Missing password' >&2; exit 1; }
    printf '%s' "$password" | kubectl -n "$SECRET_NS" create secret \
      generic "baikor-$role" --from-literal=username="baikor_r_$role" --from-file=password=/dev/stdin
  done
  if [ -n "$CA" ]; then
    kubectl -n "$SECRET_NS" create secret generic baikor-database-ca --from-file=ca.crt="$CA"
  fi
)
```

</details>

## 4. Edit your Core inventory

Merge this into `all.children.controller.vars`. Keep existing addons and adjust
the database host, port and Secret namespace. **Set `bootstrap.enable: false`**
so the addon uses the database you created.

```yaml
inv_k8s:
  storage_class:
    loc: standard  # Keep your Core value. Core reads it when loading the addon.
  podSecurityAdmission:
    enable: true   # Applies to all Core namespaces. See below.
inv_addons:
  import: true
  addons:
    - addons/baikor_r_addon/tasks.yml
  baikor_r:
    enable: true
    enable_ingress: true
    enable_gateway: false
    database:
      namespace: tenant-database-stack
      host: db.example.org
      port: 5432
      name: baikor_r
      migration_secret: baikor-owner
      application_secret: baikor-writer
      ca_secret: baikor-database-ca
      bootstrap:
        enable: false
```

The addon creates `<ENVIRONMENT>-baikor-r-stack`. If you keep Core's global
`podSecurityAdmission.enable` set to `false`, create that namespace yourself,
label it `pod-security.kubernetes.io/enforce=restricted` and set
`inv_addons.baikor_r.ns_create: false`.

[Full inventory example](../examples/customer-inventory.yml) · [Storage and network settings](../README.md#configuration)

## 5. Deploy and check

Set your namespace, URL and inventory path. Add your usual Vault options.
`--tags addons` deploys **all enabled addons**. If your kubeconfig is outside
`~/.kube`, add `-e "K8S_KUBECONFIG_PATH=/path/to/its/directory"`.

```bash
APP_NS=prd-baikor-r-stack  # Use <ENVIRONMENT>-baikor-r-stack.
URL=https://baikor-r.example.org
ansible-playbook -i inventory.yml core_platform/playbook.yml --tags addons
```

Check for Baikor tasks, `failed=0` and `unreachable=0`. Migrations can grant
`PUBLIC` access to two views. Connect as the owner and remove those grants.

- With the connection settings from step 2, run `psql -X -U baikor_r_owner -d baikor_r`.
- For local Core, run `kubectl -n "$DB_NS" exec -it "$primary" -c postgres -- psql -X -U baikor_r_owner -d baikor_r`.

```sql
REVOKE USAGE ON SCHEMA baikor FROM PUBLIC;
REVOKE SELECT ON baikor.public_construction_sites,
  baikor.public_construction_site_areas FROM PUBLIC;
```

Exit with `\q`. If curl doesn't trust the local Core CA yet, run
`export CURL_CA_BUNDLE=local_deployment/.ssl/civitas.crt` before these checks.

```bash
kubectl -n "$APP_NS" rollout status deployment/baikor-r --timeout=5m
kubectl -n "$APP_NS" wait --for=condition=Ready certificate/baikor-r-tls --timeout=3m
kubectl -n "$APP_NS" get pods,jobs,pvc,ingress
curl -fsS --retry 8 --retry-delay 3 -w '\n' "$URL/health/ready"
curl -sS -o /dev/null -w '%{http_code}\n' -H 'X-Baikor-Session: 1' "$URL/api/me"
```

Expect a ready app pod, a completed migration job, a `Bound` PVC, `Healthy`
and an anonymous `401`. Check [troubleshooting](../README.md#troubleshooting)
if the pod restarts.

## 6. Give users access

In the Keycloak tenant realm, open a user or group. Go to **Role mapping →
Assign role → Client roles**. Search for `baikor-r`, select a role and click **Assign**.

| Role | Access |
| --- | --- |
| `baikor_viewer` | Read construction sites |
| `baikor_editor` | Also create, edit, import and delete |
| `baikor_approver` | Editor access plus approvals |
| `baikor_admin` | Full access including mailbox settings |

Sign in at the app URL. A viewer should see the list. A user without a
Baikor role should see an access denied page. Sign in again after role changes.

**Back up the database together with the [`baikor-r-encryption` Secret](../README.md#application-encryption) in the app namespace.**

[Troubleshooting](../README.md#troubleshooting) · [Updates](../README.md#update)
