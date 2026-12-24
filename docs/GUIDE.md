# 🎄 Santa's Secure Workshop 실습 교재

## 0. 이 실습에서 얻는 것

크리스마스 이브, 산타 작업장의 "선물 위시리스트 API"가 급하게 배포됐다. 엘프 개발자는 동작만 확인하고 퇴근했다. 여러분은 보안 담당 엘프다. 오늘 밤 안에 이 서비스를 **공격자의 눈으로 점검하고, 고치고, 다시는 같은 실수가 배포되지 않게 자동 검사까지 걸어야** 한다.

| 끝나면 할 수 있는 것 | 다루는 도구 |
|---|---|
| Dockerfile에서 위험한 패턴 7가지를 찾고 고친다 | Docker, Hadolint, Trivy |
| 컨테이너 실행 설정(권한·네트워크·자원)을 최소 권한으로 만든다 | Terraform docker 프로바이더 |
| Terraform 코드와 state에서 비밀 정보가 새는 경로를 막는다 | Terraform, Gitleaks |
| 스캐너 결과를 읽고, CI에서 자동으로 배포를 막는다 | Checkov, Trivy, GitHub Actions |

### 위협 모델: 공격자는 무엇을 노리나

```
① 인터넷 → API 취약점(디버거, 인젝션)        → 컨테이너 안에서 코드 실행
② 컨테이너 안 → root + privileged + docker.sock → 호스트 전체 장악 (컨테이너 탈출)
③ 이미지·코드·state → 하드코딩된 비밀번호        → DB 직접 접속
④ 노출된 DB 포트 → 비밀번호 대입                   → 위시리스트(개인정보) 유출
⑤ latest 태그·고정 안 된 의존성 → 공급망 오염      → 악성 코드가 섞인 이미지 배포
```

보안의 핵심은 **한 겹이 뚫려도 다음 겹에서 막히게** 하는 것(심층 방어)이다. 취약 버전은 ①이 뚫리는 순간 ②로 곧장 넘어간다. 보안 버전은 ①이 뚫려도 non-root, read-only, 권한 제거, 네트워크 분리 때문에 ②~④로 넘어가기 어렵다.

## 1. 이미지 보안: Dockerfile 7가지

| 태그 | 취약 버전 | 왜 위험한가 | 보안 버전 |
|---|---|---|---|
| **D1** | `FROM python:latest` | 같은 Dockerfile인데 빌드할 때마다 다른 이미지가 된다. 재현이 안 되고, 오염된 이미지가 들어와도 모른다 | 정확한 버전 `python:3.12.8-slim-bookworm`, CI에서는 `@sha256:` 다이제스트까지 고정 |
| **D2** | `ENV DB_PASSWORD=...` | 이미지 레이어에 영원히 남는다. `docker history`, `docker inspect`로 누구나 본다. 이미지를 레지스트리에 올리면 유출 | 이미지에는 비밀을 넣지 않고, 실행할 때 읽기 전용 **파일**로 전달 (`DB_PASSWORD_FILE`) |
| **D3** | `COPY . /app` | `.git`, `.env`, 키 파일까지 이미지에 들어갈 수 있다 | 필요한 파일만 `COPY app.py`, `.dockerignore` 사용 |
| **D4** | `apt-get install curl vim` | 공격 도구를 미리 깔아 준 셈이다. 패키지가 많을수록 취약점(CVE)도 많다 | 멀티 스테이지 빌드로 실행 이미지에는 가상환경과 앱만, `slim` 이미지 |
| **D5** | `USER` 없음 → root | 앱이 뚫리면 공격자도 컨테이너 안 root. 커널 취약점 하나면 호스트까지 | 고정 UID `10001`의 전용 사용자, `USER 10001:10001` |
| **D6** | Flask 개발 서버 + `debug=1` | Werkzeug 디버거는 브라우저에서 **파이썬 코드를 실행**할 수 있는 기능이다. 원격 코드 실행 그 자체 | `gunicorn` 운영 서버, 디버그 끔 |
| **D7** | `HEALTHCHECK` 없음 | 앱이 멈춰도 컨테이너는 "실행 중". 장애를 늦게 안다 | `HEALTHCHECK`로 `/health` 확인 (curl 없이 파이썬으로) |

### 직접 확인하기

