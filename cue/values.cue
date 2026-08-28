package validate

#NonDockerHubRegistry: string & !~"^(docker\\.io|index\\.docker\\.io|registry-1\\.docker\\.io)$"
#ImageRepository:       string & =~"^[^/]+[.:][^/]*/.+" & !~"^(docker\\.io|index\\.docker\\.io|registry-1\\.docker\\.io)/"
#ImageRef:              string & =~"^[^/]+[.:][^/]*/.+" & !~"^(docker\\.io|index\\.docker\\.io|registry-1\\.docker\\.io)/" & !~":latest($|-)"
#ImageTag:              string & !="latest" & !~"^latest-"
#Email:                 string & =~"^[^@]+@[^@]+\\.[^@]+$"
#Hostname:              string & =~"^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$"
#HttpsURL:              string & =~"^https://.+"
#NonEmpty:              string & !=""

#SafeImageFields: {
	name: #ImageRepository
	tag?: #ImageTag
	...
}

#SafeProfile: {
	display_name: string
	kubespawner_override?: {
		image?: #ImageRef | #Js2CommunityLatestImageRef
		...
	}
	...
}

#HttpsOverlay: {
	proxy: {
		https: {
			enabled: true
			hosts: [...#Hostname] & [_, ...]
			letsencrypt: contactEmail: #Email
			...
		}
		...
	}
	...
}

#JupyterHubBaseNoDynamicStorage: {
	hub: {
		nodeSelector?: [string]: string
		...
	}
	prePuller: {
		continuous: enabled: false
		hook: enabled:       false
		pullProfileListImages: false
		...
	}
	singleuser: {
		storage: {
			type: "none" | "static"
			...
		}
		image:       #SafeImageFields
		profileList: [...#SafeProfile]
		...
	}
	proxy: {
		chp?: _
		traefik: {
			image: {
				name: #ImageRepository
				...
			}
			...
		}
		...
	}
	...
}

#CommunityBaseValues: #JupyterHubBaseNoDynamicStorage & {
	hub: {
		db: {
			type: "sqlite-pvc"
			pvc: {
				storageClassName: ""
				...
			}
			...
		}
		config: {
			Authenticator: {
				admin_users: [...string]
				allowed_users: [...string]
				allow_all: false
				enable_auth_state: true
				...
			}
			CILogonOAuthenticator: {
				login_service: "ACCESS"
				scope: [...string]
				allowed_idps: {
					"https://access-ci.org/idp": {
						default: true
						username_derivation: username_claim: #NonEmpty
						...
					}
					...
				}
				...
			}
			JupyterHub: authenticator_class: "cilogon"
			...
		}
		extraConfig: "20-js2-user-hostname": #NonEmpty
		...
	}
	singleuser: storage: {
		type:          "none"
		homeMountPath: "/home/jovyan"
	}
	...
}

