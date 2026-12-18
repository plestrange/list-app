# The app's database. Both phones read and write it directly; the security rules
# (../firestore.rules, deployed by .github/workflows/rules.yml) decide who sees what.
#
# Delete protection is on, and destroying this config leaves the database alone
# (ABANDON): deleting it would delete every list and note.

resource "google_firestore_database" "main" {
  name                    = "(default)"
  location_id             = var.region
  type                    = "FIRESTORE_NATIVE"
  delete_protection_state = "DELETE_PROTECTION_ENABLED"
  deletion_policy         = "ABANDON"
  depends_on              = [google_firebase_project.this]
}
