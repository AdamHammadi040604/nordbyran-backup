# outputs.tf - Visar resultatet efter terraform apply

output "config_file" {
  description = "Sökväg till konfigurationsfilen"
  value       = local_file.config.filename
}

output "backup_target" {
  description = "Vart backuperna skickas"
  value       = "${var.remote_user}@${var.remote_host}:${var.remote_port}${var.remote_dir}"
}

output "summary" {
  description = "Sammanfattning"
  value       = "Projekt '${var.project_name}': ${var.source_dir}/ säkerhetskopieras. Sparar ${var.max_backups_local} lokalt och ${var.max_backups_remote} på servern."
}
