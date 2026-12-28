# 01 — Google Cloud and BigQuery preparation

This guide prepares the identity Metabase will use to query the project's BigQuery Gold dataset.

## 1. Confirm the project and dataset

1. Open the [Google Cloud Console](https://console.cloud.google.com/).
2. Select the project that contains the e-commerce warehouse.
3. Copy its exact **Project ID** (not the project display name or project number). Keep it private if you do not want it in Git; enter it later in the Metabase form.
4. Open BigQuery Studio and confirm that dataset `ecommerce_gold` exists in the selected project and contains the Gold tables.

Use `PROJECT_ID` in examples in this folder as a placeholder only.

## 2. Enable required APIs

1. Open **APIs & Services → Library**.
2. Search for **BigQuery API** (`bigquery.googleapis.com`).
3. Open it and click **Enable** if it is not already enabled.
4. If the Console reports that another required Google API must be enabled, review the prompt and enable only the API needed for this connection.

## 3. Create or verify the service account

Use a dedicated non-human identity. Do not use your personal Google account or a project Owner account as the Metabase credential.

1. In the selected project, open **IAM & Admin → Service Accounts**.
2. Click **Create service account** (skip creation if `metabase-bigquery` already exists).
3. Enter:
   - Name: `metabase-bigquery`
   - ID: `metabase-bigquery`
   - Description: `Read-only BigQuery access for Metabase dashboards`
4. Create the service account. Record the exact email shown by the Console. It will resemble `metabase-bigquery@PROJECT_ID.iam.gserviceaccount.com`.
5. If the account already exists, verify that it is the intended dedicated Metabase identity before reusing it.

## 4. Grant least-privilege IAM roles

The service account needs permission to run query jobs and read the Gold dataset. Do not grant Owner, Editor, BigQuery Admin or BigQuery Data Editor.

| Role | Recommended scope | Purpose |
|---|---|---|
| BigQuery Job User (`roles/bigquery.jobUser`) | Project containing the query jobs | Create BigQuery query jobs and incur query processing against the project |
| BigQuery Data Viewer (`roles/bigquery.dataViewer`) | `ecommerce_gold` dataset | Read tables and views in the Gold dataset |
| BigQuery Metadata Viewer (`roles/bigquery.metadataViewer`) | `ecommerce_gold` dataset or project if required for metadata discovery | Discover dataset, table and column metadata |

### 4.1 Grant BigQuery Job User at project level

1. Open **IAM & Admin → IAM**.
2. Click **Grant access**.
3. Add the exact service-account email as the principal.
4. Select **BigQuery Job User**.
5. Save.

### 4.2 Grant read roles on the Gold dataset

1. Open **BigQuery Studio** and find `ecommerce_gold` in Explorer.
2. Open the dataset's menu and choose **Share → Manage permissions** (the Console wording may vary).
3. Add the service-account email.
4. Grant **BigQuery Data Viewer**.
5. Add **BigQuery Metadata Viewer** at the narrowest scope supported by your setup. If Metabase cannot discover the dataset, review the error and consider whether metadata discovery requires a project-level metadata grant.
6. Save and verify the effective permissions.

Do not grant this account access to Bronze, Silver, staging, or unrelated datasets unless a Metabase report explicitly needs them. The intended reporting source is `ecommerce_gold`.

### 4.3 Verify permissions

- Project IAM: `BigQuery Job User` for the service account.
- Dataset IAM: `BigQuery Data Viewer` on `ecommerce_gold`.
- Metadata discovery: `BigQuery Metadata Viewer` at the selected scope.

## 5. Check organization policy before creating a JSON key

Google recommends avoiding user-managed service-account keys because leaked long-lived keys can be abused. First check whether your organization permits key creation.

1. Open **IAM & Admin → Organization Policies** in the Cloud Console.
2. Search for **Disable service account key creation**.
3. Inspect the effective policy on the project and inherited organization/folder policies.
4. Relevant constraints include the legacy `iam.disableServiceAccountKeyCreation` and the managed `iam.managed.disableServiceAccountKeyCreation` constraint. The Console may show a friendly display name instead of the constraint ID.
5. If key creation is allowed, continue to Section 6.

### If key creation is blocked

- Do not disable the constraint across the whole organization just to complete this setup.
- Ask the Organization Policy Administrator to assess whether a narrow project-level/tag-based exception is allowed by company policy, or to provide an approved keyless architecture.
- The Organization Policy Administrator role is `roles/orgpolicy.policyAdmin` and is granted at the organization level. Project Owner or Editor does not automatically grant permission to change organization policies.
- If the project is not under an organization, the organization-policy menu or inherited policy may not be applicable in the same way.

Google's current guidance recommends tag-based exceptions for projects that genuinely require keys. Follow the organization's security process rather than copying a broad policy-disable instruction.

## 6. Create the service-account JSON key (only if permitted)

1. Open **IAM & Admin → Service Accounts**.
2. Select `metabase-bigquery`.
3. Open the **Keys** tab.
4. Click **Add key → Create new key**.
5. Select **JSON**, then click **Create**.
6. The browser downloads the private key. Move it immediately to a secure location with restricted access.

Example Windows location:

```text
C:\Users\<WINDOWS_USER>\.gcp\metabase-bigquery.json
```

Example Ubuntu location:

```text
/home/<LINUX_USER>/.gcp/metabase-bigquery.json
```

**Never** commit the JSON file, paste its contents into chat, include it in screenshots, place it in this repository, or bake it into the Docker image. Metabase's BigQuery setup page accepts the JSON file directly. Do not add the key to `.env` or `docker-compose.yml`.

You cannot download the same private key again later. If the file is lost, create a replacement key and update the Metabase connection. If it is exposed, disable/delete the compromised key and rotate it promptly.

## 7. Checklist before moving to Ubuntu

- [ ] Correct Google Cloud project selected.
- [ ] BigQuery API enabled.
- [ ] `ecommerce_gold` exists and contains the Gold tables.
- [ ] Dedicated `metabase-bigquery` service account verified.
- [ ] BigQuery Job User granted at project scope.
- [ ] Data Viewer granted on `ecommerce_gold`.
- [ ] Metadata discovery permission granted at an appropriate scope.
- [ ] Organization policy checked.
- [ ] JSON key downloaded securely only if permitted.

## Official references

- [Metabase BigQuery connection prerequisites and IAM roles](https://www.metabase.com/docs/latest/databases/connections/bigquery)
- [Google Cloud BigQuery access control](https://cloud.google.com/bigquery/docs/access-control)
- [Google Cloud create/delete service-account keys](https://cloud.google.com/iam/docs/keys-create-delete)
- [Google Cloud service-account key best practices](https://cloud.google.com/iam/docs/best-practices-for-managing-service-account-keys)
- [Troubleshoot organization-policy errors](https://cloud.google.com/iam/docs/troubleshoot-org-policies)
