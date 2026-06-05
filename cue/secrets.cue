package validate

#EncryptedSopsValue: string & =~"^ENC\\[AES256_GCM,"

#SopsMetadata: {
	sops: {
		age: [...{
			recipient: string
			enc:       string
			...
		}] & [_, ...]
		lastmodified:        string
		mac:                 #EncryptedSopsValue
		unencrypted_suffix?: string
		version:             string
		...
	}
	...
}

#HubRuntimeSecrets: {
	hub: {
		cookieSecret: #EncryptedSopsValue
		config?: {
			CryptKeeper?: keys: [...#EncryptedSopsValue] & [_, ...]
			...
		}
		...
	}
	proxy: secretToken: #EncryptedSopsValue
	...
}

#CommunityDummySecret: #SopsMetadata & #HubRuntimeSecrets & {
	hub: config: DummyAuthenticator: password: #EncryptedSopsValue
	...
}

#Nairr250532ProdSecret: #SopsMetadata & #HubRuntimeSecrets & {
	hub: config: GitHubOAuthenticator: {
		client_id:     #EncryptedSopsValue
		client_secret: #EncryptedSopsValue
		...
	}
	...
}

#Soc260005DummySecret: #SopsMetadata & {
	hub: config: DummyAuthenticator: password: #EncryptedSopsValue
	...
}

#MonitoringSecret: #SopsMetadata & {
	grafana: admin: {
		existingSecret: #EncryptedSopsValue
		userKey:        #EncryptedSopsValue
		passwordKey:    #EncryptedSopsValue
		...
	}
	extraManifests: [...{
		apiVersion: #EncryptedSopsValue
		kind:       #EncryptedSopsValue
		metadata: {
			name:      #EncryptedSopsValue
			namespace: #EncryptedSopsValue
			...
		}
		type: #EncryptedSopsValue
		stringData: [string]: #EncryptedSopsValue
		...
	}] & [_, ...]
	...
}

#KubernetesSecret: #SopsMetadata & {
	apiVersion: "v1"
	kind:       "Secret"
	metadata: {
		name:      #NonEmpty
		namespace: #NonEmpty
		...
	}
	type?: #NonEmpty
	...
}

#CommunityBuildRegistryRgwSecret: #KubernetesSecret & {
	metadata: {
		name:      "registry-community-build-rgw"
		namespace: "registry-community-build"
	}
	data: {
		AWS_REGION:            #EncryptedSopsValue
		AWS_ENDPOINT:          #EncryptedSopsValue
		S3_BUCKET:             #EncryptedSopsValue
		AWS_ACCESS_KEY_ID:     #EncryptedSopsValue
		AWS_SECRET_ACCESS_KEY: #EncryptedSopsValue
		...
	}
}

#CommunityBuildRegistryHttpSecret: #KubernetesSecret & {
	metadata: {
		name:      "registry-community-build-http"
		namespace: "registry-community-build"
	}
	data: httpSecret: #EncryptedSopsValue
}

#CommunityBuildRegistryHtpasswdSecret: #KubernetesSecret & {
	metadata: {
		name:      "registry-community-build-htpasswd"
		namespace: "registry-community-build"
	}
	data: htpasswd: #EncryptedSopsValue
}

#CommunityBuildRegistryTlsSecret: #KubernetesSecret & {
	metadata: {
		name:      "registry-community-build-tls"
		namespace: "registry-community-build"
	}
	type: "kubernetes.io/tls"
	data: {
		"tls.crt": #EncryptedSopsValue
		"tls.key": #EncryptedSopsValue
	}
}

#CommunityBuildRegistryPullSecret: #KubernetesSecret & {
	metadata: {
		name:      "registry-community-build-pull"
		namespace: "jhub-test" | "jhub-prod"
	}
	type: "kubernetes.io/dockerconfigjson"
	data: ".dockerconfigjson": #EncryptedSopsValue
}

#CommunityBinderHubBuildPodsDockerConfigSecret: #KubernetesSecret & {
	metadata: {
		name:      "build-pods-docker-config"
		namespace: "jhub-test" | "jhub-prod"
	}
	type: "Opaque"
	data: "config.json": #EncryptedSopsValue
}

#CommunityBinderHubHubApiTokenSecret: #KubernetesSecret & {
	metadata: {
		name:      "binderhub-hub-api-token"
		namespace: "jhub-test" | "jhub-prod"
	}
	type: "Opaque"
	data: token: #EncryptedSopsValue
}

#CommunityBinderHubHubServiceTokenValues: #SopsMetadata & {
	hub: services: binder: apiToken: #EncryptedSopsValue
}

#CommunityTra230023OutpostUsersSecret: #KubernetesSecret & {
	metadata: {
		name:      "tra230023-outpost-users"
		namespace: "jhub-test"
	}
	type: "Opaque"
	stringData: {
		usernames: #EncryptedSopsValue
		passwords: #EncryptedSopsValue
	}
}

#CommunityTra230023OutpostSshSecret: #KubernetesSecret & {
	metadata: {
		name:      "tra230023-outpost-ssh"
		namespace: "jhub-test"
	}
	type: "Opaque"
	stringData: id_ed25519: #EncryptedSopsValue
}

#CommunityOpenStackMembershipReaderSecret: #KubernetesSecret & {
	metadata: {
		name:      "community-openstack-membership-reader"
		namespace: "jhub-test"
	}
	type: "Opaque"
	data: password: #EncryptedSopsValue
}

#CommunityAccessSecret: #SopsMetadata & #HubRuntimeSecrets & {
	hub: config: CILogonOAuthenticator: {
		client_id:     #EncryptedSopsValue
		client_secret: #EncryptedSopsValue
		...
	}
	...
}
