output "api_url" {
  value = "http://127.0.0.1:5000/wishes"
}

# [T11] Secret exposed as a plain output (printed after every apply).
output "db_password" {
  value = local.db_password
}
