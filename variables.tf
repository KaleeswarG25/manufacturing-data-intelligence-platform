variable "location" {
  description = "Azure deployment region"
  type        = string
  default     = "eastus"
}

variable "resource_group_name" {
  description = "Resource group for the data platform"
  type        = string
  default     = "rg-mfg-data-dev-eastus"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "project_name" {
  type    = string
  default = "mfg-data-platform"
}

variable "common_tags" {
  type = map(string)

  default = {
    Project     = "manufacturing-data-intelligence"
    Environment = "dev"
    Module      = "09-data-engineering"
    ManagedBy   = "terraform"
  }
}
