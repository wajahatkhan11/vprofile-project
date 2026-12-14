# DevOps Lab Assignment 2 - VProfile CI/CD Stack Verification Script (PowerShell)
# Read-only verification of Docker containers, devops-net connectivity, Jenkins tools, SonarQube, and Nexus.

Write-Output "=== 1. DevOps Containers ==="
docker ps --filter "name=^(jenkins|sonar-db|sonarqube|nexus)$" --format "table {{.ID}}\t{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}"

Write-Output "`n=== 2. Docker Network (devops-net) ==="
docker network inspect devops-net --format "{{range .Containers}}{{.Name}}={{.IPv4Address}} {{end}}"

Write-Output "`n=== 3. Inter-Container Connectivity (from jenkins) ==="
Write-Output ("SonarQube: " + (docker exec jenkins curl -sS -m 5 http://sonarqube:9000/api/system/status))
Write-Output ("Nexus:     " + (docker exec jenkins curl -sS -m 5 -o /dev/null -w "HTTP %{http_code}" http://nexus:8081/service/rest/v1/status))

Write-Output "`n=== 4. Jenkins Required Plugins & Tool/Server Configs ==="
docker exec jenkins sh -c "ls /var/jenkins_home/plugins/pipeline-utility-steps.jpi /var/jenkins_home/plugins/sonar.jpi /var/jenkins_home/plugins/nexus-artifact-uploader.jpi"
docker exec jenkins cat /var/jenkins_home/hudson.plugins.sonar.SonarRunnerInstallation.xml
docker exec jenkins cat /var/jenkins_home/hudson.plugins.sonar.SonarGlobalConfiguration.xml

Write-Output "`n=== 5. Verify Uploaded VProfile Components in Nexus (prompts for Nexus admin password) ==="
(curl.exe -s -u admin "http://localhost:8081/service/rest/v1/components?repository=vprofile-release" | ConvertFrom-Json).items | Select-Object group, name, version
