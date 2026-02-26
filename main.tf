terraform {
  required_providers {
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = "~> 1.45"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.4"
    }
  }

  backend "s3" {
    bucket = "states"
    key    = "terraform.tfstate"

    ##  "access_key" and "secret_key" configurations are read from
    ##  AWS_ACCESES_KEY_ID and AWS_SECRET_ACCESS_KEY environment
    ##  variables accordingly

    region = "us-east-1"
    endpoints = {
      s3 = "https://s3.badhouseplants.net"
    }

    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    use_path_style              = true
  }
}

provider "hcloud" {
  ## Token is read from HCLOUD_TOKEN environment variable
}

variable "server_name" {
  type        = string
  description = "Name of the server"
}

variable "server_type" {
  type        = string
  description = "Hetzner server type"
  default     = "cx23"
}

variable "location" {
  type        = string
  description = "Hetzner location"
  default     = "hel1"
}

variable "image" {
  type        = string
  description = "OS image"
  default     = "rocky-10"
}

variable "ssh_key_algorithm" {
  description = "SSH key algorithm"
  type        = string
  default     = "ED25519"
}

variable "private_key_path" {
  description = "Where to store the generated private key"
  type        = string
  default     = "./.local/id_ed25519"
}

#################################
# Generate SSH Key Locally
#################################

resource "tls_private_key" "ssh_key" {
  algorithm = var.ssh_key_algorithm
}

#################################
# Save Private Key Locally
#################################

resource "local_file" "private_key" {
  filename        = var.private_key_path
  content         = tls_private_key.ssh_key.private_key_pem
  file_permission = "0600"
}

#################################
# Upload Public Key to Hetzner
#################################

resource "hcloud_ssh_key" "ssh_key" {
  name       = "opentofu-public-ssh-key"
  public_key = tls_private_key.ssh_key.public_key_openssh
}

#################################
# Create Server
#################################

resource "hcloud_server" "server" {
  name        = var.server_name
  server_type = var.server_type
  location    = var.location
  image       = var.image

  ssh_keys = [
    hcloud_ssh_key.ssh_key.id
  ]
}

# resource "local_known_hosts" "private_key" {
#   filename        = var.known_hosts_path
#   content         = tls_private_key.ssh_key.private_key_pem
#   file_permission = "0600"
# }

#################################
# Create Floating IP
#################################

resource "hcloud_floating_ip" "floating_ip" {
  type          = "ipv4"
  home_location = var.location
}

#################################
# Attach Floating IP to Server
#################################

resource "hcloud_floating_ip_assignment" "ip_assign" {
  floating_ip_id = hcloud_floating_ip.floating_ip.id
  server_id      = hcloud_server.server.id
}

resource "time_sleep" "wait_30_seconds" {
  depends_on = [hcloud_server.server]

  create_duration = "30s"
}

resource "terraform_data" "script_file" {
  depends_on = [time_sleep.wait_30_seconds]
  provisioner "local-exec" {
    command = "ssh-keygen -R ${hcloud_server.server.ipv4_address} && ssh -i ./.local/id_ed25519 root@${hcloud_server.server.ipv4_address} 'sudo ip addr add ${hcloud_floating_ip.floating_ip.ip_address} dev eth0'"
  }
}

#################################
# Outputs
#################################

output "public_key" {
  value = tls_private_key.ssh_key.public_key_openssh
}

output "private_key" {
  value     = tls_private_key.ssh_key.private_key_pem
  sensitive = true
}

output "instance" {
  value = hcloud_server.server
}

output "instancetwo" {
  value = hcloud_floating_ip.floating_ip
}