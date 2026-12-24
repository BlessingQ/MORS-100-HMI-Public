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
   - `/etc/mors100/site.json` 현장 설정 생성 (이미 있으면 유지)
   - 시각 도우미 `/usr/local/sbin/mors100-timesync` + sudoers (앱에서 NTP ↔ RTC 전환 · 수동 시각 설정)
   - Wi-Fi 권한 `/etc/polkit-1/rules.d/45-mors100-wifi.rules` (앱 설정 → Wi-Fi). 이미 설치된 Pi 는 앱 업데이트로 들어가지 않으므로 `sudo ./install.sh` 를 한 번 다시 실행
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
| 현장 화면 | 앱이 1시간마다 새 버전을 확인해 설정 탭에 표시 → 「업데이트」 칸 [다운로드] → [지금 적용] (바로 확인하려면 [업데이트 확인]) |
| 원격 | 관제 대시보드 → 장비 → [업데이트] → 버전 선택 |
| 자동 | 앱 설정 → 시스템 · 업데이트 [자동] (= `site.json` `update.auto: true`) → `check_interval_h`(기본 1시간)마다 확인 · 적용 |
| 명령 | `mors100-fetch-release --activate` (최신) · `--tag v0.1.0 --activate` (되돌리기) · `mors100-rollback` |

새 버전이 90초 안에 정상 기동하지 못하면 이전 버전으로 자동으로 돌아가고, 결과를 관제 서버에 보고합니다.

## 5. 현장 설정 `/etc/mors100/site.json`

`config/site.example.json` 이 처음 한 번 복사됩니다 (앱 사용자 소유 · `0640` — 관리자 PIN 이 들어 있음). 업데이트해도 덮어쓰지 않습니다.
대부분은 **앱 설정 화면에서 바꾸고 앱이 이 파일에 저장**합니다. 손으로 고쳤으면 앱을 다시 시작하세요 (`systemctl --user restart mors100-hmi`).

| 항목 | 내용 |
|---|---|
| `site_id` · `site_name` | 현장 ID · 화면 상단 · 원격 진단에 보이는 현장 이름 |
| `admin_pin` | 관리자 PIN (기본 `1234` — 설치 후 바꾸세요) |
| `buses.ioc` · `buses.inverter` | ch2 출력제어기(IOC-100) · ch3 인버터 + pH 미터 회선의 포트 · 9600 bps. 처음엔 빈 값 = 미지정 → 앱 **설정 → 통신 포트**에서 배정 |
| `inverters[]` | 메인팬 1 · 2 · 보조팬 (LSLV-G100 국번 21 · 22 · 23) — 최소 · 최고 Hz, 자동 Hz(`auto_hz`), 용량 코드(`kw_code`, 비우면 확인 안 함) |
| `outputs` · `inputs` · `electrolyzer_contact` | 출력제어기 OUT1~4 (순환펌프 1 · 2 · 배수펌프 · 전해수기 정지 접점), DEC1~4 (순환수조 · 전해수기 수조 최고 · 최하 수위) |
| `dol53[]` · `hm100[]` | NH₃ 센서 (DOL 53, 출력제어기 SEN · ADC1 · ADC2) · pH 미터 (HM-100, ch3 ID 1 — 다르면 바꿈) |
| `control` · `pumps` · `display` | 제어 인자 (NH₃ 경보 한계 · 재확인 주기 · 이동평균), 펌프 가동 · 정지 주기, 화면 (팬 단위 Hz/%) |
| `iot.enabled` · `iot.server_url` | 관제 서버 연결 (없으면 Linux 에서 켬 · 기본 주소) |
| `update.repo` · `auto` · `check_interval_h` · `channel` | 업데이트 저장소 · 자동 적용 여부 · 확인 주기 (시간, 기본 1) · `beta` 면 시험판도 |
| `web.*` | 원격 웹 (v0.2.5~, §5-1). `enabled` · `port` 8080 · `bind` 127.0.0.1 · `remote_control` 원격 조작 허용 · `public_url` 비우면 Tailscale 이름으로 자동 · `healthcheck_url` 에 healthchecks.io 핑 주소를 넣으면 Pi 꺼짐을 메일로 받음. 항목이 없는 예전 파일도 기본값(켜짐)으로 동작 |

