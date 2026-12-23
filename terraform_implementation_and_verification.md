# Terraform Implementation Architecture and Verification

## Session record

- Date: 23 December 2026
- Account shown in the workspace: `vector_bi`
- Verified Snowflake organization: `VECTOR`
- Verified Snowflake account name: `BI`
- Verified region: `AWS_AP_SOUTHEAST_2`
- Role used for metadata verification: `DP_SF_ADMINISTRATOR`
- Purpose: document the Terraform implementation proposal, the subsequent verification, corrections, evidence, and unresolved decisions from this session.

This is a consolidated session record, not a verbatim transcript or a deployed Terraform project. It includes the initial architecture and the material corrections found during verification. Where they differ, the verified findings and corrected recommendations take precedence.

**Overall conclusion:** an external, CI/CD-driven Terraform infrastructure layer is a reasonable approach for this account. Production adoption is not yet implementation-ready: existing ownership, cross-environment grants, deployment-script responsibilities, provider compatibility, authentication, and backend choices require resolution first.

## 1. Scope and work performed

The session addressed two requests:

1. Explain how to implement Terraform in this account and provide detailed architecture.
2. Verify the complete findings.

Work performed:

- Consulted current Snowflake documentation for Terraform, DevOps, access control, and safe deployment-script rendering.
- Inspected live account identity, environment databases, selected schemas, role grants, future grants, and Git repository metadata.
- Verified the presence of the referenced deployment script.
- Attempted to read the script and check external Terraform/provider sources; some attempts were unsuccessful.
- Revised the architecture to account for evidence discovered during verification.

No Terraform infrastructure was deployed. No roles, grants, databases, schemas, account parameters, or deployment scripts were changed. A deployment-script request used `DRY_RUN = TRUE` and failed; it did not return rendered content. No successful Terraform import, plan, apply, or runtime access test was performed.

## 2. Initial context and assumptions

The worksheet referenced:

- Environment-prefixed EDW databases for TEST, PREPROD, and PROD.
- Database roles assigned to Openflow runtime account roles.
- SQL deployments through `administration/scripts/standard-deployment.sql`.
- A Snowflake Git repository: `ADMINISTRATION.GITHUB_REPOSITORIES.MDP_SNOWFLAKE_REPO`.
- Branch: `daa-3283-gridaware-raw-tables`.
- Deployment file: `/deployments/daa-3283-gridaware/create_raw_tables.sql`.

At the time of the initial response, these were worksheet references, not a verified account inventory. Subsequent metadata checks confirmed several of them and exposed additional environments and ownership dependencies.

## 3. Proposed target architecture

Terraform runs on an external CI/CD runner. The Snowflake provider connects to Snowflake and issues SQL to manage resources.

```text
Engineers / Platform team
           |
      Pull request
           v
Infrastructure Git repository
  - Reusable Terraform modules
  - Environment-specific deployment roots
  - Shared platform/security configuration
  - Policy checks
           |
           v
Protected CI/CD pipeline
  - Format and validate
  - Authenticate
  - Terraform plan
  - Review and approval
  - Apply approved saved plan
  - Post-deployment verification
           |
           +--------------------+---------------------+
           |                    |                     |
           v                    v                     v
Remote state backend     Identity / secrets      Snowflake VECTOR / BI
  - Locking                management             - Shared resources
  - Encryption           - Scoped identities      - INTEGRATION
  - Versioning           - Short-lived auth        - TEST
  - Access control         where supported        - PREPROD
                                                  - PROD

Existing SQL / ingestion workflows -------------> Objects deliberately
                                                 excluded from Terraform
```

Three control planes have different responsibilities:

| Control plane | Responsibility |
| --- | --- |
| Git | Desired configuration, code review, change history, ownership |
| CI/CD and remote state | Execution, approvals, resource tracking, concurrency |
| Snowflake | Actual objects, privileges, ownership, execution audit |

Terraform state is not a backup of Snowflake data.

### Core ownership rule

Each object, configuration responsibility, and grant relationship must have one clearly designated managing tool and state. Terraform and existing SQL or ingestion workflows must not compete to reconcile the same configuration.

This is a recommended operating boundary, not a statement that Terraform cannot manage database-level objects.

