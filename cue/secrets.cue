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

