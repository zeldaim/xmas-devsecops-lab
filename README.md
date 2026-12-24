# 🎄 Santa's Secure Workshop — Docker × Terraform × 보안 실습 랩

산타 작업장의 "선물 위시리스트 API"를 **일부러 취약하게** 한 번, **보안을 강화해서** 한 번 띄워 보고, 보안 스캐너로 두 버전의 차이를 직접 확인하는 크리스마스 특별 실습이다.

- **Terraform**(docker 프로바이더)으로 로컬 Docker에 컨테이너 3개를 띄운다: API, PostgreSQL, nginx 리버스 프록시
- **취약 버전**에는 실제 사고에서 자주 보는 실수 18가지를 심어 두었다 (`[D*]` Dockerfile 7개, `[T*]` Terraform 11개)
- **보안 버전**은 같은 기능을 유지하면서 하나씩 고쳤다 (`[D1 fix]`, `[T7 fix]` 주석으로 짝을 맞춤)
- **스캐너** Checkov · Trivy · Hadolint · Gitleaks로 찾고, GitHub Actions에서 자동으로 돌린다

자세한 설명, 취약점별 원리와 수정 방법, 실습 미션, 확인 문제는 [`docs/GUIDE.md`](docs/GUIDE.md)에 있다.

**2부: 실제 운영.** 보안 버전을 Ubuntu 서버에 올려 몇 주 동안 운영하면서 장기 운영·로그 수집과 장애 복구·계정 권한 관리·백업 복구 시험·패치와 취약점 조치·가용성과 장애 대응 기록을 남긴다. Ansible 플레이북, 백업·복구 시험·가용성 점검 스크립트, 장애 훈련 6개, 기록 템플릿은 [`ops/`](ops/README.md)에 있다.

**앞으로:** Kubernetes 이전, 네트워크 정책, 공급망 서명, 공격 시뮬레이션, 런타임 탐지·대응, 클라우드 확장 계획은 [`ROADMAP.md`](ROADMAP.md)에 있다.

## 구성

```
app/                  Flask 위시리스트 API (GET/POST /wishes, GET /health)
docker/
  Dockerfile.insecure  root 실행, latest 태그, 이미지에 비밀번호, 디버그 서버
  Dockerfile.secure    멀티 스테이지, 버전 고정, non-root, gunicorn, HEALTHCHECK
nginx/nginx.conf      보안 헤더, 요청 속도 제한, JSON 접근 로그
terraform/
  insecure/           privileged, docker.sock 마운트, DB 포트 공개, 평면 네트워크, 하드코딩 비밀번호
  secure/             내부 전용 backend 네트워크, read-only, cap drop ALL, 비밀번호 파일, 리소스 제한
scan/run-scans.ps1    설치된 스캐너를 모두 돌리고 보고서 저장
.github/workflows/    CI: fmt/validate → Checkov → Hadolint → Trivy(config·image) → Gitleaks
docs/GUIDE.md         실습 교재
ops/                  2부: Linux 서버 운영 (Ansible, 백업·복구 시험, 가용성 점검, 장애 훈련, 기록 템플릿)
ROADMAP.md            고도화 계획 (K8s, 네트워크 보안, 공급망, 공격·탐지·대응, 클라우드)
```

## 아키텍처

```
취약 버전                                   보안 버전

 host:5000 ──► api (root, privileged,        host 127.0.0.1:8080
               docker.sock, debug)                 │
                 │                            ┌────▼─────┐  frontend 네트워크
 host:5432 ──► db  (latest, 비밀번호 env)      │  nginx    │  (헤더·속도 제한)
                                              └────┬─────┘
 (모두 한 네트워크)                            ┌────▼─────┐
                                              │   api     │  non-root, read-only,
                                              └────┬─────┘  cap drop ALL
                                              ┌────▼─────┐  backend 네트워크
                                              │    db     │  (internal: 외부 경로 없음)
                                              └──────────┘  포트 공개 안 함
```

## 준비물

| 도구 | 용도 | Windows 설치 예시 |
|---|---|---|
| Docker Desktop (WSL2) | 컨테이너 실행 | BIOS에서 가상화(VT-x/AMD-V) 활성화 후 설치 |
| Terraform ≥ 1.6 | 인프라 코드 | `winget install Hashicorp.Terraform` |
| Checkov | Terraform·Dockerfile 정적 분석 | `pip install checkov` |
| Trivy | 설정·이미지 취약점 | `winget install AquaSecurity.Trivy` |
| Hadolint | Dockerfile 린트 | `winget install hadolint.hadolint` |
| Gitleaks | 비밀 정보 유출 탐지 | `winget install Gitleaks.Gitleaks` |

Docker가 없어도 **정적 스캔(Checkov·Trivy config·Hadolint·Gitleaks)과 `terraform validate`는 돌릴 수 있다.**

## 빠른 시작

```powershell
# 1) 정적 스캔: 취약 버전은 경고가 쏟아지고, 보안 버전은 깨끗해야 한다
pwsh scan/run-scans.ps1

# 2) 취약 버전 띄우기 (실습이 끝나면 바로 destroy)
cd terraform/insecure
terraform init
terraform apply
curl http://127.0.0.1:5000/wishes
terraform destroy

# 3) 보안 버전 띄우기
cd ../secure
terraform init
terraform apply
curl -X POST http://127.0.0.1:8080/wishes -H "Content-Type: application/json" -d '{"child":"Mina","gift":"telescope"}'
curl http://127.0.0.1:8080/wishes
terraform destroy
```

## ⚠️ 안전 수칙

- 취약 버전은 **실습용**이다. 모든 포트를 `127.0.0.1`에만 열어 두었지만, privileged 컨테이너와 docker.sock 마운트는 호스트를 장악할 수 있는 설정이다. 실습이 끝나면 즉시 `terraform destroy` 한다.
- 코드에 들어 있는 비밀번호(`NorthPole2026!`)는 가짜 실습용 값이다. 실제 서비스에 쓰지 않는다.
- `terraform.tfstate`와 `.secrets/`에는 비밀번호가 평문으로 남는다. 둘 다 `.gitignore`에 들어 있다. 절대 커밋하지 않는다.