## 4. Recommended initial management boundary

| Resource or activity | Proposed initial owner |
| --- | --- |
| Warehouses and resource monitors | Terraform |
| Database and schema containers | Terraform after controlled adoption |
| Account roles and database roles | Terraform where supported by the selected release |
| Role memberships and access grants | Terraform with explicit, non-overlapping scopes |
| Service users | Terraform or the established identity-management system, not both |
| Integrations and network controls | Dedicated platform/security Terraform workflow |
| Tables, views, procedures, tasks, transformation logic | Existing SQL deployment workflow initially |
| Connector-created objects | Existing ingestion workflow unless deliberately handed over |
| Data corrections, backfills, operational updates | Operational/data pipelines |
| Human users and memberships provisioned by an identity provider | Existing identity provisioning workflow |

The initial suggestion was to let SQL continue evolving raw tables while Terraform manages containing infrastructure and access configuration. Verification showed this boundary requires more detail: future ownership grants, managed-access schemas, existing owner roles, and connector-owned objects must all be accounted for.

Before adoption, inspect `standard-deployment.sql` and its called scripts. If they create schemas or manage grants, either leave those responsibilities with SQL or remove them through a coordinated handover. Do not add Terraform on top without resolving overlap.

DCM Projects are a documented complementary option for database-level object management. Adopting DCM is not a prerequisite for this Terraform rollout.

## 5. Environment and state architecture

### Correction to the initial proposal

The initial response included TEST, PREPROD, and PROD but omitted INTEGRATION. Live metadata returned 24 visible EDW databases: six layers in each of four environments.

| Environment | Observed database layers |
| --- | --- |
| INTEGRATION | BI, CURATED, DATA_PRODUCTS, PLATFORM, RAW, TRANSFORM |
| TEST | BI, CURATED, DATA_PRODUCTS, PLATFORM, RAW, TRANSFORM |
| PREPROD | BI, CURATED, DATA_PRODUCTS, PLATFORM, RAW, TRANSFORM |
| PROD | BI, CURATED, DATA_PRODUCTS, PLATFORM, RAW, TRANSFORM |

Examples confirmed by metadata:

- `EDW_INTEGRATION_RAW`
- `EDW_TEST_RAW`
- `EDW_PREPROD_RAW`
- `EDW_PROD_RAW`

These observations are scoped to the queried naming pattern and current-role visibility; they are not a complete inventory of every database in the account.

### Corrected proposed state layout

```text
vector_bi/
  shared-platform.tfstate
  shared-security.tfstate
  integration-platform.tfstate
  test-platform.tfstate
  preprod-platform.tfstate
  prod-platform.tfstate
```

These names are proposals, not discovered state files.

| State | Typical scope | Proposed approval owner |
| --- | --- | --- |
| Shared platform | Shared infrastructure and integrations | Platform team |
| Shared security | Account-wide security settings and privileged relationships | Security/platform team |
| INTEGRATION | Approved INTEGRATION infrastructure and access configuration | Platform/data engineering |
| TEST | Approved TEST infrastructure and access configuration | Platform/data engineering |
| PREPROD | PREPROD equivalents | Platform team |
| PROD | PROD equivalents | Production approvers |

Keep tightly coupled resources together initially. Split access-control resources into additional states only when ownership or approval boundaries justify the dependency-management overhead.

Rules:

- Do not put the same resource in multiple states.
- Give each state appropriate locking and pipeline concurrency controls.
- Promote code/module versions, not state files.
- Separate backend permissions and Snowflake authorization; separate files alone are not a security boundary.
- Assign one managing state to shared roles and cross-environment grant relationships.
- Database prefixes provide logical organization, not account-level isolation.
- Separate production and non-production accounts are a possible future isolation improvement, not a prerequisite for the pilot.
- Personal development and ephemeral schemas also appeared in the schema lookup. Their lifecycle and Terraform scope remain undecided.

## 6. Identity, authentication, and RBAC

### Proposed deployment identities

The initial response proposed `SVC_TF_TEST`, `SVC_TF_PREPROD`, `SVC_TF_PROD`, and `SVC_TF_SECURITY`. These were illustrative names, not confirmed existing users. The corrected design also needs an INTEGRATION deployment identity or an explicitly approved equivalent authorization boundary.

