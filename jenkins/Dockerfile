# Jenkins controller with every tool the pipelines need. Built and run by
# docker compose (jenkins/docker-compose.yml) on the tools VM or your laptop.
FROM jenkins/jenkins:lts-jdk21

USER root
ARG TERRAFORM_VERSION=1.10.5
ARG KUBECTL_VERSION=v1.33.4

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl gnupg unzip zip jq git openssh-client \
      python3 python3-venv python3-yaml lsb-release \
 && install -m 0755 -d /etc/apt/keyrings \
 # Docker CLI (talks to the host Docker through the mounted socket)
 && curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc \
 && echo "deb [signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $(lsb_release -cs) stable" > /etc/apt/sources.list.d/docker.list \
 # Trivy (security scanner)
 && curl -fsSL https://aquasecurity.github.io/trivy-repo/deb/public.key | gpg --dearmor -o /etc/apt/keyrings/trivy.gpg \
 && echo "deb [signed-by=/etc/apt/keyrings/trivy.gpg] https://aquasecurity.github.io/trivy-repo/deb generic main" > /etc/apt/sources.list.d/trivy.list \
 && apt-get update && apt-get install -y --no-install-recommends docker-ce-cli docker-buildx-plugin trivy \
 && rm -rf /var/lib/apt/lists/*

# Terraform
RUN curl -fsSLo /tmp/tf.zip https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_amd64.zip \
 && unzip -q /tmp/tf.zip -d /usr/local/bin && rm /tmp/tf.zip

# AWS CLI v2
RUN curl -fsSLo /tmp/awscli.zip https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip \
 && unzip -q /tmp/awscli.zip -d /tmp && /tmp/aws/install && rm -rf /tmp/aws /tmp/awscli.zip

# kubectl
RUN curl -fsSLo /usr/local/bin/kubectl https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl \
 && chmod +x /usr/local/bin/kubectl

# AWS SAM CLI + Ansible in one virtualenv
RUN python3 -m venv /opt/tools \
 && /opt/tools/bin/pip install --no-cache-dir aws-sam-cli ansible-core pyyaml \
 && ln -s /opt/tools/bin/sam /usr/local/bin/sam \
 && ln -s /opt/tools/bin/ansible-playbook /usr/local/bin/ansible-playbook \
 && ln -s /opt/tools/bin/ansible-galaxy /usr/local/bin/ansible-galaxy

USER jenkins
ENV JAVA_OPTS="-Djenkins.install.runSetupWizard=false" \
    CASC_JENKINS_CONFIG=/var/jenkins_home/casc.yaml \
    TF_IN_AUTOMATION=1 \
    CHECKPOINT_DISABLE=1

COPY --chown=jenkins:jenkins plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt
COPY --chown=jenkins:jenkins casc.yaml /var/jenkins_home/casc.yaml
