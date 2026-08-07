terraform {
  required_version = ">= 1.6.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.36"
    }
  }
}

provider "google" {
  project = "floci-local"
  region  = "us-central1"

  access_token          = "fake-token"
  user_project_override = false

  iam_custom_endpoint                 = "http://floci:4588/"
  iam_beta_custom_endpoint            = "http://floci:4588/v1/"
  secret_manager_custom_endpoint      = "http://floci:4588/v1/"
  service_usage_custom_endpoint       = "http://floci:4588/v1/"
  resource_manager_custom_endpoint    = "http://floci:4588/v1/"
  cloud_run_custom_endpoint           = "http://floci:4588/v2/"
  cloud_run_v2_custom_endpoint        = "http://floci:4588/v2/"
}
