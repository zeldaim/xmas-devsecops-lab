# Hardened version of the same workshop. Each "fix" comment points to the insecure tag it resolves.

terraform {
  required_version = ">= 1.6"
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.0" # [T1 fix] bounded provider version; commit .terraform.lock.hcl
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

provider "docker" {
  host = var.docker_host
}

# ---------------------------------------------------------------------------
# [T2 fix] Secret is generated, never written in code. It is handed to the
# containers as a read-only file (POSTGRES_PASSWORD_FILE / DB_PASSWORD_FILE),
# not as an environment variable that shows up in `docker inspect`.
# Note: the value is still stored in terraform.tfstate -> keep state encrypted
# (remote backend with encryption, or at least never commit the state file).
# ---------------------------------------------------------------------------
resource "random_password" "db" {
  length  = 32
  special = false
}

resource "local_sensitive_file" "db_password" {
  content         = random_password.db.result
  filename        = "${path.module}/.secrets/db_password"
  # 0444 so the non-root API user (UID 10001) can read the bind-mounted file on Linux hosts.
  # The .secrets directory itself is gitignored and should stay on the local machine only.
  file_permission = "0444"
}

locals {
  secret_dir   = abspath("${path.module}/.secrets")
  common_labels = {
    project = "santa-secure-workshop"
    variant = "secure"
  }
}

# [T3 fix] Two networks. "backend" is internal: no route to the host or internet.
resource "docker_network" "frontend" {
  name = "workshop-frontend"
}

resource "docker_network" "backend" {
  name     = "workshop-backend"
  internal = true
}

# [T4 fix] Pinned versions (pin digests in CI with `name = "postgres:17.2-alpine@sha256:..."`).
resource "docker_image" "postgres" {
  name         = var.postgres_image
  keep_locally = true
}

resource "docker_image" "nginx" {
  name         = var.nginx_image
  keep_locally = true
}

resource "docker_image" "api" {
  name = "santa-workshop-api:secure"
  build {
    context    = "${path.module}/../../app"
    dockerfile = "../docker/Dockerfile.secure"
  }
}

# ----------------------------- database -----------------------------------
resource "docker_container" "db" {
  name    = "workshop-db"
  image   = docker_image.postgres.image_id
  restart = "unless-stopped"

  env = [
    "POSTGRES_DB=workshop",
    "POSTGRES_USER=elf",
    "POSTGRES_PASSWORD_FILE=/run/secrets/db_password",
  ]

  mounts {
    type      = "bind"
    source    = local.secret_dir
    target    = "/run/secrets"
    read_only = true
  }

  # [T5 fix] No `ports` block: the DB is reachable only from the internal backend network.
  networks_advanced {
    name = docker_network.backend.name
  }

  # [T6 fix] Resource limits and health check.
  memory = 512
  healthcheck {
    test     = ["CMD-SHELL", "pg_isready -U elf -d workshop"]
    interval = "10s"
    timeout  = "3s"
    retries  = 5
  }

  security_opts = ["no-new-privileges:true"]

  dynamic "labels" {
    for_each = local.common_labels
    content {
      label = labels.key
      value = labels.value
    }
  }

  depends_on = [local_sensitive_file.db_password]
}

# ------------------------------- API --------------------------------------
resource "docker_container" "api" {
  name    = "workshop-api"
  image   = docker_image.api.image_id
  restart = "unless-stopped"

  env = [
    "DB_HOST=workshop-db",
    "DB_PASSWORD_FILE=/run/secrets/db_password",
  ]

  mounts {
    type      = "bind"
    source    = local.secret_dir
    target    = "/run/secrets"
    read_only = true
  }

  # [T10 fix] Non-root user, read-only root FS, all capabilities dropped, no privilege escalation.
  user      = "10001:10001"
  read_only = true
  tmpfs = {
    "/tmp" = "rw,noexec,nosuid,size=16m"
  }
  capabilities {
    drop = ["ALL"]
  }
  security_opts = ["no-new-privileges:true"]
  # [T7 fix] privileged is left at its default (false). [T8 fix] no docker.sock mount.

  memory     = 256
  cpu_shares = 512

  # API joins both networks: backend to reach the DB, frontend to be reached by nginx.
  networks_advanced {
    name = docker_network.backend.name
  }
  networks_advanced {
    name = docker_network.frontend.name
  }

  dynamic "labels" {
    for_each = local.common_labels
    content {
      label = labels.key
      value = labels.value
    }
  }

  depends_on = [docker_container.db]
}

# ------------------------------ proxy -------------------------------------
# [T9 fix] Only the reverse proxy is published, on localhost, with headers and rate limiting.
resource "docker_container" "proxy" {
  name    = "workshop-proxy"
  image   = docker_image.nginx.image_id
  restart = "unless-stopped"

  mounts {
    type      = "bind"
    source    = abspath("${path.module}/../../nginx/nginx.conf")
    target    = "/etc/nginx/nginx.conf"
    read_only = true
  }

  ports {
    internal = 8080
    external = var.proxy_port
    ip       = "127.0.0.1"
  }

  read_only = true
  tmpfs = {
    "/tmp" = "rw,noexec,nosuid,size=16m"
  }
  capabilities {
    drop = ["ALL"]
  }
  security_opts = ["no-new-privileges:true"]
  memory        = 128

  networks_advanced {
    name = docker_network.frontend.name
  }

  dynamic "labels" {
    for_each = local.common_labels
    content {
      label = labels.key
      value = labels.value
    }
  }

  depends_on = [docker_container.api]
}
