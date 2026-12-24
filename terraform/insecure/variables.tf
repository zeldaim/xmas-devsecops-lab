variable "docker_host" {
  description = "Docker daemon address. Windows Docker Desktop: npipe:////./pipe/docker_engine, Linux/macOS: unix:///var/run/docker.sock"
  type        = string
  default     = "npipe:////./pipe/docker_engine"
}
