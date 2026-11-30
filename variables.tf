# variables.tf - Alla inställningar för backuplösningen samlade på ett ställe.
# Ändra ett värde här (eller med -var) så ändras skriptets beteende
# utan att backup.ps1 behöver röras.

# --- Projekt ---
variable "project_name" {
  description = "Namn på projektet, används i namnet på backup-filerna"
  type        = string
  default     = "nordbyran"
}

# --- Lokala mappar (relativt projektmappen) ---
variable "source_dir" {
  description = "Mappen som ska säkerhetskopieras"
  type        = string
  default     = "data"
}

variable "local_backup_dir" {
  description = "Mappen där backuperna sparas lokalt innan de skickas"
  type        = string
  default     = "backups"
}

variable "log_dir" {
  description = "Mappen där loggfilen sparas"
  type        = string
  default     = "logs"
}

# --- Backupservern (BACKUP01) ---
variable "remote_host" {
  description = "IP-adress till backupservern"
  type        = string
  default     = "192.168.1.232"
}

variable "remote_port" {
  description = "SSH-port på backupservern"
  type        = number
  default     = 2222

  validation {
    condition     = var.remote_port >= 1 && var.remote_port <= 65535
    error_message = "remote_port måste vara mellan 1 och 65535."
  }
}

variable "remote_user" {
  description = "Användaren som skriptet loggar in som på backupservern"
  type        = string
  default     = "backupuser"
}

variable "remote_dir" {
  description = "Mappen på backupservern där backuperna sparas"
  type        = string
  default     = "/srv/backups/nordbyran"
}

variable "ssh_key_path" {
  description = "Sökväg till den privata SSH-nyckeln som skriptet använder"
  type        = string
  default     = "~/.ssh/nordbyran_backup"
}

# --- Hur många backuper som sparas ---
variable "max_backups_local" {
  description = "Antal backuper som sparas lokalt"
  type        = number
  default     = 3

  validation {
    condition     = var.max_backups_local >= 1
    error_message = "max_backups_local måste vara minst 1."
  }
}

variable "max_backups_remote" {
  description = "Antal backuper som sparas på backupservern"
  type        = number
  default     = 7

  validation {
    condition     = var.max_backups_remote >= 1
    error_message = "max_backups_remote måste vara minst 1."
  }
}

# --- Testdata (simulerar kundens filer i labbmiljön) ---
variable "test_files" {
  description = "Testfiler som skapas i källmappen"
  type        = list(string)
  default     = ["bokforing.txt", "avtal.txt", "kundregister.txt"]
}