```powershell
# D2: 이미지에 박힌 비밀번호 보기 (취약 버전 이미지를 빌드한 뒤)
docker history --no-trunc santa-workshop-api:insecure | Select-String PASSWORD
docker inspect santa-workshop-api:insecure --format '{{json .Config.Env}}'

# D5: 누구로 실행되나
docker exec workshop-api-insecure id     # uid=0(root)
docker exec workshop-api id              # uid=10001

# 이미지 크기와 취약점 수 비교
docker images santa-workshop-api
trivy image --severity HIGH,CRITICAL santa-workshop-api:insecure
trivy image --severity HIGH,CRITICAL santa-workshop-api:secure
```

> **포인트:** "slim 이미지 + 멀티 스테이지"만으로도 이미지 크기와 CVE 수가 크게 줄어든다. 숫자는 실행 시점의 취약점 DB에 따라 다르니, 결과를 캡처해 두고 비교하자.

## 2. 실행 보안: 컨테이너를 어떻게 띄우나

Dockerfile이 깨끗해도 **실행 옵션** 하나로 모든 보호가 무너진다. 이 부분은 Terraform `docker_container` 리소스에 있다.

| 태그 | 취약 설정 | 공격 시나리오 | 보안 설정 |
|---|---|---|---|
| **T7** | `privileged = true` | 모든 리눅스 권한과 장치 접근. 호스트 디스크를 마운트해 파일을 고치는 것만으로 탈출 | 기본값(false) 유지 |
| **T8** | `/var/run/docker.sock` 마운트 | 컨테이너 안에서 `docker run -v /:/host ...` 로 호스트 루트를 마운트한 새 컨테이너를 띄울 수 있다. **docker.sock = 호스트 root 권한** | 마운트하지 않음 |
| **T10** | root, 쓰기 가능한 루트 FS, 기본 권한 | 공격자가 도구를 내려받아 설치하고, 바이너리를 바꿔치기 | `user = "10001:10001"`, `read_only = true` + `/tmp`만 tmpfs(`noexec`), `capabilities { drop = ["ALL"] }`, `no-new-privileges` |
| **T5** | DB 포트 5432 공개 | 인터넷에서 비밀번호 대입, 알려진 DB 취약점 공격 | 포트 공개 안 함, 내부 네트워크에서만 접근 |
| **T3** | 네트워크 하나 | API가 뚫리면 같은 망의 모든 것에 접근 | `frontend`(nginx↔api), `backend`(api↔db, **`internal = true`** 로 외부 경로 차단) |
| **T9** | 앱 포트 직접 공개 | 속도 제한·보안 헤더 없음, 앱 서버가 바로 인터넷에 노출 | nginx만 `127.0.0.1:8080`에 공개, 헤더·속도 제한·허용 메서드 제한 |
| **T6** | 자원 제한·헬스체크·재시작 정책 없음 | 요청 폭주나 메모리 누수로 호스트 전체가 멈춤(DoS) | `memory`, `cpu_shares`, `healthcheck`, `restart = "unless-stopped"` |

### "capabilities drop ALL"은 무엇을 빼는 걸까

리눅스는 root의 힘을 **capability**라는 조각으로 나눈다. 예: `NET_RAW`(원시 패킷 생성 → 스푸핑), `SYS_ADMIN`(마운트 등 거의 모든 것), `CHOWN`, `SETUID`. 웹 API는 이 중 **아무것도 필요 없다.** 그래서 전부 빼고, 정말 필요한 것만 `add`로 돌려준다. nginx도 8080 포트(1024 이상)를 쓰는 비특권 이미지라서 `NET_BIND_SERVICE`조차 필요 없다.

### 직접 확인하기

```powershell
# T8: docker.sock이 있으면 컨테이너 안에서 호스트의 컨테이너 목록이 보인다
docker exec workshop-api-insecure ls -l /var/run/docker.sock

# T10: 읽기 전용 루트 FS
docker exec workshop-api touch /app/hacked      # Read-only file system
docker exec workshop-api sh -c 'echo x > /tmp/x && /tmp/x'   # noexec → Permission denied

# T3·T5: DB는 호스트에서 접속되지 않아야 한다
Test-NetConnection 127.0.0.1 -Port 5432          # 보안 버전: 실패가 정상

# 보안 설정 한눈에 보기
docker inspect workshop-api --format 'User={{.Config.User}} RO={{.HostConfig.ReadonlyRootfs}} Priv={{.HostConfig.Privileged}} CapDrop={{.HostConfig.CapDrop}} SecOpt={{.HostConfig.SecurityOpt}}'
```