#CommunityEnvValues: #HttpsOverlay & {
	hub: {
		config: CILogonOAuthenticator: oauth_callback_url: #HttpsURL
		loadRoles?: [string]: {
			services?: [...#NonEmpty]
			scopes?: [...#NonEmpty]
			...
		}
		services?: [string]: {
			url?:      #NonEmpty
			apiToken?: #NonEmpty
			...
		}
		extraConfig?: [string]: string
		image?:       #SafeImageFields
		...
	}
	singleuser?: {
		image?: {
			pullSecrets?: [...#NonEmpty]
			...
		}
		profileList: [...#SafeProfile]
		...
	}
	...
}

#CommunityAccessValues: {
	hub: config: Authenticator: {
		admin_users: [...#Email]
		allowed_users?: [...#Email]
		allow_all?: bool
		...
	}
	...
}

#CommunityOpenStackAuthzValues: {
	hub: {
		config: Authenticator: {
			allow_all: true
			allowed_users: []
			...
		}
		extraConfig: "25-openstack-project-authz": #NonEmpty
		extraEnv: {
			JS2_AUTHZ_OPENSTACK_PROJECTS:       #NonEmpty
			JS2_AUTHZ_CACHE_TTL_SECONDS:        string & =~"^[0-9]+$"
			JS2_AUTHZ_CACHE_FILE:               #NonEmpty
			OS_AUTH_TYPE:                       "v3password"
			OS_AUTH_URL:                        #HttpsURL
			OS_IDENTITY_API_VERSION:            "3"
			OS_REGION_NAME:                     #NonEmpty
			OS_INTERFACE:                       #NonEmpty
			OS_USERNAME:                        #NonEmpty
			OS_USER_DOMAIN_NAME:                #NonEmpty
			OS_SYSTEM_SCOPE:                    "all"
			OS_PASSWORD:                        #SecretKeyRefEnv
			OS_PROJECT_NAME?:                   _|_
			OS_PROJECT_ID?:                     _|_
			OS_APPLICATION_CREDENTIAL_ID?:      _|_
			OS_APPLICATION_CREDENTIAL_SECRET?:  _|_
			...
		}
		...
	}
	...
}

#SecretKeyRefEnv: {
	valueFrom: secretKeyRef: {
		name: #NonEmpty
		key:  #NonEmpty
		...
	}
	...
}

#OpenCodeImageRef:       string & =~"^registry\\.gitlab\\.com/jetstream-cloud/jetstream2/eot/hubs/imgs/opencode@sha256:[a-f0-9]{64}$"
#OpenCodeDevOpsImageRef: string & =~"^registry\\.gitlab\\.com/jetstream-cloud/jetstream2/eot/hubs/images/opencode-devops@sha256:[a-f0-9]{64}$"
#AIUnlocked26ImageRef:   string & =~"^registry\\.gitlab\\.com/jetstream-cloud/jetstream2/eot/hubs/images/ai-unlocked-26@sha256:[a-f0-9]{64}$"
#MarimoImageRef:         string & =~"^registry\\.gitlab\\.com/jetstream-cloud/jetstream2/eot/hubs/images/marimo@sha256:[a-f0-9]{64}$"

#OpenCodeLatestImageRef:       "registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/imgs/opencode:latest"
#OpenCodeDevOpsLatestImageRef: "registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/opencode-devops:latest"
#AIUnlocked26LatestImageRef:   "registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/ai-unlocked-26:latest"
#MarimoLatestImageRef:         "registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/marimo:latest"

#Js2CommunityLatestImageRef: #OpenCodeLatestImageRef | #OpenCodeDevOpsLatestImageRef | #AIUnlocked26LatestImageRef | #MarimoLatestImageRef

#CommunityUserCpuOverride: {
	image_pull_policy: "IfNotPresent" | "Always"
	cpu_guarantee:     1
	cpu_limit:         2
	mem_guarantee:     "4G"
	mem_limit:         "8G"
	extra_pod_config: affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{
		matchExpressions: [{
			key:      "capi.stackhpc.com/node-group"
			operator: "In"
			values: ["user-cpu"]
			...
		}, ...]
		...
	}, ...]
	...
}

#CommunityIfNotPresentUserCpuOverride: #CommunityUserCpuOverride & {
	image_pull_policy: "IfNotPresent"
}

#CommunityAlwaysUserCpuOverride: #CommunityUserCpuOverride & {
	image_pull_policy: "Always"
}

#CommunityCpuProfile: {
	display_name: "CPU Environment"
	default:      true
	kubespawner_override: #CommunityIfNotPresentUserCpuOverride & {
		image: "quay.io/jupyter/scipy-notebook:python-3.13.12"
	}
	...
}

#CommunityOpenCodeDerivedProfile: {
	kubespawner_override: #CommunityUserCpuOverride & {
		default_url: "/lab/workspaces/opencode"
		environment?: {
			OPENCODE_AUTOSTART?: _|_
			OPENCODE_WORKDIR?:    _|_
			...
		}
		...
	}
	...
}

#CommunityMarimoProfile: {
	display_name: "Marimo Environment"
	kubespawner_override: #CommunityUserCpuOverride & {
		default_url: "/marimo/"
		server_token_scopes: ["servers!user"]
		extra_labels: "community-profile": "marimo"
		...
	}
	...
}

#CommunityCustomImageProfile: {
	display_name: "Use existing image"
	profile_options: image: {
		display_name: "Image"
		choices:      {}
		unlisted_choice: {
			enabled:                 true
			display_name:            "Custom image"
			display_name_in_choices: "Specify an existing image"
			kubespawner_override: #CommunityIfNotPresentUserCpuOverride & {
				image: "{value}"
			}
			...
		}
		...
	}
	...
}

