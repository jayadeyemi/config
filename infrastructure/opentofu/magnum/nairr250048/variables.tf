variable "cluster_name" {
  description = "Magnum cluster name"
  type        = string
  default     = "nairr250048-jhub"
}

variable "cluster_template_id" {
  description = "Magnum cluster template UUID"
  type        = string
}

variable "keypair_name" {
  description = "OpenStack keypair name"
  type        = string
}

variable "network_name" {
  description = "OpenStack network name to attach cluster"
  type        = string
  default     = "auto_allocated_network"
}

variable "master_count" {
  description = "Number of control-plane nodes"
  type        = number
  default     = 3
}

variable "master_flavor" {
  description = "Flavor for control-plane nodes"
  type        = string
  default     = "m3.quad"
}

variable "worker_count" {
  description = "Number of default worker nodes"
  type        = number
  default     = 1
}

variable "worker_flavor" {
  description = "Flavor for default workers"
  type        = string
  default     = "m3.quad"
}

variable "cluster_labels" {
  description = "Magnum cluster labels"
  type        = map(string)
  default = {
    auto_scaling_enabled   = "true"
    min_node_count         = "1"
    max_node_count         = "3"
    kube_dashboard_enabled = "false"
    monitoring_enabled     = "false"
  }
}

# ──────────────────────────────────────────────────────────────
# DECIDE: which nodegroups you need
#   - user-cpu is almost always needed
#   - user-gpu-1 if your workshop uses GPUs
#   - user-gpu-2 only if you need a second GPU pool
# ──────────────────────────────────────────────────────────────
variable "nodegroups" {
  description = "Additional Magnum nodegroups"
  type = map(object({
    flavor_id      = string
    node_count     = number
    min_node_count = number
    max_node_count = number
    labels         = map(string)
  }))
  default = {
    user-cpu = {
      flavor_id      = "m3.quad"
      node_count     = 1
      min_node_count = 1
      max_node_count = 5
      labels = {
        auto_scaling_enabled = "true"
        boot_volume_size     = "200"
      }
    }
    # DECIDE: uncomment if you need GPU nodes
    # user-gpu-1 = {
    #   flavor_id      = "g3.xl"
    #   node_count     = 1
    #   min_node_count = 1
    #   max_node_count = 5
    #   labels = {
    #     auto_scaling_enabled = "true"
    #     boot_volume_size     = "200"
    #   }
    # }
  }
}
