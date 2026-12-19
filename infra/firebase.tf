# Firebase on the same project: sign-in for the app, and Hosting for the web version
# (deployed by app/tool/deploy_web.sh to the default site, https://PROJECT.web.app, which
# Firebase made with the project).

resource "google_firebase_project" "this" {
  provider   = google-beta
  project    = var.project_id
  depends_on = [google_project_service.this]
}

# Firebase Authentication. The Google sign-in provider itself is switched on
# once in the Firebase console, which also creates its OAuth client. Sign-up stays open:
# closing it would mean making both Google accounts by hand first. Instead, every Firestore
# rule requires a members/{uid} document that only the owner can add.
resource "google_identity_platform_config" "auth" {
  project = var.project_id

  authorized_domains = [
    "localhost",
    "${var.project_id}.firebaseapp.com",
    "${var.project_id}.web.app",
  ]

  depends_on = [google_firebase_project.this]
}

resource "google_firebase_web_app" "browser" {
  provider        = google-beta
  project         = var.project_id
  display_name    = "Lists (web)"
  api_key_id      = google_apikeys_key.web.uid
  deletion_policy = "DELETE"
  depends_on      = [google_firebase_project.this]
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

# The services both apps' API keys may call: signing in (Identity Toolkit, and Secure Token to
# refresh it), Firestore, and Firebase Installations.
locals {
  app_api_targets = [
    "identitytoolkit.googleapis.com",
    "securetoken.googleapis.com",
    "firestore.googleapis.com",
    "firebaseinstallations.googleapis.com",
  ]
}

# The API key built into the Android app, limited to what the app uses: signing in (Identity Toolkit,
# and Secure Token to refresh it), Firestore, and Firebase Installations. The Android
# restriction only checks the package name and signing SHA-1 a request claims, which anyone
# can copy from the APK, so this cuts down casual misuse but is NOT access control. Signing in
# is open to any Google account too. What keeps strangers out is the member allowlist in
# ../firestore.rules. Giving the key to the Android app (api_key_id above) stops Firebase
# making an unrestricted one.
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
      for_each = local.app_api_targets
      content {
        service = api_targets.value
      }
    }
  }

  depends_on = [google_project_service.this]
}

# The web app's API key, which every visitor's browser downloads with the page. Browsers may
# only use it from the site, from the sign-in pages on PROJECT.firebaseapp.com that the Google
# popup opens, and from localhost (flutter run -d chrome). Like the Android key this is NOT
# access control: anything outside a browser can claim any referrer. The member allowlist in
# ../firestore.rules is what keeps strangers out. Firebase's auto-made "Browser key" isn't
# used once the web app has this one, and can be deleted by hand (README).
resource "google_apikeys_key" "web" {
  name         = "lists-web"
  display_name = "Lists web app"

  restrictions {
    browser_key_restrictions {
      allowed_referrers = [
        "https://${var.project_id}.web.app/*",
        "https://${var.project_id}.firebaseapp.com/*",
        "http://localhost:*/*",
      ]
    }

    dynamic "api_targets" {
      for_each = local.app_api_targets
      content {
        service = api_targets.value
      }
    }
  }

  depends_on = [google_project_service.this]
}
