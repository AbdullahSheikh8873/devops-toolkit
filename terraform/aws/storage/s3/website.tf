# ---------------------------------------------------------------------------
# Optional static website variant (public, HTTP only)
# ---------------------------------------------------------------------------
resource "aws_s3_bucket_website_configuration" "this" {
  count = var.enable_website ? 1 : 0

  bucket = aws_s3_bucket.this.id

  index_document {
    suffix = var.website_index_document
  }

  error_document {
    key = var.website_error_document
  }

  lifecycle {
    precondition {
      condition     = var.sse_algorithm == "AES256"
      error_message = "The static website variant needs sse_algorithm = \"AES256\": anonymous readers cannot decrypt SSE-KMS objects."
    }
  }
}
