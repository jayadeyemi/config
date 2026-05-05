data "openstack_networking_network_v2" "cluster_net" {
  name = var.network_name
}

resource "openstack_containerinfra_cluster_v1" "main" {
  name                = var.cluster_name
  cluster_template_id = var.cluster_template_id

  master_count       = var.master_count
  master_flavor      = var.master_flavor
  node_count         = var.worker_count
  flavor             = var.worker_flavor
  docker_volume_size = 20

  keypair       = var.keypair_name
  fixed_network = data.openstack_networking_network_v2.cluster_net.id
  fixed_subnet  = data.openstack_networking_network_v2.cluster_net.subnets[0]

  labels = var.cluster_labels
}

resource "openstack_containerinfra_nodegroup_v1" "nodegroups" {
  for_each = var.nodegroups

  cluster_id     = openstack_containerinfra_cluster_v1.main.id
  name           = each.key
  flavor_id      = each.value.flavor_id
  node_count     = each.value.node_count
  min_node_count = each.value.min_node_count
  max_node_count = each.value.max_node_count
  role           = "worker"
  labels         = each.value.labels
}

resource "local_file" "kubeconfig" {
  filename        = "${path.module}/kubeconfig-${var.cluster_name}"
  file_permission = "0600"
  content         = openstack_containerinfra_cluster_v1.main.kubeconfig.raw_config
}
