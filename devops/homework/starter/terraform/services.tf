resource "google_project_service" "cloud_run" {
  project            = "floci-local"
  service            = "run.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "secret_manager" {
  project            = "floci-local"
  service            = "secretmanager.googleapis.com"
  disable_on_destroy = false
}
