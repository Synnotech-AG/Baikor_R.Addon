# Review findings status

> See the [installation guide](INSTALLATION.md) for a running Core platform
> or the [Windows guide](windows-core-1.6-first-install.md) for a local lab.
> Version numbers below identify the releases tested.
> Release numbering restarts at 0.2.0 and supersedes the earlier 1.7.x packages.
> The earlier 1.7.x reports below preserve historical evidence within their
> original scope. Those GHCR package versions have now been removed.

## Manual database installation on Core 1.6.0

The [installation guide](INSTALLATION.md) was tested with addon, chart and
application 0.4.2 in a fresh three-node k3d cluster. The lab used Core
`v1.6.0`, ingress, cert-manager, central-db and Keycloak. Initial Core setup
hit HTTP 404 when deleting a Keycloak default resource and needed the
[upstream fix](../README.md#troubleshooting). The service portal, Geoportal
and a fresh Windows installation were outside this test.

- The DBA created the database and logins. The addon used only the owner
  and writer credentials. A separate PostgreSQL instance also passed the
  SQL script and both logins with TLS hostname verification.
- The first addon run reported `changed=9`. Two repeats reported `changed=0`.
  All three had `failed=0` and `unreachable=0`. Readiness returned `Healthy` and
  anonymous access to `/api/me` returned HTTP 401.
- An editor created a site. A viewer could read it but could not create one.
  An account without a role was denied access. The site, permissions, seven
  checked Secrets and PVC identity survived the repeat and an app restart.
  A brief HTTP 502 during restart cleared on retry.
- The app container later exited with code 139. Kubernetes restarted it
  and the same checks passed again.

### Exit 139 during PostgreSQL connection setup

The original Core test's WSL crash dump shows `SIGSEGV` in musl while the
`AlertDetectionWorker` was opening a new PostgreSQL connection. The stack
goes through Npgsql's `GSSEncrypt`, .NET's `InitSecContext`, MIT Kerberos
and `gethostbyname2`. A second dump captured two threads in the same resolver
at once. The Kerberos library calls `gethostbyname`, which uses shared storage
on musl. This matches MIT Kerberos report #9283. Similar crashes are
documented in [.NET runtime issue 123782](https://github.com/dotnet/runtime/issues/123782)
and [Npgsql issue 6596](https://github.com/npgsql/npgsql/issues/6596).

The local reproduction used the released 0.4.2 image (Alpine 3.24.4,
krb5-libs 1.22.3-r0, musl 1.2.6-r3, .NET 10.0.15, Npgsql 10.0.3) and an
isolated PostgreSQL 16/PostGIS server with password authentication and
`SSL Mode=VerifyFull`. Both app workers were enabled. No Core or Keycloak
deployment was needed to trigger the crash.

| Test | Default GSS setting | `GSS Encryption Mode=Disable` |
| --- | --- | --- |
| Cold starts with normal pooling | Three passed. The fourth exited with 139 before the first request. | Five starts passed, 129 readiness checks each |
| Eight parallel requests to `/health/ready/encryption.v1`, connection lifetime set to one second | Exit 139 in the second batch | 256 checks passed |
| Eight parallel requests, pooling off | Exit 139 in the first batch | 800 checks passed |

[Npgsql tries GSS by default](https://www.npgsql.org/doc/release-notes/10.0.html).
With that negotiation disabled, migration succeeded, PostgreSQL confirmed
TLS 1.3 and the client rejected a mismatched hostname. The addon now sets
`GSS Encryption Mode=Disable` on both generated connection strings in
[database.yml](../tasks/baikor_r/database.yml). No inventory change is needed.

### Core 1.6.0 stability test with GSS disabled — 2026-12-22

The patched addon deployed the same released application and chart (0.4.2)
on a fresh three-node k3d cluster using the Core profile above. Both the
running app and the completed migration job referenced the intended Secrets
with GSS disabled, `VerifyFull` and the database CA. Pool settings were unchanged.

| Check over 65 minutes | Result |
| --- | --- |
| Pod and container identity | Unchanged, zero restarts and no application errors logged |
| HTTPS readiness through ingress | All 796 regular checks and 840 requests in bursts of 8 or 32 returned HTTP 200 and `Healthy` |
| PostgreSQL | 266 new sessions, no increase in abnormal session terminations, TLS 1.3 on sampled writer connections |
| Keycloak and data access | All 13 cycles passed. An editor updated a site and a viewer read back the change. |
| App memory | Highest sample 137.2 MiB against a 512 MiB limit |

After the timed run, a repeat deployment reported `changed=0`. Three planned
rollouts preserved the site, roles, seven checked Secrets and PVC identity.
On the third rollout one readiness probe exceeded its one-second timeout.
The new pod became ready without restarting. PostgreSQL recorded ten
abandoned sessions across the planned rollouts, with no fatal or killed
sessions. All 79 Keycloak and application checks passed both early in the
timed run and after the last rollout.

## Public 0.2.0 release and package retirement — 2026-10-21

[Application/chart 0.2.0](https://github.com/Synnotech-AG/Baikor_R/releases/tag/0.2.0)
was published from `66af217bb6c6ea487b951deb4e67b557a18f3c72` by the successful
[release run 39593999803](https://github.com/Synnotech-AG/Baikor_R/actions/runs/39593999803).
[Addon 0.2.0](https://github.com/Synnotech-AG/Baikor_R.Addon/releases/tag/0.2.0)
was published from `7baba118a4a87dde5a0adbaf65cfc46c1ffe03ca` after all four jobs in
[Validate run 39593722102](https://github.com/Synnotech-AG/Baikor_R.Addon/actions/runs/39593722102) passed.

Anonymous image/chart downloads matched source metadata and checksums. The
published image passed **106 isolated runtime assertions: 5 database, 77 human/API
and 24 machine/import**, with zero failures. The
[0.2.0 Windows / Core 1.6 guide](https://github.com/Synnotech-AG/Baikor_R.Addon/blob/0.2.0/docs/windows-core-1.6-first-install.md) passed command-syntax
and version-reference checks; this release was not installed end-to-end on a
second Windows computer. Earlier Core deployment/restart results retain their
recorded versions and scope.

After that verification, GHCR image and chart versions **1.7.6 through 1.7.9**
were removed. Anonymous registry checks found only **0.2.0** in both package tag
lists; all eight old tags and eight old manifest digests returned **404**.
Historical source tags, release records and the dated evidence below remain.

## Public 1.7.8 acceptance — 2026-10-21

Application/chart **1.7.8** is public: [Release run 39587862516](https://github.com/Synnotech-AG/Baikor_R/actions/runs/39587862516)
published source `e3695b0`. [Addon **1.7.9**](https://github.com/Synnotech-AG/Baikor_R.Addon/releases/tag/1.7.9)
is published from `1d8f696`;
[Validate run 39588355428](https://github.com/Synnotech-AG/Baikor_R.Addon/actions/runs/39588355428)
passed for that revision before publication. Local anonymous downloads matched
the image digest, chart digest and release checksums.

On the isolated Core **1.6.0** environment, all **13 initial steps** passed: **77 human, 70 importer,
211 lifecycle and 41 runtime checks**. Actual isolated addon bootstrap passed
**six phases**, including two owner-only repeats, wrong-CA/privileged-publisher
rejection and recovery; its database, namespace and three roles were removed.
Owner repetition passed **eight preservation comparisons** and **14 Keycloak
continuity checks**.

Migration under an existing NetworkPolicy and actual CNI denial passed. Cold
restart restored **three nodes / 44 Pods in 143 seconds** without repair;
**77 human + 70 import**, retained session (**14 checks**) and 64 KiB attachment
(**19 checks**, including cleanup) passed afterward. Database, Keycloak and PVC
comparisons passed. These tests use the documented local Core adjustments;
they do not claim an untouched Core install or a Windows host reboot.

Earlier working-tree and October 20 evidence below retain their original scope.

## Earlier working-tree verification — 2026-10-21

The [fresh Core 1.6 installation report](initial-installation-2026-10-21.md)
records direct first setup, the cold-image-pull deadline fix, current source/image
identity, successful owner repetition, actual NetworkPolicy enforcement and cold
restart with retained data and authentication. The original local environment is
restored and its 20 auth/API checks passed. Its existing kubelet certificate IP SAN
mismatch blocks `kubectl exec`; no TLS bypass or repair was performed. Read-only
Docker→CRI SQL matched all six database sections against the historical baseline
from **2026-10-20 08:34:43 UTC**, not a snapshot immediately before this test.
Only the original profile is active. Published versions and historical verification are unchanged.

## Published release verification — 2026-10-20

Status: **2026-10-20**. Both source repositories and both GHCR packages are
public. Anonymous Docker and Helm downloads of application/chart **1.7.7**
succeeded using empty credential configurations. The original application
release workflow completed on its second attempt without rebuilding the
published packages; [GitHub release 1.7.7](https://github.com/Synnotech-AG/Baikor_R/releases/tag/1.7.7)
contains the chart, checksums and source-revision metadata.

The compatible [addon release **1.7.8**](https://github.com/Synnotech-AG/Baikor_R.Addon/releases/tag/1.7.8)
is public and pins application/chart **1.7.7**. Its tag identifies commit
`050ce2ea7c0856395bb02cfed50007ac9cd182d0`; all four addon CI jobs passed for that
revision before publication. The historical addon `1.7.7` tag remains unchanged.
The [new reset and direct public-release deployment test](runtime-review-2026-10-20.md)
has passed its initial phase: **77 human + 70 import + 211 publication checks**,
55 runtime assertions, six network checks and six isolated database phases.
The owner repeat repaired both managed FeatureTypes, and a real Helm upgrade
passed with the existing NetworkPolicy present. The second cold restart passed
the full human/import suites again and preserved original data/credentials.
Test-induced login throttling during cleanup and one transient browser search
timeout remain documented. The normal local-image/profile has been restored:
Helm revision 20, local chart/image, Staging and optional NetworkPolicy off.
Final **40 runtime + six network + seven targeted auth checks** and all ten
preservation comparisons passed. These are new tests of the public release;
the earlier bundle test is not substituted for them.

MDH remains on **Core 1.6**, with `enable_gateway: false`. The requested local
compatibility test is complete. Its [documented platform deviations](core-1.6.0-deployment-review.md)
remain part of the evidence; no exact MDH or untouched Core 1.6 result is claimed.
Actual MDH database connection details are deployment inputs, not an outstanding
addon implementation finding.

The [October 19 runtime review](runtime-review-2026-10-19.md) records the completed
local and authenticated-bundle tests, fixes and preservation checks. Those
phases include repeat deployment, Production/NetworkPolicy, cold restart,
**77 human + 70 import checks** per full run and restoration of the local-image
profile. The recurring local k3d worker-IP race remains an infrastructure
follow-up; successful recovery does not establish a fix for that race.

## Findings

| Finding | Status and evidence | Remaining step |
| --- | --- | --- |
| A1 — Non-root operation and namespace PSA | Actual app/migration/bootstrap runtime credentials, capability masks, seccomp, read-only root filesystem and cgroup limits verified. PSA rejects root and privileged Pods; permitted temporary/PVC writes succeed and are cleaned. | Operator must keep Core PSA enabled. |
| A2 — MDH database and owner operation | Complete on the addon side. Shared owner upgrades preserve data, grants, roles and PVCs. Fresh bootstrap, two owner-only repeats, wrong-CA/privileged-publisher rejection and recovery passed using actual addon tasks. Bootstrap privileges, owner-login operation and freely selectable credential namespace are documented. | MDH supplies its PostgreSQL address, CA and initial provisioning credentials as deployment inputs. No change to automatic database creation is required. |
| B1 — Public source and license | Both source repositories are public under EUPL-1.2. Application image and chart 1.7.8 passed the release workflow's anonymous-download gate. | None. |
| B2 — Core 1.6 compatibility | Complete for the requested local test: Core 1.6.0 with `enable_gateway: false` passed deployment and Geoportal tests. MDH remains on 1.6. The report retains the local Keycloak/image adjustments and test boundaries. | No 1.7.2 upgrade or separate 1.6 branch is required for this review decision. |
| B3 — Resources and NetworkPolicy | Actual cgroup limits verified. Six functional probes passed with policy off, on, after repeat deployment and after restoration to off; real forbidden traffic is rejected and CNI counters increment. Migration succeeds with the existing policy present. | Operator chooses resource sizing and network rules. Migration hooks need an operator policy if they must also be isolated. |
| C1 — Releases/changelog | Application/chart 1.7.8 and addon 1.7.9 are public, from `e3695b0` and `1d8f696`. Release run `39587862516` and addon Validate run `39588355428` passed. Anonymous retrieval, local runtime, repeat deployment, network and cold-restart acceptance passed as recorded above. | None. |
| C2 — Import OpenAPI | Actual imports match success, validation and duplicate examples. Real file/buffer boundaries and cookie CSRF checked. Found and fixed the ingress size mismatch; guide now distinguishes importer 400, host form-binding 400 and proxy 413. | Operators using other ingress controllers must configure equivalent request limits. |
| C3 — Tests in CI | The October 21 CI TCP-readiness race is fixed on main at `4f570e2`; [CI run 39589291799](https://github.com/Synnotech-AG/Baikor_R/actions/runs/39589291799) passed. This later fixture fix does not change the released 1.7.8 source. Earlier isolated checks covered 77 human/24 machine checks and exact upload limits; addon deadline/waiter regressions passed 48 unit checks. | The October 19 isolated startup timeout remains unconfirmed and unreproduced; the separate TCP-readiness fix does not establish its cause. |
| C4 — Browser scopes | Actual upgrade changed browser full scope from true to false and added exactly four explicit human-role scopes. All 77 real OIDC/session/API checks pass; existing operator access remains 200. | None in the tested local configuration. |
| C5 — ASP.NET environment | Core names map to Development, Staging or Production; unknown values default to Production. Actual repeat deployment reports Production with authentication enabled and invalid-certificate bypass disabled. | Explicit Helm overrides remain the operator's responsibility. |
| C6 — Import-only role | Fresh setup gives the dedicated machine client only `baikor_importer` in its role assignment, explicit token scope and issued tokens. Tests cover optional activation and repeated provisioning with preserved identity and credentials; valid imports work and general API operations remain forbidden. | Use compatible application/chart/addon versions and a dedicated `baikor-r-*` import client. Operators must review any manually added roles or scopes; do not reuse a client with unrelated grants. |
| C7 — Publication approval | README and inventory explicitly require recorded business approval and privacy review of public free text before enabling publication. | Actual approvals belong to the responsible data owner/operator and are not supplied by technical tests. |
| C8 — Task/update/CI details | Actual addon deployment restores deliberate managed FeatureType title/abstract drift; live publication lifecycle passed 211 checks. Datastore task and Core CI path corrections remain covered. | GeoServer may normalize previously absent flags; byte-identical FeatureType JSON is not promised. |

## Public distribution verification — 2026-10-20

- [Application source](https://github.com/Synnotech-AG/Baikor_R) and
  [addon source](https://github.com/Synnotech-AG/Baikor_R.Addon) are public.
- Anonymous Docker pull of `ghcr.io/synnotech-ag/baikor-r:1.7.7` and Helm download
  of `oci://ghcr.io/synnotech-ag/baikor-r-chart`, version `1.7.7`, succeeded with
  empty credential configurations.
- Immutable image digest:
  `sha256:6e9f2824b4774496783b96d6e8ef5ccfb00006c8afaa71280d2d8b3079d1a0be`.
- Immutable chart manifest digest:
  `sha256:f1ffdc39cec1ea63e6d6d2fb680a180fd3acf7b5646ba7d2147701ad5b73f691`.
- Application [release run 39239993018](https://github.com/Synnotech-AG/Baikor_R/actions/runs/39239993018),
  attempt 2, completed from source `6afbbaed75f4c201c584d88eaee1e196b15a2720`.
  Anonymous release-asset checks matched `SHA256SUMS`; chart archive SHA256 is
  `c5eff82e139ba92e4ad916b181bc174238fd2d59a04c4b4f6517129ec3b4324f`.
- Addon [release 1.7.8](https://github.com/Synnotech-AG/Baikor_R.Addon/releases/tag/1.7.8)
  and its tag were verified through anonymous GitHub API requests. The tag
  resolves to `050ce2ea7c0856395bb02cfed50007ac9cd182d0`.
- Addon [Validate run 39390324015](https://github.com/Synnotech-AG/Baikor_R.Addon/actions/runs/39390324015)
  passed all four jobs at the released revision. Application documentation
  commit `02ff660` passed all five [CI jobs in run 39390303227](https://github.com/Synnotech-AG/Baikor_R/actions/runs/39390303227);
  it does not change the immutable 1.7.7 package source revision.

## Direct public-release runtime verification — 2026-10-20

The [new runtime report](runtime-review-2026-10-20.md) records the initial cold
reset, successful public OCI/image deployment at Helm revision 18, released
artifact identity checks, real browser/Geoportal behavior and database
preservation. Authentication/import/publication checks passed **77 + 70 + 211**;
all **55 runtime assertions**, **six network probes**, **six isolated bootstrap
phases** and **10 preservation comparisons** passed. Two controller invocation
corrections are documented separately from application behavior. The unchanged
owner repeat passed **55 runtime + six network checks** and repaired deliberate
FeatureType drift; ten preservation comparisons passed again. A separate actual
Helm upgrade to revision 19 passed **55 runtime checks** and all three
existing-policy/migration assertions. An incorrect harness assumption about
unchanged deployments recreating migration Jobs is documented explicitly.
The public cold restart reached readiness in **137.1 seconds**, with no
redeployment or role repair before the checks. **77 human + 70 import checks**,
34 live-runtime assertions, six network probes, 14 operator-session continuity
checks and ten preservation comparisons passed. A retained 65,536-byte
attachment and its session passed 14 checks; its cleanup then failed to decode
one response. A separate cleanup passed all 11 ownership checks. The original
failure is retained; matching Keycloak/ingress evidence supports throttling from
overlapping test-helper logins, with no role or security-policy change. A rendered
Geoportal search timeout followed by a successful retry remains unexplained;
a second known site's controlled search passed on its first attempt.
The normal owner deployment then restored local image
`baikor-r:review-1.7.7-6afbbae`, local chart, Staging and optional NetworkPolicy
off at Helm revision 20. Final **40 runtime**, **six network**, **seven targeted
auth** and **ten preservation** checks passed; all 36 active Pods are Ready.
Original inventories, credentials, data and PVC identities remain unchanged.
The existing browser session still shows the original three sites with Create
enabled. All owned test fixtures were removed. The restart evidence concerns
local k3d cluster stops/starts, not a Windows host reboot.

## Earlier runtime verification — 2026-10-19

- Shared Core, policy off: **77 human checks**, then **70 import/auth checks
  after the ingress fix**, zero failures. Policy on with Production: **77 + 70**,
  zero failures. After the cold restart: **77 + 70**, zero failures.
- Published 1.7.7 packages via the verified Actions bundle, Production and
  NetworkPolicy on: **77 + 70**, zero failures, repeated **77 + 70** after its
  cold restart; the existing browser session survives rollouts and cold restarts.
  Final restoration uses an access/scope baseline, with no additional full-suite
  count claimed.
- Isolated real Keycloak/PostGIS/Kestrel fixture: **77 + 24**, zero failures;
  earlier failed attempts and the precise client-side correction are retained.
- Publication lifecycle: **211/211** on local sources and **211/211** on the
  published bundle, using actual PostgreSQL, anonymous WFS/WMS and owned
  synthetic records; original records remain unchanged.
- Actual network probes: **6/6** off, **6/6** on, **6/6** after repeat, **6/6**
  after restoring the original off/Staging profile, **6/6** after cold restart,
  **6/6** in each published initial/repeat/cold restart phase, and **6/6** after
  final local restoration: **54 total** across nine distinct phases.
  Published runtime security: **34/34**, plus **18/18** after restart; final
  local runtime/profile/readiness assertions: **41/41**.
- Upload chart regression: failed against the old default, **9/9** checks after
  setting the ingress-nginx complete-body limit to `26m`.
- Fresh database failure handling: four new regressions; **44/44** selected addon
  unit checks. Actual wrong-CA and privileged-publisher failures now return within
  about three seconds after terminal Job failure.
- OpenAPI lint passes. The prior source baseline also recorded 105 backend tests,
  release-contract/workflow validation and disposable Kubernetes checks; these
  are separate from the new shared-cluster evidence above.
- Bundle implementation commit `eaa042b` passes all five hosted CI jobs in
  run `39241616264`; all **14 release checks** and actionlint pass. The successful
  bundle run proves authenticated registry retrieval in Actions.
- Addon commit `b6ae466` passes all four hosted jobs in run `39240852888`.
  It corrects the earlier CI dependency-fetch failure with `--no-cache`; that
  failure is recorded separately from application runtime findings.

The application and addon workflows repeat the relevant automated checks on
GitHub. CI, builds and local deployments do not require public GHCR packages.
The release workflow separately verifies anonymous downloads before creating a
GitHub release.

The [historical Core deployment evidence](core-1.6.0-deployment-review.md) and
[Geoportal test](core-1.6.0-geoportal-test.md) describe the October 16 baseline.
Use the [October 19 runtime report](runtime-review-2026-10-19.md) for the upgraded
image, authorization, database, ingress and network checks in that test phase.

GitNexus impact/change analysis was used alongside direct source review. The
available indices are stale and do not resolve several newer Python/report
paths. Unresolved graph coverage was checked against source and targeted tests
rather than treated as proof that no callers exist.

## Related documentation

- [Application changelog](https://github.com/Synnotech-AG/Baikor_R/blob/main/CHANGELOG.md)
- [Addon changelog](../CHANGELOG.md)
- [Import API contract](https://github.com/Synnotech-AG/Baikor_R/blob/main/docs/openapi/README.md)
- [Helm security and network configuration](https://github.com/Synnotech-AG/Baikor_R/blob/main/docs/HELM_SECURITY.md)
- [Release workflow and recovery](https://github.com/Synnotech-AG/Baikor_R/blob/main/docs/RELEASING.md)
