variable "docker_host" {
  description = "Docker daemon address. Windows Docker Desktop: npipe:////./pipe/docker_engine, Linux/macOS: unix:///var/run/docker.sock"
  type        = string
  default     = "npipe:////./pipe/docker_engine"
}

variable "postgres_image" {
  description = "Pinned PostgreSQL image. Add @sha256:<digest> to make it immutable."
  type        = string
  default     = "postgres:17.2-alpine"

  validation {
    condition     = !endswith(var.postgres_image, ":latest") && length(split(":", var.postgres_image)) > 1
    error_message = "Use an explicit version tag (or digest), not latest."
  }
}

variable "nginx_image" {
  description = "Unprivileged nginx image (listens on 8080, runs as non-root)."
  type        = string
  default     = "nginxinc/nginx-unprivileged:1.27-alpine"

  validation {
    condition     = !endswith(var.nginx_image, ":latest") && length(split(":", var.nginx_image)) > 1
    error_message = "Use an explicit version tag (or digest), not latest."
  }
}

variable "proxy_port" {
  description = "Host port for the reverse proxy (bound to 127.0.0.1 only)."
  type        = number
  default     = 8080

  validation {
    condition     = var.proxy_port >= 1024 && var.proxy_port <= 65535
    error_message = "Use an unprivileged port between 1024 and 65535."
  }
}
