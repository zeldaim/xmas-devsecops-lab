# 로드맵: 공격 → 탐지 → 대응 → 측정을 한 레포에서

이 레포를 대표 프로젝트로 키우기 위한 계획이다. 기술을 늘어놓는 것이 목표가 아니라, **같은 서비스를 공격하고, 탐지하고, 대응하고, 그 결과를 숫자로 남기는 흐름이 끝까지 이어지게** 만드는 것이 목표다. 단계마다 "남는 증거"가 없으면 그 단계는 끝난 것이 아니다.

## 현재 상태

| 파트 | 내용 | 상태 |
|---|---|---|
| 1부 | Docker × Terraform 취약/보안 버전 비교, 스캐너, CI | 코드 완료, 실행 검증 전 |
| 2부 (`ops/`) | Ubuntu 서버 운영: Ansible, 백업·복구 시험, 가용성 점검, 장애 훈련, 기록 템플릿 | 코드 완료, 운영 시작 전 |

## 단계별 계획

| 단계 | 추가할 것 | 적용 개념 | 남는 증거 | 상태 |
|---|---|---|---|---|
| **1. Kubernetes로 이전** | kind(로컬) 또는 k3s에 같은 앱 배포. Terraform으로 클러스터와 리소스까지 관리 | Pod Security Admission(restricted), securityContext, ServiceAccount 최소 권한(RBAC), Secret 관리 | 취약/보안 매니페스트 비교, kube-bench·kubescape 점수 전후 | ⬜ |
| **2. 네트워크 보안** | Cilium 또는 Calico로 NetworkPolicy 기본 거부, egress 제한, 서비스 간 mTLS(Linkerd) | 마이크로세그멘테이션, 동서(east-west) 트래픽 통제, 제로 트러스트 | 정책 적용 전에는 API Pod에서 DB·외부로 접속 가능 → 적용 후 차단되는 캡처 | ⬜ |
| **3. 공급망 보안** | CI에서 SBOM(Syft) 생성 → Cosign 서명 → Kyverno가 서명 없는 이미지 배포를 거부 | SLSA, 이미지 서명, admission control | 서명 안 된 이미지 배포 시도가 거부되는 로그 | ⬜ |
| **4. 공격 시뮬레이션** | 취약 버전 Pod에서 컨테이너 탈출 시도(privileged·docker.sock), ServiceAccount 토큰 탈취 → API 서버 접근, 측면 이동 | MITRE ATT&CK for Containers, Atomic Red Team, Stratus Red Team(클라우드) | 시나리오별 실행 절차와 결과 (성공/차단) | ⬜ |
| **5. 런타임 탐지·대응** | Falco → Wazuh → Slack. 탐지되면 해당 Pod 격리 자동화 | 런타임 보안, 탐지 엔지니어링, SOAR | 공격 N개 중 탐지 수, 평균 탐지 시간(MTTD), 놓친 것과 그 이유 | ⬜ |
| **6. 클라우드 확장 (선택)** | Terraform으로 EKS + VPC(사설 서브넷, VPC 엔드포인트) + GuardDuty·Security Hub | IaC 보안, 클라우드 네트워크 | Checkov·tfsec 통과, 비용 기록, `terraform destroy`까지 | ⬜ |

## 다른 레포와의 연결

| 레포 | 이 로드맵에서 쓰는 곳 |
|---|---|
| `soc-detection-notes` | 5단계: 탐지 룰 작성·검증 방식 |
| `wazuh-slack-alertbot` | 5단계: Wazuh → Slack 알림 |
| `supply-chain-lab`, `api-security-supply-chain` | 3단계: SBOM·취약점 분류 |
| `zeldaim-aws-security-tf`, `terraform-soc` | 6단계: AWS 보안 Terraform 모듈 |

## 원칙

- **측정 결과를 README 맨 위에 둔다.** "무엇을 해 봤고 결과가 어땠나"가 한 줄로 보여야 한다.
- **기록은 실제로 실행한 것만 남긴다.** 못 잡은 공격, 실패한 복구도 그대로 기록한다.
- **공격은 내 실습 환경에서만 한다.** 모든 포트는 로컬 또는 사설망에만 연다.
- **클라우드 자원은 쓰고 나면 지운다.** 띄운 시각과 지운 시각, 비용을 기록한다.

## 실행 환경 메모

- 1~5단계는 Docker가 되는 컴퓨터(또는 VM)에서 한다.
- 6단계는 요금이 나온다. 하루 이틀 띄웠다가 지우는 방식으로 하고, 결제 알림(AWS Budgets)을 먼저 설정한다.

## 함께 할 정리 (레포 바깥)

- GitHub 프로필에 대표 레포 6개를 고정(pin)한다.
- 설명이 비어 있거나 겹치는 레포는 합치거나 보관(archive)한다.