## 3. Terraform 보안: 코드와 state

| 태그 | 취약 | 왜 위험한가 | 보안 |
|---|---|---|---|
| **T1** | `version = ">= 3.0"` | 새 메이저 버전이 나오면 동작이 바뀌거나 깨진다. 공급망 관점에서도 통제 밖 | `~> 3.0` + `.terraform.lock.hcl` 커밋 (해시 고정) |
| **T2** | `locals { db_password = "..." }` | Git 이력에 영원히 남는다. 저장소를 public으로 바꾸는 순간 유출 | `random_password`로 생성, 코드에 값 없음 |
| **T4** | `postgres:latest` | D1과 같은 문제 | 버전 고정 + **`validation` 블록**으로 `latest`를 아예 거부 |
| **T11** | `output "db_password"` 평문 | `apply`할 때마다 화면·CI 로그에 출력 | 출력하지 않음 (필요하면 `sensitive = true`) |

### state 파일은 비밀 금고가 아니다

`random_password`로 만들어도 **값은 `terraform.tfstate`에 평문으로 저장된다.** `sensitive = true`는 화면 출력만 가릴 뿐 state는 그대로다. 그래서:

1. state를 **절대 Git에 커밋하지 않는다** (`.gitignore`에 `*.tfstate*`)
2. 팀에서는 **암호화된 원격 백엔드**(예: S3 + SSE-KMS + 버킷 정책, Terraform Cloud)를 쓰고 접근 권한을 최소로
3. 가능하면 비밀 값 자체를 Terraform이 아니라 **비밀 관리 서비스**(AWS Secrets Manager, Vault)가 만들고, 앱은 실행 시점에 거기서 읽는다

### 환경변수 대신 파일로 넘기는 이유

환경변수는 `docker inspect`, `/proc/<pid>/environ`, 오류 보고서, 자식 프로세스에 그대로 노출된다. 보안 버전은 `POSTGRES_PASSWORD_FILE`·`DB_PASSWORD_FILE`로 **읽기 전용 마운트된 파일 경로**만 넘긴다. Kubernetes Secret 볼륨, Docker Swarm secret, ECS의 Secrets Manager 연동이 모두 같은 원리다.

## 4. 공급망과 CI: 사람이 아니라 파이프라인이 막게

| 단계 | 도구 | 잡는 것 |
|---|---|---|
| 형식·문법 | `terraform fmt -check`, `terraform validate` | 오타, 잘못된 참조 |
| IaC 정적 분석 | **Checkov**, **Trivy config** | privileged, 포트 공개, latest, 비밀 하드코딩 등 설정 실수 |
| Dockerfile 린트 | **Hadolint** | 버전 미고정 `apt-get`, `latest`, `USER` 누락 등 |
| 이미지 취약점 | **Trivy image** | OS 패키지·파이썬 라이브러리의 알려진 CVE |
| 비밀 탐지 | **Gitleaks** | 코드와 **Git 이력 전체**의 비밀번호·키 |

`.github/workflows/devsecops.yml`은 두 버전을 매트릭스로 돌린다. **취약 버전은 결과만 보여 주고(`continue-on-error`), 보안 버전은 HIGH·CRITICAL이 하나라도 나오면 실패**한다. 실제 팀에서는 보안 버전 쪽 규칙만 남겨 두면 된다.

### 스캐너 결과를 읽는 법

1. **심각도부터:** CRITICAL·HIGH만 먼저. 모든 경고를 0으로 만드는 것이 목표가 아니다
2. **고칠 수 있는가:** `--ignore-unfixed`는 아직 패치가 없는 CVE를 숨긴다. 패치가 나오면 다시 뜬다
3. **오탐이면 근거를 남기고 예외 처리:** Checkov는 리소스에 `#checkov:skip=<ID>:<이유>` 주석, Trivy는 `.trivyignore`. **이유 없는 예외는 금지**
4. **같은 문제를 여러 도구가 잡는다:** 예를 들어 `latest` 태그는 Hadolint·Checkov·Trivy가 모두 잡을 수 있다. 하나만 고치면 셋 다 사라진다