Use non-personal identities for unattended jobs. Assign deployment roles explicitly and separate runtime privileges from infrastructure-management privileges.

```text
Deployment identity
  -> Approved deployment / owner role
     -> Managed infrastructure

Application identity
  -> Runtime account role
     -> Database access role
        -> Required database, schema, and object privileges
```

Terminology correction: Openflow roles discussed here are account roles used by applications. They are not Snowflake's distinct `APPLICATION ROLE` object type.

### Preserve existing ownership during adoption

The EDW databases inspected have dedicated `SF_DB_*_O` owner roles. Importing resources does not justify automatically transferring ownership to new Terraform roles.

Build an explicit privilege matrix from the selected resources, their current owners, managed-access rules, and provider operations. Avoid giving every environment deployer `ACCOUNTADMIN` or `SECURITYADMIN`.

Provider aliases select roles but do not create an isolation boundary if the same identity can activate all of them.

### Correction: MANAGE GRANTS scope

The initial answer described `MANAGE GRANTS` too broadly as account-wide authority.

Current Snowflake documentation distinguishes:

- `MANAGE GRANTS ON ACCOUNT`: account-wide grant administration.
- Container-level `MANAGE GRANTS` on a database or schema: scoped grant administration, enabled through the inherited-grants account feature.

The live account check returned:

```text
FEATURE_RBAC_INHERITED_GRANTS = DISABLED
```

Do not assume container-level grant administration is enabled in this account. Enabling it would be a separate reviewed change. Selected provider support must also be verified. Container-level grant administration does not authorize ownership transfers.

### Authentication

Prefer workload identity federation where the selected provider release and CI identity platform support the required flow. That combination was not verified in this session. Snowflake CLI authentication must not be assumed to configure Terraform authentication automatically.

If key-pair authentication is selected:

- Store private keys in an approved secrets manager.
- Inject credentials only into authorized jobs.
- Rotate credentials.
- Do not commit keys or place them in ordinary variable files.
- Avoid generating private keys through resources that persist the key material in Terraform state.

Bootstrap identities and minimum permissions through a separately reviewed administrator process. Do not make the first Terraform deployment depend on an identity it has not yet created.

## 7. Verified ownership and grant dependencies

### 7.1 PREPROD schema owned by a PROD owner role

Confirmed object:

```text
Schema: EDW_PREPROD_RAW.ENRICHED_DEFAULT
Options: MANAGED ACCESS
Owner: SF_DB_EDW_PROD_RAW_O
```

Its parent database has the PREPROD database owner role, while this schema has the PROD owner role.

This is a confirmed cross-environment relationship, not proof of an error. Inventory schema ownership separately from database ownership. Do not infer ownership from names or change it automatically during import.

### 7.2 Production Openflow role has PREPROD access

`OPENFLOW_AGENT_PROD_ROLE` has confirmed assignments including:

- `EDW_PREPROD_RAW.DR_S_RAW_CALLCENTRE_RW`
- `EDW_PREPROD_RAW.DR_S_RAW_GIS_OPENFLOW_A`
- `EDW_PREPROD_RAW.DR_S_RAW_SAFETY_RW`

Its grants also include PREPROD object ownership and write privileges.

The two production database-role assignments referenced in the worksheet were confirmed:

- `EDW_PROD_RAW.DR_S_RAW_SAP_R`
- `EDW_PROD_RAW.DR_S_ENRICHED_DEFAULT_R`

Environment-isolated identities are therefore a target design, not an established current condition. Review these dependencies with workload owners before changing assignments. Do not revoke privileges solely because the account role name contains PROD.

### 7.3 Existing future ownership and access grants

`EDW_TEST_RAW.ENRICHED_DEFAULT` is a managed-access schema owned by `SF_DB_EDW_TEST_RAW_O`.

The future-grant lookup returned 28 rows, including:

- Future ownership for file formats, procedures, stages, tables, and views assigned to `DR_S_ENRICHED_DEFAULT_A`.
- Future read and read/write privileges assigned to corresponding database roles.
- Future dynamic-table ownership assigned separately to `SF_DB_EDW_TEST_RAW_O`.
- `OPERATE` as well as `SELECT` on future dynamic tables for the role with the `_R` suffix.

