pipeline {
    agent any

    tools {
        maven 'maven3'
    }

    environment {
        AWS_REGION          = 'us-east-1'
        AWS_ACCOUNT_ID      = '312392183568'
        ECR_REGISTRY        = "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
        ECR_REPOSITORY      = 'vprofileapp'
        IMAGE_TAG           = "${env.BUILD_ID}"
        FULL_IMAGE_NAME     = "${ECR_REGISTRY}/${ECR_REPOSITORY}:${IMAGE_TAG}"
        NEXUS_VERSION       = 'nexus3'
        NEXUS_PROTOCOL      = 'http'
        NEXUS_URL           = 'localhost:8081'
        NEXUS_REPOSITORY    = 'vprofile-repo'
        NEXUS_CREDENTIAL_ID = 'nexus-credentials'
        SONAR_PROJECT_KEY   = 'vprofile'
        SONAR_PROJECT_NAME  = 'vprofile-project'
        MAVEN_OPTS          = '-Xmx512m'
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
                sh 'git rev-parse --short HEAD && git branch -a'
            }
        }

        stage('Build') {
            steps {
                sh 'mvn clean package -DskipTests'
                sh 'ls -lh target/*.war'
            }
        }

        stage('Unit Tests') {
            steps {
                sh 'mvn test'
            }
            post {
                always {
                    junit allowEmptyResults: true, testResults: '**/target/surefire-reports/*.xml'
                }
            }
        }

        stage('Checkstyle') {
            steps {
                sh 'mvn checkstyle:checkstyle'
                sh 'ls -lh target/checkstyle-result.xml'
            }
        }

        stage('SonarQube Analysis') {
            environment {
                SCANNER_HOME = tool 'sonarscanner'
            }
            steps {
                withSonarQubeEnv('SonarQube') {
                    sh '''
                        ${SCANNER_HOME}/bin/sonar-scanner \
                            -Dsonar.host.url=${SONAR_HOST_URL} \
                            -Dsonar.login=${SONAR_AUTH_TOKEN} \
                            -Dsonar.projectKey=${SONAR_PROJECT_KEY} \
                            -Dsonar.projectName=${SONAR_PROJECT_NAME} \
                            -Dsonar.projectVersion=2.0.${BUILD_ID} \
                            -Dsonar.sources=src/main \
                            -Dsonar.java.binaries=target/classes \
                            -Dsonar.junit.reportsPath=target/surefire-reports \
                            -Dsonar.java.checkstyle.reportPaths=target/checkstyle-result.xml
                    '''
                }
            }
        }

        stage('Quality Gate') {
            steps {
                timeout(time: 5, unit: 'MINUTES') {
                    waitForQualityGate abortPipeline: true
                }
            }
        }

        stage('Archive WAR') {
            steps {
                archiveArtifacts artifacts: 'target/*.war', fingerprint: true
            }
        }

        stage('Upload WAR to Nexus') {
            steps {
                script {
                    def pom = readMavenPom file: 'pom.xml'
                    def filesByGlob = findFiles(glob: "target/*.${pom.packaging}")
                    if (!filesByGlob || filesByGlob.length == 0) {
                        error "No WAR artifact found in target/ matching *.${pom.packaging}"
                    }
                    def artifactPath = filesByGlob[0].path
                    def releaseVersion = "${pom.version}.${env.BUILD_ID}"
                    echo "Uploading ${artifactPath} (${pom.groupId}:${pom.artifactId}:${releaseVersion}) to Nexus repository ${NEXUS_REPOSITORY}"
                    nexusArtifactUploader(
                        nexusVersion: NEXUS_VERSION,
                        protocol: NEXUS_PROTOCOL,
                        nexusUrl: NEXUS_URL,
                        groupId: pom.groupId,
                        version: releaseVersion,
                        repository: NEXUS_REPOSITORY,
                        credentialsId: NEXUS_CREDENTIAL_ID,
                        artifacts: [
                            [
                                artifactId: pom.artifactId,
                                classifier: '',
                                file: artifactPath,
                                type: pom.packaging
                            ],
                            [
                                artifactId: pom.artifactId,
                                classifier: '',
                                file: 'pom.xml',
                                type: 'pom'
                            ]
                        ]
                    )
                }
            }
        }

        stage('Docker Build') {
            steps {
                sh '''
                    docker --version
                    docker build -f Docker-files/app/Dockerfile -t ${FULL_IMAGE_NAME} .
                    docker images ${ECR_REGISTRY}/${ECR_REPOSITORY}
                '''
            }
        }

        stage('ECR Authentication') {
            steps {
                withCredentials([[$class: 'AmazonWebServicesCredentialsBinding', credentialsId: 'aws-ecr-credentials']]) {
                    sh '''
                        /usr/local/bin/aws sts get-caller-identity
                        /usr/local/bin/aws ecr get-login-password --region ${AWS_REGION} \
                            | docker login --username AWS --password-stdin ${ECR_REGISTRY}
                    '''
                }
            }
        }

        stage('Push Docker Image') {
            steps {
                withCredentials([[$class: 'AmazonWebServicesCredentialsBinding', credentialsId: 'aws-ecr-credentials']]) {
                    sh 'docker push ${FULL_IMAGE_NAME}'
                }
            }
        }

        stage('Verify ECR Image') {
            steps {
                withCredentials([[$class: 'AmazonWebServicesCredentialsBinding', credentialsId: 'aws-ecr-credentials']]) {
                    sh '''
                        /usr/local/bin/aws ecr describe-images \
                            --repository-name ${ECR_REPOSITORY} \
                            --image-ids imageTag=${IMAGE_TAG} \
                            --region ${AWS_REGION} \
                            --query 'imageDetails[0].{Tags:imageTags,SizeMB:imageSizeInBytes,PushedAt:imagePushedAt,Digest:imageDigest}' \
                            --output table
                    '''
                }
            }
        }

        stage('Cleanup') {
            steps {
                sh '''
                    docker rmi ${FULL_IMAGE_NAME}
                    docker logout ${ECR_REGISTRY}
                '''
            }
        }
    }

    post {
        success {
            echo "CI Pipeline SUCCEEDED! Build #${env.BUILD_ID} — WAR uploaded to Nexus (${NEXUS_REPOSITORY}) and Docker image pushed to ECR (${FULL_IMAGE_NAME})."
        }
        failure {
            echo "CI Pipeline FAILED at Build #${env.BUILD_ID}. Check stage logs and SonarQube Quality Gate status."
        }
        always {
            echo "Pipeline execution completed for Build #${env.BUILD_ID}."
        }
    }
}
