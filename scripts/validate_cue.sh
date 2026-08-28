#!/usr/bin/env bash
set -euo pipefail

check() {
  local schema="$1"
  local file="$2"

  echo "cue vet ${file} as ${schema}"
  cue vet -c cue/*.cue -d "${schema}" "${file}"
}

check '#CommunityBaseValues' projects/community/values/base.yaml
check '#CommunityEnvValues' projects/community/values/test.yaml
check '#CommunityTestProfileValues' projects/community/values/test.yaml
check '#CommunityEnvValues' projects/community/values/prod.yaml
check '#CommunityProdProfileValues' projects/community/values/prod.yaml
check '#CommunitySmokeValues' projects/community/values/test-helm-smoke.yaml
check '#CommunitySmokeTLSValues' projects/community/values/test-helm-tls-smoke.yaml
check '#CommunityNoTLSBootstrapValues' projects/community/values/prod-helm-bootstrap.yaml
check '#CommunityStaticHomesValues' projects/community/values/test-static-homes.yaml
check '#CommunityStaticHomesValues' projects/community/values/prod-static-homes.yaml
check '#CommunityOpenStackAuthzValues' projects/community/values/openstack-authz.yaml
check '#CommunityAccessValues' projects/community/values/test-access.yaml
check '#CommunityAccessValues' projects/community/values/prod-access.yaml
check '#MonitoringValues' projects/community/values/monitoring.yaml
check '#RegistryCacheValues' projects/community/values/registry-cache.yaml
check '#V2RegistryCacheValues' projects/csoc-v2/registry-cache/values.yaml

check '#Nairr250532BaseValues' projects/nairr250532/values/base.yaml
check '#Nairr250532ProdValues' projects/nairr250532/values/prod.yaml

check '#Soc260005LegacyBaseValues' projects/soc260005/values/base.yaml
check '#Soc260005EnvValues' projects/soc260005/values/staging.yaml
check '#Soc260005EnvValues' projects/soc260005/values/prod.yaml

check '#CommunityDummySecret' projects/community/secrets/test.sops.yaml
check '#MonitoringSecret' projects/community/secrets/monitoring.sops.yaml
check '#CommunityBuildRegistryRgwSecret' projects/community/secrets/registry-community-build-rgw.sops.yaml
check '#CommunityBuildRegistryHttpSecret' projects/community/secrets/registry-community-build-http.sops.yaml
check '#CommunityBuildRegistryHtpasswdSecret' projects/community/secrets/registry-community-build-htpasswd.sops.yaml
check '#CommunityBuildRegistryTlsSecret' projects/community/secrets/registry-community-build-tls.sops.yaml
check '#CommunityBuildRegistryPullSecret' projects/community/secrets/registry-community-build-pull.sops.yaml
check '#CommunityBuildRegistryPullSecret' projects/community/secrets/registry-community-build-pull-prod.sops.yaml
check '#CommunityBinderHubBuildPodsDockerConfigSecret' projects/community/secrets/binderhub-build-pods-docker-config.sops.yaml
check '#CommunityBinderHubBuildPodsDockerConfigSecret' projects/community/secrets/binderhub-build-pods-docker-config-prod.sops.yaml
check '#CommunityBinderHubHubApiTokenSecret' projects/community/secrets/binderhub-hub-api-token.sops.yaml
check '#CommunityBinderHubHubApiTokenSecret' projects/community/secrets/binderhub-hub-api-token-prod.sops.yaml
check '#CommunityBinderHubHubServiceTokenValues' projects/community/secrets/binderhub-hub-service-token.values.sops.yaml
check '#CommunityBinderHubHubServiceTokenValues' projects/community/secrets/binderhub-hub-service-token-prod.values.sops.yaml
check '#CommunityAccessSecret' projects/community/secrets/test-access.sops.yaml
check '#CommunityAccessSecret' projects/community/secrets/prod-access.sops.yaml
check '#CommunityTra230023OutpostUsersSecret' projects/community/secrets/tra230023-outpost-users-test.sops.yaml
check '#CommunityTra230023OutpostSshSecret' projects/community/secrets/tra230023-outpost-ssh-test.sops.yaml
check '#CommunityOpenStackMembershipReaderSecret' projects/community/secrets/community-openstack-membership-reader-test.sops.yaml
check '#Nairr250532ProdSecret' projects/nairr250532/secrets/prod.sops.yaml
check '#Soc260005DummySecret' projects/soc260005/secrets/staging.sops.yaml
check '#Soc260005DummySecret' projects/soc260005/secrets/prod.sops.yaml

echo "cue validation passed"
