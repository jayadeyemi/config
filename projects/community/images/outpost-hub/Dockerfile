FROM quay.io/yuvipanda/z2jh-hub-with-fancy-profiles:z2jh-v4.0.0-fancy-profiles-sha-6ea91b2

USER root
RUN apt-get update \
    && apt-get install -y --no-install-recommends openssh-client \
    && rm -rf /var/lib/apt/lists/*
RUN python3 -m pip install --no-cache-dir \
    jupyterhub==5.2.1 \
    jupyterhub-forwardbasespawner==2.1.2 \
    jupyterhub-outpostspawner==2.2.7 \
    kubernetes==30.1.0
USER 1000
