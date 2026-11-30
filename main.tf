# main.tf - Terraform skapar strukturen och konfigurationen
# som backup.ps1 sedan läser och arbetar med.

terraform {
  required_providers {
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

# Resurs 1: konfigurationsfilen som backup.ps1 läser
resource "local_file" "config" {
  filename = "${path.module}/config.json"
  content = jsonencode({
    project_name       = var.project_name
    source_dir         = var.source_dir
    local_backup_dir   = var.local_backup_dir
    log_dir            = var.log_dir
    remote_host        = var.remote_host
    remote_port        = var.remote_port
    remote_user        = var.remote_user
    remote_dir         = var.remote_dir
    ssh_key_path       = pathexpand(var.ssh_key_path)
    max_backups_local  = var.max_backups_local
    max_backups_remote = var.max_backups_remote
  })
}

# Resurs 2: testfiler i källmappen (en fil per namn i listan)
resource "local_file" "testdata" {
  for_each = toset(var.test_files)

  filename = "${path.module}/${var.source_dir}/${each.value}"
  content  = "Testfil ${each.value} för ${var.project_name}\n"
}

# Resurs 3: lokal backupmapp (.keep gör att mappen skapas fast den är tom)
resource "local_file" "backup_keep" {
  filename = "${path.module}/${var.local_backup_dir}/.keep"
  content  = ""
}

# Resurs 4: loggmappen
resource "local_file" "log_keep" {
  filename = "${path.module}/${var.log_dir}/.keep"
  content  = ""
}
