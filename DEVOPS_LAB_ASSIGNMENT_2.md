# DevOps Lab Assignment 2 — VProfile Automated CI/CD Pipeline

This document records the complete end-to-end setup, troubleshooting, configuration, and verification of the **VProfile CI/CD pipeline** using **Docker Desktop**, **Jenkins**, **Maven**, **Checkstyle**, **JaCoCo**, **SonarQube**, and **Sonatype Nexus 3**.

---

## 1. Architecture & Docker Stack (`devops-net`)

All CI/CD services run on a shared Docker bridge network (`devops-net`) with persistent Docker volumes:

| Container | Image | Network (`devops-net`) | Host Port → Container Port | Persistent Volume |
|---|---|---|---|---|
| `jenkins` | `jenkins/jenkins:lts-jdk21` | `172.21.0.2` | `8090 → 8080`, `50000 → 50000` | `jenkins_home` → `/var/jenkins_home` |
| `sonar-db` | `postgres:15-alpine` | `172.21.0.3` | internal `5432` | `sonar-postgres-data` → `/var/lib/postgresql/data` |
| `sonarqube` | `sonarqube:lts-community` (`9.9.8`) | `172.21.0.4` | `9000 → 9000` | PostgreSQL via `sonar-db:5432/sonarqube` |
| `nexus` | `sonatype/nexus3:latest` (`3.99.2-01`) | `172.21.0.5` | `8081 → 8081` | `nexus-data` → `/nexus-data` |

### Pipeline Flow

```text
GitHub (vprofile-project / local)
  → Jenkins (Checkout & Maven Build: mvn clean install -DskipTests, Archive WAR)
  → Unit Tests (mvn test — 9/9 passed)
  → Integration Tests & Coverage (mvn verify -DskipUnitTests — 9/9 passed, JaCoCo 19 classes)
  → Checkstyle Analysis (mvn checkstyle:checkstyle — target/checkstyle-result.xml)
  → SonarQube Analysis (sonarscanner4 → sonar-pro @ http://sonarqube:9000)
  → Quality Gate (Webhook → http://jenkins:8080/sonarqube-webhook/ → OK)
  → Publish to Nexus 3 (nexusArtifactUploader → http://nexus:8081/repository/vprofile-release/)
```

---

## 2. Issues Encountered & Verified Root-Cause Fixes

1. **Nexus logs appeared empty & SonarQube login returned `401`:**
   - **Root cause:** An older duplicate CI/CD stack inside WSL2 `Ubuntu` (`jenkins.service` on `:8080` and native `docker.service` running older `sonarqube` on `:9000` and `nexus` on `:8081`) was `enabled` in systemd. `wslrelay.exe` bound `127.0.0.1:8081` and `127.0.0.1:9000`, shadowing Docker Desktop's `0.0.0.0:8081` and `0.0.0.0:9000` ports and exhausting WSL2 RAM (causing Docker Desktop's WSL2 VM to hang 5 seconds after `nexus` started).
   - **Fix:** Shut down the hung WSL2 VM (`wsl --shutdown`), restarted Docker Desktop, stopped and disabled the duplicate `Ubuntu` systemd services (`jenkins`, `docker`, `docker.socket`) without deleting any containers or volumes, and started `sonar-db`, `sonarqube`, and `nexus`. This freed ~2.7 GiB RAM, restored `http://localhost:9000` (Docker Desktop SonarQube) and `http://localhost:8081` (Docker Desktop Nexus `3.99.2-01`), and eliminated the `401` login issue without modifying the database.

2. **Jenkins failed with `ERROR: No tool named sonarscanner4 found`:**
   - **Root cause:** `sonarscanner4` had been added under **SonarScanner for MSBuild installations** (`hudson.plugins.sonar.MsBuildSQRunnerInstallation.xml`) instead of **SonarQube Scanner installations** (`hudson.plugins.sonar.SonarRunnerInstallation.xml`).
   - **Fix:** Added `sonarscanner4` (`8.5.0.16571`, auto-installed) under **Manage Jenkins → Tools → SonarQube Scanner installations**.

3. **Missing SonarQube server & webhook (`waitForQualityGate` stalled):**
   - **Root cause:** `SonarGlobalConfiguration.xml` had no `sonar-pro` server configured, and SonarQube had `globalWebhooks=0`, so `waitForQualityGate` never received the analysis completion callback.
   - **Fix:** Configured `sonar-pro` (`http://sonarqube:9000`, credential ID `sonar-token`, environment variable injection enabled) in Jenkins and created global webhook `jenkins` → `http://jenkins:8080/sonarqube-webhook/` in SonarQube.

4. **Missing `pipeline-utility-steps` plugin:**
   - **Root cause:** The `Publish to Nexus Repository Manager` stage uses `readMavenPom` and `findFiles`, which require **Pipeline Utility Steps**.
   - **Fix:** Installed `pipeline-utility-steps` in Jenkins (**Manage Jenkins → Plugins**).

