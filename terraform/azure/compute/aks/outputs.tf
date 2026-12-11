output "resource_group_name" {
  description = "Resource group of the cluster."
  value       = local.resource_group_name
}

output "cluster_id" {
  description = "Resource ID of the AKS cluster."
  value       = azurerm_kubernetes_cluster.this.id
}

output "cluster_name" {
  description = "Name of the AKS cluster."
  value       = azurerm_kubernetes_cluster.this.name
}

output "kubernetes_version" {
  description = "Kubernetes version running on the control plane."
  value       = azurerm_kubernetes_cluster.this.current_kubernetes_version
}

output "node_resource_group" {
  description = "Resource group AKS manages for nodes, load balancers and disks (do not edit it by hand)."
  value       = azurerm_kubernetes_cluster.this.node_resource_group
}

output "oidc_issuer_url" {
  description = "OIDC issuer URL, the issuer for workload identity federated credentials (foundation/rbac-identity: identity_federated_credentials)."
  value       = azurerm_kubernetes_cluster.this.oidc_issuer_url
}

output "kubelet_identity_object_id" {
  description = "Object ID of the kubelet identity (pulls images; give it AcrPull on other registries)."
  value       = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
}

output "cluster_identity_principal_id" {
  description = "Object ID of the control-plane identity (needs Network Contributor on subnets / public IPs it manages)."
  value       = azurerm_user_assigned_identity.aks.principal_id
}

output "get_credentials_command" {
  description = "Fetch a kubeconfig that signs in with Entra ID (needs kubelogin: az aks install-cli)."
  value       = "az aks get-credentials --resource-group ${local.resource_group_name} --name ${azurerm_kubernetes_cluster.this.name} --overwrite-existing && kubelogin convert-kubeconfig -l azurecli"
}
