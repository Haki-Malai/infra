variable "cv_cloudfront_cutover" {
  type        = bool
  default     = false
  description = "Point the apex A and AAAA records to the CV distribution. Set false to restore GitHub Pages."
}

locals {
  cv_tags = { Project = "cv", Stage = "prod", ManagedBy = "terraform" }
}

resource "aws_acm_certificate" "cv" {
  provider          = aws.cloudfront
  domain_name       = var.domain_name
  validation_method = "DNS"
  tags              = local.cv_tags

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "cv_certificate" {
  for_each = {
    for option in aws_acm_certificate.cv.domain_validation_options : option.domain_name => option
  }
  zone_id = data.aws_route53_zone.primary.zone_id
  name    = each.value.resource_record_name
  type    = each.value.resource_record_type
  records = [each.value.resource_record_value]
  ttl     = 300
}

resource "aws_acm_certificate_validation" "cv" {
  provider                = aws.cloudfront
  certificate_arn         = aws_acm_certificate.cv.arn
  validation_record_fqdns = [for record in aws_route53_record.cv_certificate : record.fqdn]
}

resource "aws_s3_bucket" "cv" {
  bucket = "cv-prod-${data.aws_caller_identity.current.account_id}-${var.aws_region}"
  tags   = local.cv_tags
}

resource "aws_s3_bucket_public_access_block" "cv" {
  bucket                  = aws_s3_bucket.cv.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "cv" {
  bucket = aws_s3_bucket.cv.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "cv" {
  bucket = aws_s3_bucket.cv.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "cv" {
  bucket = aws_s3_bucket.cv.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "cv" {
  bucket = aws_s3_bucket.cv.id
  rule {
    id     = "bounded-version-history"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
  depends_on = [aws_s3_bucket_versioning.cv]
}

resource "aws_cloudfront_origin_access_control" "cv" {
  name                              = "cv-s3"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "cv" {
  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"
  aliases             = [var.domain_name]
  comment             = "CV production"
  price_class         = "PriceClass_100"
  wait_for_deployment = true
  tags                = local.cv_tags

  origin {
    domain_name              = aws_s3_bucket.cv.bucket_regional_domain_name
    origin_id                = "cv-s3"
    origin_access_control_id = aws_cloudfront_origin_access_control.cv.id
  }

  default_cache_behavior {
    target_origin_id       = "cv-s3"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    min_ttl                = 0
    default_ttl            = 300
    max_ttl                = 31536000
    forwarded_values {
      query_string = false
      cookies {
        forward = "none"
      }
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }
  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.cv.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }
}

resource "aws_s3_bucket_policy" "cv" {
  bucket = aws_s3_bucket.cv.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "CloudFrontReadOnly"
        Effect    = "Allow"
        Principal = { Service = "cloudfront.amazonaws.com" }
        Action    = "s3:GetObject"
        Resource  = "${aws_s3_bucket.cv.arn}/*"
        Condition = { StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.cv.arn } }
      },
      {
        Sid       = "RequireTLS"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.cv.arn, "${aws_s3_bucket.cv.arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      }
    ]
  })
  depends_on = [aws_s3_bucket_public_access_block.cv]
}

output "cv_cloudfront_domain_name" {
  description = "CloudFront hostname for checking the CV before the DNS cutover."
  value       = aws_cloudfront_distribution.cv.domain_name
}

output "cv_cloudfront_distribution_id" {
  description = "CloudFront distribution ID for CV releases."
  value       = aws_cloudfront_distribution.cv.id
}

output "cv_bucket_name" {
  description = "Private S3 bucket holding CV release files."
  value       = aws_s3_bucket.cv.id
}
