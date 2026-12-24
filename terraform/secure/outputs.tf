output "api_url" {
  value = "http://127.0.0.1:${var.proxy_port}/wishes"
}

# [T11 fix] The password is never output. If you need it during the lab,
# read .secrets/db_password on the local machine instead.
output "db_password_file" {
  value = local_sensitive_file.db_password.filename
}
