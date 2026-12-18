# Firebase on the same project: sign-in for the app.

resource "google_firebase_project" "this" {
  provider   = google-beta
  project    = var.project_id
  depends_on = [google_project_service.this]
}

# Firebase Authentication. The Google sign-in provider itself is switched on
# once in the Firebase console, which also creates its OAuth client.
resource "google_identity_platform_config" "auth" {
  project = var.project_id

  authorized_domains = [
    "localhost",
    "${var.project_id}.firebaseapp.com",
  ]

  depends_on = [google_firebase_project.this]
}

resource "google_firebase_android_app" "phone" {
  provider        = google-beta
  project         = var.project_id
  display_name    = "Lists (Android)"
  package_name    = "com.plestrange.lists"
  sha1_hashes     = var.android_sha1_hashes
  api_key_id      = google_apikeys_key.android.uid
  deletion_policy = "DELETE"
  depends_on      = [google_firebase_project.this]
}

# The API key built into the app. Anyone with the APK can read it, so it only works from this
# app signed with our key, and only for what the app uses: signing in (Identity Toolkit, and
# Secure Token to refresh it), Firestore, and Firebase Installations. The Firestore rules are
# still what protects the data; this stops the key being used from anywhere else. Giving it
# to the Android app (api_key_id above) stops Firebase making an unrestricted one.
resource "google_apikeys_key" "android" {
  name         = "lists-android"
  display_name = "Lists Android app"

  restrictions {
    android_key_restrictions {
      dynamic "allowed_applications" {
        for_each = var.android_sha1_hashes
        content {
          package_name     = "com.plestrange.lists"
          sha1_fingerprint = allowed_applications.value
        }
      }
    }

    dynamic "api_targets" {
      for_each = [
        "identitytoolkit.googleapis.com",
        "securetoken.googleapis.com",
        "firestore.googleapis.com",
        "firebaseinstallations.googleapis.com",
      ]
      content {
        service = api_targets.value
      }
    }
  }

  depends_on = [google_project_service.this]
}
