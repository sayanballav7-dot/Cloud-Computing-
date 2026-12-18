// =====================================================================
//  Main release pipeline (Jenkins). Every run:
//    Validate -> Build -> Test -> Security scan -> Push to registry
//    -> (AWS: Terraform plan) -> APPROVAL GATE -> Deploy
//  It ASKS on every run whether to deploy PUBLIC (AWS) or PRIVATE (on-prem).
//  No direct deployment: AWS goes through CodeDeploy + SAM change sets,
//  on-prem goes through GitOps (Argo CD pulls from Git).
// =====================================================================
pipeline {
  agent any

  parameters {
    choice(name: 'DEPLOY_TYPE', choices: ['ask-me', 'public', 'private'],
           description: 'public = AWS (EC2 via CodeDeploy + Lambda). private = on-prem Kubernetes via Argo CD. ask-me = choose after the build.')
    choice(name: 'ENVIRONMENT', choices: ['dev', 'prod'],
           description: 'Target environment. (In the laptop demo this is always demo.)')
  }

  options {
    timestamps()
    ansiColor('xterm')
    disableConcurrentBuilds()
    timeout(time: 2, unit: 'HOURS')
    buildDiscarder(logRotator(numToKeepStr: '30'))
  }

  environment {
    DEMO_MODE = "${env.DEMO_MODE ?: 'false'}"
  }

  stages {
    stage('Choose deployment') {
      steps {
        script {
          env.TARGET = params.DEPLOY_TYPE
          if (env.TARGET == 'ask-me' || env.TARGET == null) {
            def answer = input(
              message: 'Where should this release be deployed?',
              ok: 'Continue',
              parameters: [choice(name: 'DEPLOY_TYPE', choices: ['public', 'private'],
                                  description: 'public = AWS, private = on-prem (your hypervisors)')])
            env.TARGET = answer
          }
          env.TARGET_ENV = (env.DEMO_MODE == 'true') ? 'demo' : params.ENVIRONMENT
          env.TAG = "${env.BUILD_NUMBER}-${(env.GIT_COMMIT ?: 'local').take(7)}"
          currentBuild.displayName = "#${env.BUILD_NUMBER} ${env.TARGET}/${env.TARGET_ENV} ${env.TAG}"
          echo "Deployment type: ${env.TARGET}, environment: ${env.TARGET_ENV}, tag: ${env.TAG}"
        }
      }
    }

    stage('Validate') {
      steps {
        sh 'python3 scripts/validate_rules.py security/rules.yaml'
        sh 'python3 scripts/onprem_inventory.py --check infra/onprem/hypervisors.yaml'
        sh 'terraform fmt -check -recursive infra'
      }
    }

    stage('Build') {
      steps { sh 'scripts/ci/build.sh "$TAG"' }
    }

    stage('Test') {
      steps { sh 'scripts/ci/test.sh "$TAG"' }
    }

    stage('Security scan') {
      steps { sh 'scripts/ci/scan.sh "$TAG"' }
      post {
        always { archiveArtifacts artifacts: 'reports/*.txt', allowEmptyArchive: true }
      }
    }

    stage('Push to registry') {
      steps {
        withCredentials([
          usernamePassword(credentialsId: 'aws-creds', usernameVariable: 'AWS_ACCESS_KEY_ID', passwordVariable: 'AWS_SECRET_ACCESS_KEY'),
          usernamePassword(credentialsId: 'harbor-creds', usernameVariable: 'HARBOR_USERNAME', passwordVariable: 'HARBOR_PASSWORD')
        ]) {
          script {
            env.IMAGE = sh(script: 'scripts/ci/push.sh "$TARGET" "$TAG"', returnStdout: true).trim()
            echo "Image in registry: ${env.IMAGE}"
          }
        }
      }
    }

    stage('AWS: Terraform plan') {
      when { environment name: 'TARGET', value: 'public' }
      steps {
        withCredentials([usernamePassword(credentialsId: 'aws-creds', usernameVariable: 'AWS_ACCESS_KEY_ID', passwordVariable: 'AWS_SECRET_ACCESS_KEY')]) {
          sh 'scripts/ci/tf-aws.sh plan'
        }
      }
    }

    stage('Approval gate') {
      steps {
        timeout(time: 24, unit: 'HOURS') {
          input(message: "Approve release ${env.TAG} to ${env.TARGET.toUpperCase()} (${env.TARGET_ENV})?\nImage: ${env.IMAGE}",
                ok: 'Approve and deploy',
                submitter: "${env.APPROVERS ?: 'admin'}")
        }
      }
    }

    stage('Deploy PUBLIC (AWS)') {
      when { environment name: 'TARGET', value: 'public' }
      steps {
        withCredentials([usernamePassword(credentialsId: 'aws-creds', usernameVariable: 'AWS_ACCESS_KEY_ID', passwordVariable: 'AWS_SECRET_ACCESS_KEY')]) {
          sh 'scripts/ci/tf-aws.sh apply'
          sh 'scripts/ci/deploy-aws.sh "$IMAGE" "$TAG" "$TARGET_ENV"'
        }
      }
    }

    stage('Deploy PRIVATE (GitOps -> Argo CD)') {
      when { environment name: 'TARGET', value: 'private' }
      steps {
        withCredentials([usernamePassword(credentialsId: 'git-creds', usernameVariable: 'GIT_USERNAME', passwordVariable: 'GIT_TOKEN')]) {
          sh 'scripts/ci/deploy-onprem.sh "$IMAGE" "$TAG" "$TARGET_ENV"'
        }
        sshagent(credentials: ['onprem-ssh']) {
          sh 'scripts/ci/wait-onprem.sh "$TAG" "$TARGET_ENV"'
        }
      }
    }
  }

  post {
    success { echo "Released ${env.TAG} to ${env.TARGET} (${env.TARGET_ENV})" }
    always  { sh 'docker image prune -f >/dev/null 2>&1 || true' }
  }
}
