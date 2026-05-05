output "cluster_id" {
  description = "Magnum cluster UUID"
  value       = openstack_containerinfra_cluster_v1.main.id
}

output "cluster_name" {
  description = "Magnum cluster name"
  value       = openstack_containerinfra_cluster_v1.main.name
}

output "kubeconfig_path" {
  description = "Local kubeconfig file path emitted by OpenTofu"
  value       = local_file.kubeconfig.filename
}

output "kubeconfig_raw" {
  description = "Raw kubeconfig content from Magnum"
  value       = openstack_containerinfra_cluster_v1.main.kubeconfig.raw_config
  sensitive   = true
}
