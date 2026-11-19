# MORS-100 HMI — 설치 안내서

㈜아이온텍 **MORS-100 다상연계 악취저감 장치**(Multi-phase Odor Reduction System)의 터치 HMI 앱을 **Raspberry Pi 5** 에 설치 · 자동 시작 · 자동 업데이트하는 저장소입니다.

> 이 저장소에는 **설치 스크립트와 빌드된 앱 패키지(Releases)만** 있습니다. 앱 소스 코드는 포함하지 않습니다.

## 1. 대상 환경

| 항목 | 요구 사항 |
|---|---|
| 보드 | Raspberry Pi 5 (4 GB 이상) |
| OS | Raspberry Pi OS **64-bit, Desktop** (Bookworm 이상). Lite 불가 — 화면이 필요합니다 |
| 화면 | 10.1" 1920×1080 터치 |
| 네트워크 | 설치 · 업데이트 · 관제 서버(iot.ionteclab.com) 연결에 인터넷 필요 |

## 2. 설치 (한 줄)

Raspberry Pi 5 의 터미널에서:

```bash
curl -fsSL https://raw.githubusercontent.com/BlessingQ/MORS-100-HMI-Public/main/bootstrap.sh | bash
```

1. `git` · 한글 글꼴 설치 → 이 저장소를 `~/MORS-100-HMI-Public` 에 클론
2. `install.sh` 를 `sudo` 로 실행
   - `/opt/mors100/` 구성 (`releases/`, `current` 링크, `bin/`, `health/`)
   - GitHub **Releases 의 최신 패키지**를 받아 **sha256 검증** 후 설치
   - `/etc/mors100/config.yaml` 설정 파일 생성 (이미 있으면 유지)
   - 데스크톱 **자동 로그인**, **화면 꺼짐 방지**
   - **systemd 사용자 서비스** → 부팅 시 앱 자동 시작, 죽으면 5초 뒤 재시작
3. `sudo reboot` → 자동 로그인 → 앱이 전체화면으로 시작

옵션: `--local app.tar.gz` (직접 빌드한 패키지) · `--user pi` · `--no-kiosk` · `--keep-modemmanager`

## 3. 관제 서버 연결

앱이 켜지면 `wss://iot.ionteclab.com/ws/device` 에 스스로 연결합니다. 처음 연결된 장비는 관제 대시보드에 장치 종류 **「다상연계 악취저감」 · 승인 대기**로 나타나므로 관리자가 **승인**합니다.
장비 ID 는 `rpi-<Pi 시리얼>` 이고 토큰은 `~/iontec/state/identity.json` 에 저장됩니다 (지우면 대시보드에서 「등록 초기화」 후 재승인).

## 4. 업데이트

| 방법 | 순서 |
|---|---|
| 현장 화면 | 「업데이트」 칸 → [업데이트 확인] → [받기] → [적용 (재시작)] |
| 원격 | 관제 대시보드 → 장비 → [업데이트] → 버전 선택 |
| 자동 | `config.yaml` `update.auto: true` → `check_interval_h` 마다 |
| 명령 | `mors100-fetch-release --activate` (최신) · `--tag v0.1.0 --activate` (되돌리기) · `mors100-rollback` |

새 버전이 90초 안에 정상 기동하지 못하면 이전 버전으로 자동으로 돌아가고, 결과를 관제 서버에 보고합니다.

## 5. 설정 `/etc/mors100/config.yaml`

`config/config.example.yaml` 이 처음 한 번 복사됩니다. 업데이트해도 덮어쓰지 않습니다.

| 항목 | 내용 |
|---|---|
| `site_name` | 화면 상단 · 원격 진단에 보이는 현장 이름 |
| `iot.enabled` · `iot.server_url` | 관제 서버 연결 |
| `update.repo` · `auto` · `check_interval_h` · `channel` | 업데이트 저장소 · 자동 여부 · 주기 · `beta` 면 시험판도 |

## 6. 운영 명령

| 명령 | 설명 |
|---|---|
| `mors100-status` | 버전 · 서비스 · 헬스 · 관제 장비 ID · 네트워크 |
| `journalctl --user -u mors100-hmi -f` | 앱 로그 |
| `mors100-fetch-release` · `mors100-rollback` | 업데이트 · 되돌리기 |
| `sudo mors100-guard` | 자동 시작 유닛 점검 · 복구 (부팅마다 자동) |
| `sudo ./uninstall.sh [--purge]` | 제거 |

## 7. 릴리스 패키지 규격

`mors100-hmi-linux-arm64-vX.Y.Z.tar.gz` + 같은 이름 `.sha256`. tar 안: `bundle/mors100_hmi` (실행 파일) · `bundle/lib` · `bundle/data` · `manifest.json`.
`vX.Y.Z-beta.N` 은 prerelease 로 올라가 `update.channel: beta` 기기만 받습니다.
