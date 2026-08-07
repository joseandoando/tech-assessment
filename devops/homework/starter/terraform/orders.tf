variable "orders_image" {
  description = "Immutable orders image reference"
  type        = string
  default     = "ghcr.io/joseandoando/orders@sha256:58a5805ab11b9b01527a6db204ed8a683472118912a8f211af9928870b80f688"
}

resource "google_cloud_run_v2_service" "orders" {
  name                = "staging-orders"
  location            = "us-central1"
  deletion_protection = false
  ingress             = "INGRESS_TRAFFIC_ALL"

  template {
    scaling {
      min_instance_count = 0
      max_instance_count = 1
    }

    containers {
      image = var.orders_image

      ports {
        container_port = 8080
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

      env {
        name  = "NOTIFICATIONS_API_TOKEN_SECRET_ID"
        value = "notifications-api-token"
      }

      env {
        name  = "INVENTORY_BASE_URL"
        value = "http://floci:4588/run/v2/projects/floci-local/locations/us-central1/services/staging-inventory"
      }

      env {
        name  = "NOTIFICATIONS_BASE_URL"
        value = "http://floci:4588/run/v2/projects/floci-local/locations/us-central1/services/staging-notifications"
      }
    }
  }

  depends_on = [
    google_project_service.cloud_run,
    google_project_service.secret_manager,
    google_cloud_run_v2_service.inventory,
    google_cloud_run_v2_service.notifications,
  ]
}

output "orders_url" {
  value = google_cloud_run_v2_service.orders.uri
}
