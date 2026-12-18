variable "project_id" {
  description = "The GCP project everything runs in."
  type        = string
}

variable "region" {
  description = "GCP region for Firestore and everything else."
  type        = string
  default     = "us-west1" # Oregon
}

variable "billing_account" {
  description = "Billing account ID (XXXXXX-XXXXXX-XXXXXX) the project is billed to, for the budget alert."
  type        = string
}

variable "android_sha1_hashes" {
  description = "SHA-1 fingerprints (lowercase hex, no colons) of the keys the Android app is signed with; Google sign-in only works for these."
  type        = list(string)

  validation {
    condition     = length(var.android_sha1_hashes) > 0
    error_message = "Add the release signing key's SHA-1, or Google sign-in fails on every installed build."
  }
}

variable "github_repository" {
  description = "The GitHub repository (owner/name) whose main branch may deploy."
  type        = string
}