Do not infer exact privilege contents from `_R`, `_RW`, or `_A` names. Model existing-object grants, future grants, ownership grants, and role memberships as separate adoption concerns.

### 7.4 Configuration differences must survive import

The database metadata returned different retention settings across layers and environments. A generic module must not normalize these settings unintentionally during the initial adoption.

The initial import should reproduce existing approved configuration; cleanup and standardization belong in separately reviewed changes.

## 8. Git-backed deployment verification

Confirmed repository object:

```text
ADMINISTRATION.GITHUB_REPOSITORIES.MDP_SNOWFLAKE_REPO
```

Observed metadata:

- Origin: `https://github.com/VectorDataAndAnalytics/mdp-snowflake-repo`
- API integration: `VECTOR_GITHUB_OAUTH_INTEGRATION`
- Owner: `DP_SF_ADMINISTRATOR`
- Last fetched timestamp returned: 21 December 2026, 13:34:20.265 +1300
- `use_private_link`: false for this repository integration

That last setting does not establish the network architecture for Terraform runners or the account as a whole.

The following script was listed in the Snowflake repository clone:

```text
branches/daa-3283-gridaware-raw-tables/administration/scripts/standard-deployment.sql
```

- Listed size: 10,547 bytes
- Listed SHA-1: `e7d4f8bd8d35952a0182041e982ea6c6be1bd503`

The script was not present in the mounted workspace search. Direct read-tool access did not resolve the staged path. A documented `DRY_RUN = TRUE` rendering attempt returned `Request to Snowflake failed` without file content.

Consequently, the wrapper's exact schema, role, grant, and nested-script behavior remains unverified. Listing a script does not verify its contents or prove a successful deployment. The repository's CI configuration and approvals were not inspected.

## 9. Remote state and runner architecture

Select a backend aligned with existing organizational standards:

| Platform | Candidate backend |
| --- | --- |
| AWS | S3 with encryption, versioning, and locking supported by the selected Terraform version |
| Azure | Azure Blob Storage with access controls and locking |
| GCP | GCS with versioning and locking |
| Managed Terraform service | HCP Terraform or an approved equivalent |

The account is on AWS, but that does not require an AWS state backend or prove an existing backend is available.

Required design controls:

- Encryption in transit and at rest.
- State locking and serialized jobs per state.
- State version history and recovery procedures.
- Restricted production access.
- Audit logging.
- Restricted saved-plan artifacts and retention.
- No state files in Git.

Treat state and saved plans as sensitive. Marking a variable sensitive does not guarantee that its value is absent from state.

Distinguish two independent authentication paths:

1. Runner to remote state backend.
2. Terraform provider to Snowflake.

Runner placement and egress must comply with actual Snowflake network policies and connectivity requirements. These were not inspected in this session.

Verification limitation: direct requests to HashiCorp documentation failed because the domain could not be resolved from this environment. These backend and lifecycle recommendations remain engineering guidance, not freshly source-verified backend configuration.

## 10. Repository and module design

Proposed structure:

```text
snowflake-infrastructure/
  modules/
    environment-foundation/
    warehouse/
    database-access/
    integration/
  live/
    vector_bi/
      shared-platform/
      shared-security/
      integration/
      test/
      preprod/
      prod/
  policies/
```

Each deployment root should have provider configuration, backend configuration, module calls, variables, and a committed provider lock file.

Modules should standardize naming, compute settings, container configuration, privilege bundles, and metadata without overwriting intentional existing differences.

Avoid a single all-account module and avoid a separate independently deployed state for every object.

Use the official provider source `snowflakedb/snowflake`. Select and test a concrete release before implementation, pin the release, commit the dependency lock file, and review upgrades through pull requests.

Verified Snowflake support policy:

- Official support applies to the latest provider version.
- Official support began with version 2.0.0 and later.
- Preview resources have separate stability and support boundaries, regardless of the underlying Snowflake feature's status.
- Pinning must be accompanied by an upgrade process.

The exact latest provider release was not verified: the GitHub CLI required authentication.