#CommunityBuildFromRepoProfile: {
	display_name: "Build from Git repository"
	profile_options: image: {
		display_name: "Git repository image"
		dynamic_image_building: enabled: true
		choices: {}
      unlisted_choice: {
        enabled:                 true
        display_name:            "Advanced image reference"
			display_name_in_choices: "Advanced: use image reference"
			kubespawner_override: #CommunityIfNotPresentUserCpuOverride & {
				image: "{value}"
			}
			...
		}
		...
	}
	...
}

#CommunityOpenCodeOutpostProfile: {
	display_name: "OpenCode Environment"
	slug:         "opencode"
	description:  "OpenCode environment on the TRA230023 remote CPU backend."
	kubespawner_override: {
		default_url:  "/lab/workspaces/opencode"
		extra_labels: "community-profile": "opencode"
		...
	}
	...
}

#CommunityDevOpsOutpostProfile: {
	display_name: "DevOps Environment"
	slug:         "opencode-devops"
	description:  "OpenCode plus OpenStack and Kubernetes tools on the TRA230023 remote CPU backend."
	kubespawner_override: {
		default_url:  "/lab/workspaces/opencode"
		extra_labels: "community-profile": "opencode-devops"
		...
	}
	...
}

#CommunityAiUnlockedTutorialOutpostProfile: {
	display_name: "AI-Unlocked 26 Environment"
	slug:         "ai-unlocked-tutorial-jupyterlab"
	default:      true
	description:  "AI-Unlocked 26 tutorial environment on the TRA230023 remote CPU backend."
	kubespawner_override: {
		default_url:  "/lab/workspaces/opencode"
		extra_labels: "community-profile": "ai-unlocked-26"
		...
	}
	...
}

#CommunityMarimoTutorialOutpostProfile: {
	display_name: "Marimo Environment"
	slug:         "ai-unlocked-tutorial-marimo"
	description:  "Marimo notebook environment on the TRA230023 remote CPU backend."
	kubespawner_override: {
		default_url:          "/marimo/"
		server_token_scopes: ["servers!user"]
		extra_labels: "community-profile": "marimo"
		...
	}
	...
}

#CommunityProdProfileValues: #CommunityEnvValues & {
	singleuser: profileList: [
		#CommunityCpuProfile,
		#CommunityOpenCodeDerivedProfile & {
			display_name: "OpenCode Environment"
			kubespawner_override: {
				image:        #OpenCodeImageRef
				image_pull_policy: "IfNotPresent"
				extra_labels: "community-profile": "opencode"
				...
			}
		},
		#CommunityOpenCodeDerivedProfile & {
			display_name: "DevOps Environment"
			kubespawner_override: {
				image:        #OpenCodeDevOpsImageRef
				image_pull_policy: "IfNotPresent"
				extra_labels: "community-profile": "opencode-devops"
				...
			}
		},
		#CommunityOpenCodeDerivedProfile & {
			display_name: "AI-Unlocked 26 Environment"
			kubespawner_override: {
				image:        #AIUnlocked26ImageRef
				image_pull_policy: "IfNotPresent"
				extra_labels: "community-profile": "ai-unlocked-26"
				...
			}
		},
		#CommunityMarimoProfile & {
			kubespawner_override: {
				image:        #MarimoImageRef
				image_pull_policy: "IfNotPresent"
				...
			}
		},
		#CommunityCustomImageProfile,
		#CommunityBuildFromRepoProfile,
	]
	...
}

#CommunityTestProfileValues: #CommunityEnvValues & {
	singleuser: profileList: [
		#CommunityAiUnlockedTutorialOutpostProfile,
		#CommunityOpenCodeOutpostProfile,
		#CommunityDevOpsOutpostProfile,
		#CommunityMarimoTutorialOutpostProfile,
	]
	...
}

#CommunityProfileValues: #CommunityProdProfileValues
#CommunityTestValues:    #CommunityTestProfileValues

#CommunitySmokeValues: {
	hub: {
		extraConfig?: [string]: string
		config: {
			Authenticator: {
				enable_auth_state: false
				admin_users: [...string]
				allowed_users: [...string]
				...
			}
			JupyterHub: authenticator_class: "dummy"
			...
		}
		...
	}
	proxy: {
		https: enabled: false
		...
	}
	...
}

