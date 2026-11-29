# CV hosting and release

`Haki-Malai/cv` builds the React résumé and publishes its `dist` artifact. This repository manages its production S3 bucket, CloudFront distribution, ACM certificate, deployment identity, GitHub environment, and apex DNS. The first infrastructure apply provisions AWS while `hakimalai.com` continues to serve the Jekyll site from Pages.

## Provisioning

1. Confirm the identity used by the infra `Deployment` workflow in account `975050102915`, region `us-east-1`. Attach the [CV provisioning policy](../backend/cv-iam-policy.json) to that principal. It supplements the existing [state and Route 53 policy](../backend/github-actions-iam-policy.json) and the [hosting policy](../backend/packetloss-iam-policy.json), which already grants CloudFront distribution tagging/management, origin access control management, and access to the shared GitHub OIDC provider. The CV policy adds access to the named CV bucket and role, CV-tagged distribution creation, and an apex certificate.
2. Give the infra `GH_TERRAFORM_TOKEN` access to `Haki-Malai/cv` with repository environment administration and environment variable write permissions. Terraform sets `AWS_REGION`, `AWS_ROLE_ARN`, `S3_BUCKET`, `CLOUDFRONT_DISTRIBUTION_ID`, and `SITE_URL` in `prod`. The environment allows deployments from `main`. AWS accepts the GitHub OIDC subject `repo:Haki-Malai/cv:environment:prod` with audience `sts.amazonaws.com`. If the repository opts into immutable OIDC subjects, update the role trust in the same rollout.
3. Keep `cv_cloudfront_cutover` at its default `false`. Run the manual `Deployment` workflow from infra `main` with the `cv-hosting` target. Review the saved plan for the new CV resources and the ACM validation CNAME. The apex `A` and `AAAA` records should still contain the Pages IPs. Approve and apply that plan, then record `cv_cloudfront_domain_name` from the outputs.

## First publication

1. Before merging the rewrite into the CV repository's `main`, identify the commit from its last successful Jekyll Pages deployment. Create a `pages-fallback` branch at that commit, including its root `CNAME`. In the CV repository's Pages settings, select **Deploy from a branch**, `pages-fallback`, and `/(root)`. Keep `hakimalai.com` as the custom domain. Wait for a successful Pages build and verify the HTTPS homepage and PDF.
2. Merge the tested CV revision into `main`. The CV workflow builds and checks it without AWS credentials, then the production job publishes the same artifact using OIDC. Assets upload before `index.html` and `deployment.json`. Wait for the CloudFront invalidation to complete.
3. Check the CloudFront hostname with the commands below before switching DNS. Set `cv_origin` to `https://` followed by the `cv_cloudfront_domain_name` output, and `cv_sha` to the full commit SHA shown by the successful CV workflow. Run in Bash with `curl`, `jq`, and `shasum` installed. The digest is for the PDF shipped in the migration.

```bash
set -euo pipefail
curl -fsS "$cv_origin/deployment.json" | jq -e --arg sha "$cv_sha" '.sha == $sha and .stage == "prod"'
cv_html=$(curl -fsS "$cv_origin/")
grep -Fq 'Haki Malai' <<< "$cv_html"
grep -Fq 'PACKETLOSS' <<< "$cv_html"
cv_css=$(grep -Eo '/assets/[^"<>[:space:]]+\.css' <<< "$cv_html" | head -1)
curl -fsSI "$cv_origin$cv_css" | grep -i '^content-type: text/css'
curl -fsSI "$cv_origin/images/profile.jpg" | grep -i '^content-type: image/jpeg'
curl -fsSI "$cv_origin/pdf/haki-malai-resume.pdf" | grep -i '^content-type: application/pdf'
curl -fsS "$cv_origin/pdf/haki-malai-resume.pdf" | shasum -a 256 | grep -F '34873f1bfaca68bb8a2172bd9cb19155f51a217654740ca51c955bf7387910dc'
curl -sS -o /dev/null -w '%{http_code}\n' "$cv_origin/assets/missing-cv-asset.css" | grep -Ex '403|404'
```

Confirm the certificate and page for the apex hostname on the new distribution before cutover. This request sends `hakimalai.com` as the TLS and HTTP hostname while connecting to CloudFront directly.

```bash
curl -fsS --connect-to "hakimalai.com:443:${cv_origin#https://}:443" https://hakimalai.com/deployment.json | jq -e --arg sha "$cv_sha" '.sha == $sha'
```

## Switch traffic and recover

1. In a separate reviewed infra change, add `terraform/cv-production.auto.tfvars` with `cv_cloudfront_cutover = true`. Run the manual `Deployment` workflow with the `cv-dns` target. Its plan should update only the existing apex `A` and `AAAA` records to aliases for the verified CV distribution. Check both alias targets in Route 53 after apply. Allow the prior 300-second Pages TTL to elapse, then set `cv_origin=https://hakimalai.com` and repeat the HTTP checks. Keep the fallback branch and Pages custom domain available for recovery.
2. For a DNS rollback, check the fallback origin first with `curl -fsS --resolve hakimalai.com:443:185.199.108.153 https://hakimalai.com/`. Confirm the expected Jekyll CV content, revert the cutover change, and apply the reviewed `cv-dns` plan. Verify the restored IPv4 and IPv6 records, HTTPS homepage, and PDF as caches expire. The CV distribution and populated bucket stay available for diagnosis.
3. For a later application rollback on AWS, revert the faulty CV change through the normal `main` release workflow. Verify the new release SHA and the served assets after invalidation.