## 11. CI/CD workflow

```text
Pull request
  -> Format, validate, secret scan, policy checks
  -> Target-specific plan
  -> Review creates, changes, replacements, and deletes

Approved code promotion
  -> Environment-specific plan and apply
  -> Verification in non-production
  -> Production-specific plan
  -> Production approval
  -> Apply that exact saved production plan
  -> Post-deployment verification
```

Include INTEGRATION in the deployment matrix. Its exact position relative to TEST in the organization's promotion process remains to be agreed; database names alone do not establish that order.

Controls:

- Protect deployment branches and pipeline configuration.
- Restrict credentialed jobs to trusted code.
- Use separate production authorization.
- Serialize jobs for each state.
- Review replacements, deletions, ownership transfers, and grant revocations explicitly.
- Regenerate plans when intervening changes make them stale.
- Never reuse a TEST plan artifact for production.
- Verify application access after infrastructure deployment.

A successful apply does not prove that an Openflow or data-processing workload can still operate.

## 12. Existing-resource adoption

Recommended sequence:

1. Inventory names, owners, properties, existing grants, future grants, and current managing tools for the selected scope.
2. Choose a small, representative TEST pilot.
3. Write configuration that matches the existing configuration.
4. Import supported resources using release-specific documented identifiers.
5. Inspect all proposed changes, including defaults, ownership, replacements, and grant differences.
6. Reach a no-change baseline for the adopted scope.
7. Make one controlled change and verify both infrastructure and runtime behavior.
8. Repeat through the approved environment promotion process.

Do not combine initial import with renaming, ownership redesign, or access cleanup.

Importing a database does not automatically import all child schemas, tables, database roles, or grants. Future grants do not retroactively establish privileges on all existing objects. Review existing-object grants and future-object grants separately.

Resource-specific import support and configuration syntax were not validated against a pinned provider release in this session.

## 13. Safety, drift, and recovery

Use layered destructive-change controls:

- `prevent_destroy` where appropriate.
- CI policy checks for deletions and replacements.
- Production approval.
- Narrow deployment privileges.
- Special review for ownership transfers and broad grant revocation.

The original guidance noted that `prevent_destroy` is not an absolute deletion safeguard: removing resource configuration can remove that protection. This was not freshly checked against HashiCorp documentation due to the access limitation described above.

Schedule drift plans only after the stacks are established. Alert rather than automatically correcting production drift; manual changes may be emergency fixes needing review.

Terraform detects only resources and attributes represented by the configuration and provider. It is not a complete account-wide drift scanner.

An apply is not an account-wide atomic transaction. Recovery should inspect completed changes, reconcile resource/state differences, generate a fresh plan, and apply an approved corrective change. Restoring an older state file does not restore Snowflake data or objects.

## 14. Verification assessment

| Initial recommendation or claim | Outcome |
| --- | --- |
| External CI/CD-driven provider execution | Confirmed by Snowflake documentation |
| Single managing tool for each responsibility | Supported architecture guidance |
| Terraform for platform, SQL for data objects initially | Reasonable proposed boundary, not a product limitation |
| Optional future DCM adoption | Supported option, not a prerequisite |
| TEST/PREPROD/PROD state layout | Incomplete; add INTEGRATION |
| Environment-separated runtime access | Not an established current condition; cross-environment grants exist |
| Ownership inferred from environment naming | Unsafe; a PREPROD schema has a PROD owner role |
| MANAGE GRANTS is always account-wide | Corrected; scoped forms are documented, but the enabling account feature is disabled |
| Existing Git deployment integration | Confirmed by metadata |
| Deployment wrapper responsibilities | Unverified; contents were not retrieved |
| Provider pinning and reviewed upgrades | Supported approach; latest exact version not verified |
| Preview resources require separate assessment | Confirmed |
| WIF for chosen provider and runner | Conditional and unverified |
| Remote-state backend configuration | Proposed, not deployed or inspected |
| Import-first adoption | Recommended; no import or no-change plan performed |
| Production readiness | Not established |

## 15. Evidence register

The following query IDs were returned during live verification. They are included for traceability, not as evidence of a full account audit.