#CommunitySmokeTLSValues: {
	proxy: https: enabled: true
	...
}

#CommunityNoTLSBootstrapValues: {
	proxy: {
		https: enabled: false
		...
	}
	...
}

#CommunityStaticHomesValues: {
	hub?: config?: Authenticator?: allowed_users?: [...string]
	singleuser: {
		storage: {
			type: "static"
			static: {
				pvcName: #NonEmpty
				subPath: #NonEmpty
				...
			}
			homeMountPath: "/home/jovyan"
			...
		}
		...
	}
	...
}

#RegistryCacheValues: {
	image: {
		repository: #ImageRepository
		tag:        #ImageTag
		pullPolicy: "IfNotPresent"
		...
	}
	caches: {
		quay: {
			remoteURL: "https://quay.io"
			rootDirectorySuffix: "quay-io"
			...
		}
		ghcr: {
			remoteURL: "https://ghcr.io"
			rootDirectorySuffix: "ghcr-io"
			...
		}
		...
	}
	storage: {
		type: "s3" | "filesystem"
		if type == "s3" {
			s3: {
				regionEndpoint: #HttpsURL
				bucket:         #NonEmpty
				rootDirectoryBase: #NonEmpty
				existingSecret: {
					name:      #NonEmpty
					accessKey: #NonEmpty
					secretKey: #NonEmpty
					...
				}
				...
			}
		}
		...
	}
	if storage.type == "filesystem" {
		persistence: existingClaim: #NonEmpty
	}
	http: existingSecret: {
		name:      #NonEmpty
		secretKey: #NonEmpty
		...
	}
	nodeSelector?: [string]: string
	...
}

#V2RegistryCacheValues: #RegistryCacheValues & {
	storage: type: "filesystem"
	nodeSelector: "csoc.js2.org/pool-class": "system"
	tolerations: [...{
		key: "csoc.js2.org/pool-class"
		operator: "Equal"
		value: "system"
		effect: "NoSchedule"
		...
	}]
	...
}

#MonitoringValues: {
	grafana: {
		enabled: true
		persistence: enabled: false
		admin: {
			existingSecret: #NonEmpty
			userKey:        #NonEmpty
			passwordKey:    #NonEmpty
			...
		}
		image: {
			registry:   #NonDockerHubRegistry
			repository: #NonEmpty
			tag:        #ImageTag
			...
		}
		...
	}
	prometheus: {
		enabled?: bool
		prometheusSpec: {
			disableAlerting: true
			retention:       #NonEmpty
			storageSpec:     {}
			...
		}
		...
	}
	...
}

#Nairr250532BaseValues: #JupyterHubBaseNoDynamicStorage & {
	singleuser: storage: {
		type: "static"
		static: {
			pvcName: #NonEmpty
			subPath: #NonEmpty
			...
		}
		homeMountPath: "/home/jovyan"
		...
	}
	...
}

#Nairr250532ProdValues: #HttpsOverlay & {
	hub: config: {
		GitHubOAuthenticator: {
			oauth_callback_url: #HttpsURL
			allowed_organizations: [...string] & [_, ...]
			scope: [...string] & [_, ...]
			...
		}
		JupyterHub: authenticator_class: "github"
		...
	}
	...
}

// SOC260005 is existing legacy state. Keep this schema narrow so the pilot does
// not bless dynamic PVC or latest-tag images for new hubs.
#Soc260005LegacyBaseValues: {
	hub: {
		config: {
			JupyterHub: authenticator_class: "dummy"
			...
		}
		nodeSelector?: [string]: string
		...
	}
	singleuser: {
		storage: {
			type: "dynamic"
			extraVolumes: {
				[string]: _
				"soc260005-data": _
			}
			extraVolumeMounts: {
				[string]: _
				"soc260005-data": _
			}
			...
		}
		profileList: [...{
			display_name: string
			kubespawner_override?: _
			...
		}]
		...
	}
	...
}

#Soc260005EnvValues: #HttpsOverlay & {
	proxy: {
		service: {
			type: "LoadBalancer"
			...
		}
		...
	}
	singleuser: storage: extraVolumes: "soc260005-data": persistentVolumeClaim: claimName: #NonEmpty
	...
}
