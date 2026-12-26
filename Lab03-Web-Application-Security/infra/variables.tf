variable "your_name" {
  description = "Your name appened to the resource name"
  type        = string
}

variable "location" {
  description = "The location for the resources"
  type        = string
}

variable "admin_username" {
  description = "The admin username for the virtual machine"
  type        = string
}

variable "admin_password" {
  description = "The admin password for the virtual machine"
  type        = string
  sensitive   = true
}

variable "source_image_reference" {
  description = "The source image reference for the virtual machine"
  type        = any
}