다른 경로를 쓰려면 서비스 환경변수 `MORS_CONFIG` 를 바꿉니다 (`config/mors100-hmi.service`).

### 5-1. 원격 웹 (Tailscale Funnel — 무료, 포트포워딩 불필요)

v0.2.5 부터 앱이 `127.0.0.1:8080` 에서 HMI 와 같은 화면을 냅니다. 휴대폰 · PC 브라우저로 보고, 권한이 있는 계정은 조작하고, 알람을 휴대폰 알림으로 받습니다. 밖에서 접속하려면 Pi 터미널에서 한 번만:

```bash
curl -fsSL https://tailscale.com/install.sh | sudo sh
sudo tailscale up --hostname=mors100 --operator=$USER   # 나오는 링크로 로그인
tailscale funnel --bg 8080                              # 처음엔 Funnel 허용 링크가 나옴 → 승인
tailscale funnel status                                 # https://mors100.<tailnet>.ts.net (Funnel on)
```

1. Tailscale 관리 콘솔 → Machines → `mors100` → **Disable key expiry** (안 하면 180일 뒤 접속이 끊깁니다). Funnel 은 재부팅 뒤에도 저절로 다시 켜집니다.
2. 앱 **설정 → 시스템 · 업데이트 → 원격 웹** 줄의 6자리 **설정 코드**를 확인합니다 (`/var/lib/mors100/web_setup_code.txt` 에도 있음).
3. 브라우저로 위 주소를 열고 설정 코드로 **첫 관리자**를 만듭니다. 주소는 누구나 열 수 있으므로 Funnel 을 켠 뒤 바로 만들고, 비밀번호는 길게 정하세요.
4. 다른 사람은 웹에서 가입 신청 → 관리자가 보기 · 조작 · 관리자 가운데 골라 승인합니다.
5. 휴대폰에서 [알람 켜기] 를 누릅니다. 아이폰은 Safari 에서 「홈 화면에 추가」 한 뒤 그 아이콘으로 열어야 알림이 됩니다.

| 계정 | 할 수 있는 일 |
|---|---|
| 보기 | 화면 · 이력 보기, 알람 받기 |
| 조작 | + 모드 전환, 수동 모드에서 팬 · 펌프, 알람 확인 |
| 관리자 | + 제어 인자 저장, 트립 리셋, 모터 배선 · 캐리어, 계정 관리, 조작 이력 |

- 현장에서 막기: 같은 줄의 **원격 조작 허용 / 차단** (관리자 PIN). 차단하면 웹은 보기만 됩니다.
- 사람이 한 조작은 현장 · 원격 모두 누가 했는지와 함께 이력에 1년 남습니다.
- 계정은 `/var/lib/mors100/web_auth.json`, 알림 등록은 `web_push.json` — 업데이트해도 유지됩니다.
- 밖에 내보내기 끄기: `tailscale funnel --https=443 off`

## 6. 운영 명령

| 명령 | 설명 |
|---|---|
| `mors100-status` | 버전 · 서비스 · 헬스 · 관제 연결 설정 · 통신 포트 · 장비 ID · 네트워크 |
| `journalctl --user -u mors100-hmi -f` | 앱 로그 |
| `mors100-fetch-release` · `mors100-rollback` | 업데이트 · 되돌리기 |
| `sudo mors100-guard` | 자동 시작 유닛 점검 · 복구 (부팅마다 자동) |
| `sudo ./uninstall.sh [--purge]` | 제거 |

## 7. 릴리스 패키지 규격

`mors100-hmi-linux-arm64-vX.Y.Z.tar.gz` + 같은 이름 `.sha256`. tar 안: `bundle/mors100_hmi` (실행 파일) · `bundle/lib` · `bundle/data` · `bundle/web` (원격 웹, v0.2.5~) · `manifest.json`.
`vX.Y.Z-beta.N` 은 prerelease 로 올라가 `update.channel: beta` 기기만 받습니다.
