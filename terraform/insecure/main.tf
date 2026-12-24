# INTENTIONALLY INSECURE - lab only. Every [T*] tag is explained in docs/GUIDE.md.
# Run `terraform destroy` as soon as you finish the exercise.

terraform {
  required_version = ">= 1.6"
  required_providers {
    docker = {
      source = "kreuzwerker/docker"
      # [T1] No upper bound on the provider version.
      version = ">= 3.0"
    }
  }
}

provider "docker" {
  host = var.docker_host
}

# [T2] Hardcoded secret in code. It also ends up in plan output and in terraform.tfstate.
locals {
  db_password = "NorthPole2026!"
}

# [T3] One flat network: the proxy-less API and the DB sit together, everything can reach everything.
resource "docker_network" "workshop" {
  name = "workshop-insecure"
}

# [T4] Floating "latest" tag.
resource "docker_image" "postgres" {
  name = "postgres:latest"
}

resource "docker_image" "api" {
  name = "santa-workshop-api:insecure"
  build {
    context    = "${path.module}/../../app"
    dockerfile = "../docker/Dockerfile.insecure"
  }
}

resource "docker_container" "db" {
  name  = "workshop-db-insecure"
  image = docker_image.postgres.image_id

  env = [
    "POSTGRES_DB=workshop",
    "POSTGRES_USER=elf",
    "POSTGRES_PASSWORD=${local.db_password}",
  ]

  # [T5] Database port published to the host. In real incidents this is 0.0.0.0;
  #      here it is bound to 127.0.0.1 so the lab PC is not exposed to the LAN.
  ports {
    internal = 5432
    external = 5432
    ip       = "127.0.0.1"
  }

  networks_advanced {
    name = docker_network.workshop.name
  }
  # [T6] No memory/CPU limits, no health check, no restart policy.
}

resource "docker_container" "api" {
  name  = "workshop-api-insecure"
  image = docker_image.api.image_id

  env = [
    "DB_HOST=workshop-db-insecure",
    "DB_PASSWORD=${local.db_password}",
    "FLASK_DEBUG=1",
  ]

  # [T7] Privileged container: all capabilities, all devices -> trivial container escape.
  privileged = true

  # [T8] Docker socket mounted into the container -> full control of the Docker host.
  volumes {
    host_path      = "/var/run/docker.sock"
    container_path = "/var/run/docker.sock"
  }

  # [T9] App (Flask debug server) published directly, no reverse proxy, no rate limit.
  ports {
    internal = 5000
    external = 5000
    ip       = "127.0.0.1"
  }

  networks_advanced {
    name = docker_network.workshop.name
  }
  # [T10] Runs as root (image has no USER), writable root filesystem, default capabilities.
}
