variable "notifications_image" {
  description = "Immutable notifications image reference"
  type        = string
  default     = "ghcr.io/joseandoando/notifications@sha256:51ecf8c3bea5047d7b5404331eab9c3d5c3d64fb3a3198594e10cc2fe165f7d6"
}

resource "google_cloud_run_v2_service" "notifications" {
  name                = "${var.environment}-notifications"
  location            = "us-central1"
  deletion_protection = false
  ingress             = "INGRESS_TRAFFIC_ALL"

  template {
    scaling {
      min_instance_count = 0
      max_instance_count = 1
    }

    containers {
      image = var.notifications_image

      ports {
        container_port = 8082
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
        name  = "NOTIFICATIONS_API_TOKEN_SECRET_ID"
        value = "notifications-api-token"
      }
    }
  }

  depends_on = [
    google_project_service.cloud_run,
    google_project_service.secret_manager,
  ]
}

output "notifications_url" {
  value = google_cloud_run_v2_service.notifications.uri
}
