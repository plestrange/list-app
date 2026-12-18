# Nightly backups of the database, kept 7 days: the counterpart of Dead Bug's nightly
# Postgres dump. Firestore takes them itself; nothing in CI is involved.
#
# Restore by hand into a new database, check it, then copy across what's needed:
#   gcloud firestore backups list --location=us-west1
#   gcloud firestore databases restore --source-backup=BACKUP --destination-database=restored

resource "google_firestore_backup_schedule" "nightly" {
  database  = google_firestore_database.main.name
  retention = "604800s" # 7 days

  daily_recurrence {}
}