> **확인 필요:** 스캐너마다 규칙 ID와 기본 규칙 목록은 버전에 따라 바뀐다. 이 교재는 규칙 ID 대신 "무엇을 잡는가"로 설명했다. 실제로 돌린 결과(`scan/reports/`)를 보고 어떤 ID가 어느 태그에 해당하는지 표에 직접 채워 보자(미션 2).

## 5. 실습 미션

| # | 미션 | 성공 기준 |
|---|---|---|
| 1 | 정적 스캔만 먼저 돌린다 (`pwsh scan/run-scans.ps1`) | 취약 버전은 경고 다수, 보안 버전은 종료 코드 0 |
| 2 | 스캐너 결과의 규칙 ID를 D1~D7, T1~T11에 짝지어 표로 만든다 | 18개 중 스캐너가 **잡지 못한** 항목이 무엇인지 찾기 (힌트: D6 디버그 모드, T3 평면 네트워크) |
| 3 | 취약 버전을 띄우고 `docker history`로 비밀번호를 찾는다 | 이미지 레이어에서 `NorthPole2026!` 발견 |
| 4 | 취약 버전 컨테이너 안에서 docker.sock으로 호스트 컨테이너 목록을 본다 | "컨테이너 하나 = 호스트 전체"를 체감 (조회만 하고 다른 조작은 하지 않는다) |
| 5 | 보안 버전을 띄우고 2장의 확인 명령을 모두 실행한다 | 읽기 전용, noexec, uid 10001, DB 포트 접속 실패 |
| 6 | nginx 속도 제한을 확인한다 (1초에 50번 요청) | 일부 응답이 `503` |
| 7 | 보안 버전 Dockerfile에 일부러 `FROM python:latest`를 넣고 스캔·CI를 돌린다 | 스캐너가 잡고 CI가 실패 |
| 8 | `git log`에 가짜 AWS 키를 커밋했다가 지우고 Gitleaks를 돌린다 | 현재 파일에서 지워도 **이력에서 탐지됨** → 비밀이 커밋되면 "지우기"가 아니라 "폐기·교체"가 답 |

> 미션 8은 반드시 연습용 저장소에서, 실제 키가 아닌 문서용 예시 형식의 값으로 한다.

## 6. 확인 문제

**Q1.** 보안 버전에서도 `terraform.tfstate`를 Git에 올리면 안 되는 이유는?

<details><summary>정답 및 풀이</summary>

`random_password`의 결과는 **state에 평문으로 저장**된다. `sensitive = true`는 화면 출력만 가린다. state는 암호화된 원격 백엔드에 두고 접근을 최소화한다.

</details>

**Q2.** 컨테이너에 `/var/run/docker.sock`을 마운트하는 것이 왜 privileged와 맞먹는 위험인가?

<details><summary>정답 및 풀이</summary>

docker.sock으로 Docker 데몬에 명령을 보낼 수 있다. 공격자는 호스트 루트(`/`)를 마운트한 새 컨테이너를 띄워 호스트 파일을 마음대로 고칠 수 있다. Docker 데몬은 root로 돌기 때문에 **docker.sock 접근 = 호스트 root**다.

</details>

**Q3.** `read_only = true`를 켰더니 앱이 시작하지 않는다. 가장 알맞은 대처는?

<details><summary>정답 및 풀이</summary>

읽기 전용을 끄는 것이 아니라, 앱이 쓰는 경로(예: `/tmp`, gunicorn의 `--worker-tmp-dir`)만 **tmpfs**로 열어 준다. 가능하면 `noexec,nosuid`를 붙여 그 경로에서 실행 파일이 돌지 못하게 한다.

</details>

**Q4.** 환경변수와 비밀 파일 마운트 중 무엇이 더 안전하며, 그 이유는?

<details><summary>정답 및 풀이</summary>

파일 마운트. 환경변수는 `docker inspect`, `/proc/*/environ`, 로그, 자식 프로세스로 새기 쉽다. 파일은 읽기 전용으로 마운트하고 권한으로 접근을 제한할 수 있다.

</details>

**Q5.** `backend` 네트워크에 `internal = true`를 주면 무엇이 달라지나?

<details><summary>정답 및 풀이</summary>

