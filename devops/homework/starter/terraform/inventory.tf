variable "inventory_image" {
  description = "Immutable inventory image reference"
  type        = string
  default     = "ghcr.io/joseandoando/inventory@sha256:d487c1491cdbf15a6bbceb7d4023a3aa88807e53fce67af540275a27dda010fb"
}

resource "google_cloud_run_v2_service" "inventory" {
  name                = "${var.environment}-inventory"
  location            = "us-central1"
  deletion_protection = false
  ingress             = "INGRESS_TRAFFIC_ALL"

  template {
    scaling {
      min_instance_count = 0
      max_instance_count = 1
    }

    containers {
      image = var.inventory_image

      ports {
        container_port = 8081
      }

      env {
        name  = "GCP_PROJECT_ID"
        value = "floci-local"
      }

      env {
        name  = "SECRET_MANAGER_EMULATOR_HOST"
        value = "floci:4588"
      }

      env {
        name  = "INVENTORY_API_TOKEN_SECRET_ID"
        value = "inventory-api-token"
      }
    }
  }

  depends_on = [
    google_project_service.cloud_run,
    google_project_service.secret_manager,
  ]
}

output "inventory_url" {
  value = google_cloud_run_v2_service.inventory.uri
}