| Check | Query ID |
| --- | --- |
| Account, organization, active role, region | `01c9413d-0308-602c-0001-35023ae57cda` |
| Visible EDW databases and owners | `01c9413d-0308-602c-0001-35023ae57d1a` |
| TEST ENRICHED_DEFAULT schema | `01c9413d-0308-602c-0001-35023ae57d22` |
| Git repository metadata | `01c9413d-0308-60a9-0001-35023ae5811a` |
| Production Openflow role grants | `01c9413d-0308-60a9-0001-35023ae580ea` |
| Deployment script listing | `01c9413e-0308-604e-0001-35023ae56e2e` |
| TEST schema future grants | `01c9413d-0308-604e-0001-35023ae56dca` |
| Production SAP database-role grants | `01c9413d-0308-602c-0001-35023ae57d96` |
| Filtered production Openflow memberships and cross-environment grants | `01c9413d-0308-60a9-0001-35023ae5814e` |
| ENRICHED_DEFAULT schema ownership across visible databases | `01c9413e-0308-604e-0001-35023ae56eaa` |
| Inherited-grants feature parameter | `01c9413e-0308-60a9-0001-35023ae582b2` |

A catalog search found no Terraform-related asset by the searched terms. That does not prove Terraform is absent: external repositories, state backends, and CI systems may not appear in the Snowflake catalog.

## 16. Remaining decisions and implementation gates

Before implementation:

1. Identify the approved CI/CD platform and inspect relevant repository workflows.
2. Read `standard-deployment.sql` and its called scripts.
3. Agree the exact Terraform/SQL/connector/identity-system ownership boundary.
4. Review cross-environment grants and ownership with workload owners.
5. Select the state backend and verify locking, access, encryption, and recovery.
6. Select a provider release and verify each resource's support, import behavior, and preview status.
7. Test authentication from the actual runner, including production trust restrictions.
8. Verify network policies and required runner connectivity.
9. Decide how INTEGRATION, personal-development, and ephemeral resources fit the scope.
10. Produce and review a no-change TEST adoption plan before making functional changes.

### Suggested rollout

| Phase | Deliverable |
| --- | --- |
| Ownership design | Agreed management boundary and dependency map |
| Bootstrap | Backend, runners, identities, authentication, approvals |
| TEST pilot | Imported low-risk scope and no-change baseline |
| Controlled change | One reviewed, verified CI/CD deployment |
| Environment expansion | Rehearsal through approved non-production targets |
| PROD adoption | Reviewed import and protected deployment |
| Operations | Drift checks, upgrades, rotation, recovery testing |

**Final recommendation:** proceed with a small controlled pilot, not an account-wide import. Preserve existing ownership and grant behavior first. Review intentional changes separately after the baseline is understood.

## 17. References

### Snowflake sources consulted

- [Snowflake Terraform provider](https://docs.snowflake.com/en/user-guide/terraform)
- [DevOps with Snowflake](https://docs.snowflake.com/en/developer-guide/builders/devops-with-snowflake)
- [SHOW GRANTS](https://docs.snowflake.com/en/sql-reference/sql/show-grants)
- [Container-level MANAGE GRANTS](https://docs.snowflake.com/en/user-guide/container-manage-grants-intro)
- [Managing access with inherited grants](https://docs.snowflake.com/en/user-guide/inherited-grants-intro)
- [EXECUTE IMMEDIATE FROM](https://docs.snowflake.com/en/sql-reference/sql/execute-immediate-from)

### Implementation references requiring follow-up verification

- [Snowflake provider resource documentation](https://registry.terraform.io/providers/snowflakedb/snowflake/latest/docs)
- [Snowflake provider releases](https://github.com/snowflakedb/terraform-provider-snowflake/releases)
- [Terraform lifecycle](https://developer.hashicorp.com/terraform/language/meta-arguments/lifecycle)
- [Sensitive data in Terraform state](https://developer.hashicorp.com/terraform/language/state/sensitive-data)
- [Terraform S3 backend](https://developer.hashicorp.com/terraform/language/backend/s3)
- [Terraform import](https://developer.hashicorp.com/terraform/language/import)

Provider versions, account metadata, feature availability, and privileges may change. Recheck them at implementation time rather than treating this session record as an enduring configuration source.