5. **Hardcoded AWS private IP in upstream `Jenkinsfile`:**
   - **Root cause:** The upstream `local` branch hardcoded `NEXUS_URL = "172.31.40.209:8081"`.
   - **Fix:** Updated `NEXUS_URL` in [`Jenkinsfile`](Jenkinsfile) to `"nexus:8081"` so Jenkins uploads over `devops-net`.

---

## 3. Tool & Service Configuration Summary

### Nexus 3 (`http://localhost:8081`)
- Completed initial setup using `/nexus-data/admin.password` and configured a new `admin` password.
- Created Maven2 hosted repository:
  - **Name:** `vprofile-release`
  - **Format / Type:** `maven2` / `hosted`
  - **Version policy:** `Release`
  - **Deployment policy:** `Allow redeploy`

### SonarQube (`http://localhost:9000`)
- Updated default `admin` password and generated a **Global Analysis Token** for Jenkins.
- Created global webhook:
  - **Name:** `jenkins`
  - **URL:** `http://jenkins:8080/sonarqube-webhook/`

### Jenkins (`http://localhost:8090`)
- **Plugins:** `git`, `maven-plugin`, `sonar`, `nexus-artifact-uploader`, `pipeline-utility-steps`, `junit`, `credentials`, `credentials-binding` (full list in [`devops-lab-assignment-2/jenkins/installed-plugins.txt`](devops-lab-assignment-2/jenkins/installed-plugins.txt)).
- **Tools:**
  - JDK: `JDK17` (`/opt/java/openjdk`)
  - Maven: `MAVEN3.9` (auto-installed `3.10.3`) — [`hudson.tasks.Maven.xml`](devops-lab-assignment-2/jenkins/hudson.tasks.Maven.xml)
  - SonarQube Scanner: `sonarscanner4` (auto-installed `8.5.0.16571`) — [`hudson.plugins.sonar.SonarRunnerInstallation.xml`](devops-lab-assignment-2/jenkins/hudson.plugins.sonar.SonarRunnerInstallation.xml)
- **Credentials (IDs only — secrets never committed):**
  - `sonar-token` (Secret text — SonarQube Global Analysis Token)
  - `nexuslogin` (Username with password — Nexus `admin` credentials)
- **SonarQube Server:** `sonar-pro` → `http://sonarqube:9000` — [`hudson.plugins.sonar.SonarGlobalConfiguration.xml`](devops-lab-assignment-2/jenkins/hudson.plugins.sonar.SonarGlobalConfiguration.xml)

---

## 4. Verified Build `#5` Execution Results

- **Job:** `VProfile-CI-Pipeline` — Build `#5` (**`Finished: SUCCESS`**)
- **Commit Built:** `9f22748bf6d3b6c14e0bc98a5db1c7167f1b509e` (`local`)
- **Stages Passed:**
  1. `CHECKOUT` — Cloned `vprofile-project` (`local` branch)
  2. `BUILD` — `mvn clean install -DskipTests` built and archived `target/vprofile-v2.war` (83 MB)
  3. `UNIT TEST` — `mvn test` passed **9/9** tests (`0` failures, `0` errors)
  4. `INTEGRATION TEST` — `mvn verify -DskipUnitTests` passed **9/9** tests; JaCoCo analyzed 19 classes
  5. `CODE ANALYSIS WITH CHECKSTYLE` — `mvn checkstyle:checkstyle` generated `target/checkstyle-result.xml` (641 Checkstyle issues reported)
  6. `CODE ANALYSIS with SONARQUBE` — `sonarscanner4` analyzed 156 files, imported Checkstyle/Surefire/JaCoCo reports, SonarQube task `AaJxl2Pk6aT_33rRmIqx` succeeded, webhook fired (`globalWebhooks=1, status=SUCCESS`), **Quality Gate = `OK`**
  7. `Publish to Nexus Repository Manager` — Uploaded `com.visualpathit:vprofile:5` (`vprofile-5.war` [83 MB] and `vprofile-5.pom` [12 kB]) to `vprofile-release`

### Evidence Files Included in This Repository
- [`Jenkinsfile`](Jenkinsfile) — Updated declarative CI pipeline (`NEXUS_URL = "nexus:8081"`)
- [`devops-lab-assignment-2/evidence/jenkins_build_5_console.log`](devops-lab-assignment-2/evidence/jenkins_build_5_console.log) — Complete Build `#5` console output
- [`devops-lab-assignment-2/evidence/docker_verification.txt`](devops-lab-assignment-2/evidence/docker_verification.txt) — Running containers, `devops-net` IPs, volumes, and inter-container reachability
- [`devops-lab-assignment-2/evidence/sonarqube_verification.txt`](devops-lab-assignment-2/evidence/sonarqube_verification.txt) — SonarQube status, CE task `AaJxl2Pk6aT_33rRmIqx`, and webhook delivery log
- [`devops-lab-assignment-2/evidence/nexus_verification.txt`](devops-lab-assignment-2/evidence/nexus_verification.txt) — Nexus startup status and verified `com.visualpathit:vprofile:5` artifact summary
- [`devops-lab-assignment-2/docker/verify-stack.ps1`](devops-lab-assignment-2/docker/verify-stack.ps1) — Secret-free PowerShell verification script
