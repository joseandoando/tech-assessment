terraform {
  required_version = ">= 1.6.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }
}

provider "google" {
  project = "floci-local"
  region  = "us-central1"

  access_token = "fake-token"

  service_usage_custom_endpoint     = "http://floci:4588/v1/"
  resource_manager_custom_endpoint  = "http://floci:4588/v1/"
  cloud_run_v2_custom_endpoint      = "http://floci:4588/v2/"
}
