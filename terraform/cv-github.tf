resource "github_repository_environment" "cv_prod" {
  repository  = "cv"
  environment = "prod"
  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }
}

resource "github_repository_environment_deployment_policy" "cv_main" {
  repository     = github_repository_environment.cv_prod.repository
  environment    = github_repository_environment.cv_prod.environment
  branch_pattern = "main"
}

resource "aws_iam_role" "cv_deploy" {
  name = "cv-prod-deploy"
  path = "/cv/"
  tags = local.cv_tags
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Federated = var.github_oidc_provider_arn != "" ? var.github_oidc_provider_arn : aws_iam_openid_connect_provider.github[0].arn
      }
      Action = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:${var.github_owner}/${github_repository_environment.cv_prod.repository}:environment:${github_repository_environment.cv_prod.environment}"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "cv_deploy" {
  name = "publish-site"
  role = aws_iam_role.cv_deploy.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetBucketLocation"]
        Resource = aws_s3_bucket.cv.arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "${aws_s3_bucket.cv.arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation", "cloudfront:GetDistribution"]
        Resource = aws_cloudfront_distribution.cv.arn
      }
    ]
  })
}

resource "github_actions_environment_variable" "cv_prod" {
  for_each = {
    AWS_REGION                 = var.aws_region
    AWS_ROLE_ARN               = aws_iam_role.cv_deploy.arn
    S3_BUCKET                  = aws_s3_bucket.cv.id
    CLOUDFRONT_DISTRIBUTION_ID = aws_cloudfront_distribution.cv.id
    SITE_URL                   = "https://${var.domain_name}"
  }
  repository    = github_repository_environment.cv_prod.repository
  environment   = github_repository_environment.cv_prod.environment
  variable_name = each.key
  value         = each.value
}
