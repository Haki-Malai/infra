# GitHub Pages Sites

This repo manages DNS for the GitHub Pages sites. Application source, build
pipelines, and Pages content stay in their own repositories.

## Sites

- `hakimalai.com`: root CV site. Pages serves as the fallback during the [AWS migration](cv.md).
- `qr.hakimalai.com`: QR project.
- PACKETLOSS uses S3/CloudFront at `packetloss.hakimalai.com` and
  `dev.packetloss.hakimalai.com`; see [the deployment runbook](packetloss.md).

## DNS Model

- Apex `hakimalai.com`: GitHub Pages `A` and `AAAA` records by default. `cv_cloudfront_cutover = true` switches both to CV CloudFront aliases.
- `qr.hakimalai.com`: GitHub Pages `A` and `AAAA` records.
- `packetloss.hakimalai.com`: CloudFront `A`/`AAAA` aliases.
- `dev.packetloss.hakimalai.com`: CloudFront `A`/`AAAA` aliases.

## Boundaries

GitHub Pages settings are not managed here yet. Import them only after the
current remote Pages build modes and custom-domain settings are verified.