그 네트워크에는 호스트·인터넷으로 나가는 경로가 없다. DB는 같은 네트워크의 API와만 통신할 수 있고, 뚫리더라도 외부로 데이터를 직접 내보내거나 악성 코드를 내려받기 어렵다.

</details>

**Q6.** 이미지 태그를 버전으로 고정했는데도 다이제스트(`@sha256:`)까지 고정하라고 하는 이유는?

<details><summary>정답 및 풀이</summary>

태그는 **움직일 수 있다.** 같은 `3.12.8-slim` 태그도 다시 푸시되면 내용이 바뀐다. 다이제스트는 내용의 해시라서 절대 바뀌지 않는다. 대신 보안 패치를 받으려면 다이제스트를 주기적으로 갱신해야 한다(Dependabot·Renovate 같은 도구로 자동화).

</details>

**Q7.** Gitleaks가 과거 커밋에서 실제 클라우드 키를 찾았다. 가장 먼저 할 일은?

<details><summary>정답 및 풀이</summary>

**키를 즉시 폐기·교체**한다. Git 이력에서 지우는 것(history rewrite)은 그 다음이다. 이미 복제·캐시됐을 수 있으므로 "지우면 끝"이 아니다. 이후 CloudTrail 등으로 그 키가 쓰인 흔적을 확인한다.

</details>

**Q8.** 스캐너가 보안 버전에서 경고를 냈는데 검토해 보니 실습 환경에서는 문제가 아니었다. 어떻게 처리해야 하나?

<details><summary>정답 및 풀이</summary>

해당 리소스에 **규칙 ID와 이유를 적은 예외 주석**을 남긴다(Checkov `#checkov:skip=...:이유`, Trivy `.trivyignore`). 스캐너를 끄거나 CI를 `continue-on-error`로 바꾸는 것은 답이 아니다.

</details>

## 7. 한 장 체크리스트

<div class="summary" markdown="1">

**이미지**
- [ ] 정확한 버전 + 다이제스트 고정, `latest` 금지
- [ ] 멀티 스테이지, `slim`/distroless, 불필요한 도구 없음
- [ ] 이미지에 비밀 없음 (`ENV`, `ARG`, `COPY` 모두)
- [ ] `.dockerignore`, 필요한 파일만 `COPY`
- [ ] 고정 UID의 non-root `USER`
- [ ] 운영 서버(gunicorn 등), 디버그 끔
- [ ] `HEALTHCHECK`

**실행**
- [ ] privileged 금지, docker.sock 마운트 금지
- [ ] `read_only` + 필요한 경로만 tmpfs(`noexec,nosuid`)
- [ ] `capabilities drop ALL`, `no-new-privileges`
- [ ] 메모리·CPU 제한, 재시작 정책
- [ ] DB 등 내부 서비스는 포트 공개 금지, `internal` 네트워크
- [ ] 외부 노출은 리버스 프록시 하나, 보안 헤더·속도 제한

**Terraform**
- [ ] 프로바이더 버전 범위 + lock 파일 커밋
- [ ] 코드에 비밀 없음, 출력에 비밀 없음
- [ ] state는 암호화된 원격 백엔드, Git 금지
- [ ] `validation` 블록으로 위험한 입력값 거부

**CI**
- [ ] fmt/validate → IaC 스캔 → Dockerfile 린트 → 이미지 스캔 → 비밀 탐지
- [ ] HIGH·CRITICAL이면 배포 차단
- [ ] 예외는 이유와 함께 코드에 기록

</div>

## 8. 더 나아가기

- **런타임 탐지:** 정적 스캔은 "배포 전"만 본다. 실행 중 이상 행동(컨테이너 안 셸 실행, 예상 밖 네트워크 연결)은 Falco나 Wazuh의 Docker 모듈로 잡는다. soc-detection-notes의 탐지 룰 작업과 연결해 볼 수 있다
- **SBOM:** `trivy image --format cyclonedx`로 이미지 구성 요소 목록을 만들어 보관하면, 새 CVE가 나왔을 때 영향받는 이미지를 바로 찾을 수 있다
- **이미지 서명:** Cosign으로 이미지에 서명하고, 배포할 때 서명을 검증한다
- **AWS로 확장:** 같은 구조를 ECS Fargate + ECR(스캔) + Secrets Manager + 보안 그룹으로 옮기면, `internal` 네트워크는 프라이빗 서브넷, nginx는 ALB + WAF가 된다
