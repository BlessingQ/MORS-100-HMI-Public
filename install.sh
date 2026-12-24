#!/usr/bin/env bash
# MORS-100 HMI 설치 스크립트 — Raspberry Pi 5 / Raspberry Pi OS (64-bit, Desktop, Bookworm 이상)
# (Methanics-HMI-Public install.sh 에서 옮김 — 앱 · 자동 시작 · 업데이트 · 관제 연결 · 시각 도우미)
#
# 하는 일:
#   1. 필수 패키지 설치, 앱 사용자를 dialout 그룹에 추가, ModemManager 제거 (USB-RS485 변환기에 AT 명령을 보내지 않게)
#   2. /opt/mors100 구성 (releases/, current -> 심볼릭 링크, bin/, downloads/, health/), 데이터 /var/lib/mors100
#   3. GitHub Releases 에서 최신 앱 패키지 다운로드 + sha256 검증 + 설치 (--local <tar.gz> 로 대체 가능)
#   4. /etc/mors100/site.json 현장 설정 배치 (config/site.example.json 복사 — 이미 있으면 유지, 관리자 PIN 이 있어 0640 · 앱 사용자 소유)
#   5. 키오스크: 데스크톱 자동 로그인, 화면 꺼짐 방지
#   6. systemd 사용자 서비스 -> 부팅 시 앱 자동 시작, 죽으면 5초 뒤 재시작 (멈춤 감지는 앱 안 감시)
#   7. 자동 시작 보호 (root mors100-guard.service) -> 전원 급차단으로 유닛 파일이 비어도 부팅 때 복구
#   8. 시각 도우미 /usr/local/sbin/mors100-timesync + sudoers (앱에서 NTP/RTC 전환 · 수동 시각 설정)
#   9. Wi-Fi 권한 /etc/polkit-1/rules.d/45-mors100-wifi.rules (앱에서 Wi-Fi 설정 — 앱 사용자에게만, sudo 없이)
#
# 사용법:
#   sudo ./install.sh                     # 최신 릴리스 설치
#   sudo ./install.sh --local app.tar.gz  # 직접 빌드한 패키지 설치
#   sudo ./install.sh --user pi           # 앱을 실행할 데스크톱 사용자 (기본: sudo 를 호출한 사용자)
#   sudo ./install.sh --no-kiosk          # 자동 로그인 · 화면 설정을 건드리지 않음
#   sudo ./install.sh --keep-modemmanager # ModemManager 를 지우지 않음
set -euo pipefail

REPO="${MORS_REPO:-BlessingQ/MORS-100-HMI-Public}"
APP_ROOT=/opt/mors100
CONF_DIR=/etc/mors100
DATA_DIR=/var/lib/mors100
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

LOCAL_PKG=""
APP_USER="${SUDO_USER:-}"
KIOSK=1
KEEP_MM=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --local) LOCAL_PKG="$2"; shift 2 ;;
    --user) APP_USER="$2"; shift 2 ;;
    --no-kiosk) KIOSK=0; shift ;;
    --keep-modemmanager) KEEP_MM=1; shift ;;
    -h|--help) sed -n '2,21p' "$0"; exit 0 ;;
    *) echo "알 수 없는 옵션: $1" >&2; exit 1 ;;
  esac
done

log()  { printf '\033[1;36m[MORS-100]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[MORS-100] 경고:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[MORS-100] 오류:\033[0m %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "sudo 로 실행하세요:  sudo ./install.sh"
[[ -n "$APP_USER" && "$APP_USER" != "root" ]] || die "앱을 실행할 데스크톱 사용자를 --user 로 지정하세요 (예: --user pi)"
id "$APP_USER" >/dev/null 2>&1 || die "사용자 '$APP_USER' 가 없습니다"
APP_HOME="$(getent passwd "$APP_USER" | cut -d: -f6)"
APP_UID="$(id -u "$APP_USER")"

ARCH="$(uname -m)"
[[ "$ARCH" == "aarch64" ]] || warn "aarch64 가 아닙니다 ($ARCH). Raspberry Pi OS 64-bit 가 필요합니다."
if grep -q "Raspberry Pi 5" /proc/device-tree/model 2>/dev/null; then
  log "기기: $(tr -d '\0' < /proc/device-tree/model)"
else
  warn "Raspberry Pi 5 가 아닌 것으로 보입니다: $(tr -d '\0' < /proc/device-tree/model 2>/dev/null || echo unknown)"
fi

# ── 1. 패키지 ────────────────────────────────────────────────────────────────
log "패키지 설치"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
# fonts-noto-cjk: 터미널 · 바탕화면의 한글 (앱 화면은 글꼴을 앱에 넣어 둠)
apt-get install -y -qq curl jq git ca-certificates libgtk-3-0 liblzma5 libstdc++6 fonts-noto-cjk locales >/dev/null
# 앱 실행 래퍼가 LANG=ko_KR.UTF-8 을 쓰므로 로캘을 만들어 둔다 (시스템 기본 언어는 바꾸지 않음)
if ! locale -a 2>/dev/null | grep -qi '^ko_KR\.utf-\?8$'; then
  sed -i 's/^# *\(ko_KR\.UTF-8 UTF-8\)/\1/' /etc/locale.gen && locale-gen >/dev/null 2>&1 || warn "ko_KR.UTF-8 로캘 생성 실패"
fi
usermod -aG dialout "$APP_USER"
if [[ $KEEP_MM -eq 0 ]] && dpkg -s modemmanager >/dev/null 2>&1; then
  # ModemManager 는 새 USB 시리얼마다 AT 명령을 보낸다 — RS-485 버스에 엉뚱한 바이트가 나가 장치 응답이 깨질 수 있다
  log "ModemManager 제거 (USB-RS485 변환기 보호)"
  systemctl disable --now ModemManager.service >/dev/null 2>&1 || true
  apt-get purge -y -qq modemmanager >/dev/null || warn "ModemManager 제거 실패"
fi

# ── 2. 디렉터리 · 명령 ──────────────────────────────────────────────────────
log "디렉터리 구성: $APP_ROOT · $DATA_DIR"
install -d -o "$APP_USER" -g "$APP_USER" "$APP_ROOT" "$APP_ROOT/releases" "$APP_ROOT/health" "$APP_ROOT/bin" "$APP_ROOT/downloads"
install -d -o "$APP_USER" -g "$APP_USER" -m 0750 "$DATA_DIR"
install -d "$CONF_DIR"

for s in fetch-release apply-update rollback run status; do
  install -m 0755 -o "$APP_USER" -g "$APP_USER" "$SRC_DIR/scripts/mors100-$s.sh" "$APP_ROOT/bin/mors100-$s"
done
install -m 0755 -o root -g root "$SRC_DIR/scripts/mors100-guard.sh" "$APP_ROOT/bin/mors100-guard"
ln -sfn "$APP_ROOT/bin/mors100-guard" /usr/local/sbin/mors100-guard
for s in status fetch-release apply-update rollback; do
  ln -sfn "$APP_ROOT/bin/mors100-$s" "/usr/local/bin/mors100-$s"
done
printf 'MORS_REPO=%s\n' "$REPO" > "$APP_ROOT/repo.env"
printf 'APP_USER=%s\nAPP_UID=%s\nAPP_HOME=%s\n' "$APP_USER" "$APP_UID" "$APP_HOME" > "$APP_ROOT/app.env"

# ── 3. 앱 패키지 ─────────────────────────────────────────────────────────────
if [[ -n "$LOCAL_PKG" ]]; then
  log "로컬 패키지 설치: $LOCAL_PKG"
  sudo -u "$APP_USER" MORS_REPO="$REPO" "$APP_ROOT/bin/mors100-fetch-release" --local "$LOCAL_PKG" --activate
else
  log "GitHub Releases 에서 최신 패키지 확인: $REPO"
  # 처음 설치는 서비스가 아직 없어 current 링크만 잡힌다 (서비스는 6장에서 켬)
  if ! sudo -u "$APP_USER" MORS_REPO="$REPO" "$APP_ROOT/bin/mors100-fetch-release" --activate; then
    warn "릴리스를 가져오지 못했습니다. 나중에 'mors100-fetch-release --activate' 를 다시 실행하거나 --local 로 설치하세요."
  fi
fi

# ── 4. 현장 설정 (site.json) ─────────────────────────────────────────────────
# 앱이 읽고 고쳐 쓴다 (통신 포트 · 제어 인자 · 장치 연결 화면). 관리자 PIN 이 들어 있어 다른 사용자는 읽지 못하게 한다.
if [[ ! -f "$CONF_DIR/site.json" ]]; then
  log "현장 설정 생성: $CONF_DIR/site.json (site.example.json 복사 — 통신 포트는 앱 설정 → 통신 포트에서 배정)"
  install -m 0640 "$SRC_DIR/config/site.example.json" "$CONF_DIR/site.json"
else
  log "현장 설정 유지: $CONF_DIR/site.json"
fi
chown "$APP_USER":"$APP_USER" "$CONF_DIR/site.json"
chmod 0640 "$CONF_DIR/site.json"

# ── 5. 키오스크 ──────────────────────────────────────────────────────────────
if [[ $KIOSK -eq 1 ]] && command -v raspi-config >/dev/null; then
  log "키오스크: 데스크톱 자동 로그인($APP_USER), 화면 꺼짐 방지"
  raspi-config nonint do_boot_behaviour B4 || warn "자동 로그인 설정 실패 (raspi-config)"
  raspi-config nonint do_blanking 1 || warn "화면 꺼짐 방지 설정 실패 (raspi-config)"
fi

# ── 6. systemd 사용자 서비스 (부팅 시 자동 시작 · 꺼지면 다시 켬) ─────────────
log "systemd 사용자 서비스 등록: mors100-hmi.service"
USER_UNIT_DIR="$APP_HOME/.config/systemd/user"
install -d -o "$APP_USER" -g "$APP_USER" "$APP_HOME/.config" "$APP_HOME/.config/systemd" "$USER_UNIT_DIR"
install -d -o root -g root "$APP_ROOT/units"   # 원본 보관 — mors100-guard 가 부팅마다 비교해 복구
for u in mors100-hmi.service; do
  [[ -s "$SRC_DIR/config/$u" ]] || die "유닛 파일이 비어 있습니다: $SRC_DIR/config/$u (git pull 로 다시 받으세요)"
  install -m 0644 -o root -g root "$SRC_DIR/config/$u" "$APP_ROOT/units/$u"
  rm -f "$USER_UNIT_DIR/$u"
  install -m 0644 -o "$APP_USER" -g "$APP_USER" "$SRC_DIR/config/$u" "$USER_UNIT_DIR/$u"
done
loginctl enable-linger "$APP_USER" || true

run_user_systemctl() {
  sudo -u "$APP_USER" XDG_RUNTIME_DIR="/run/user/$APP_UID" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$APP_UID/bus" systemctl --user "$@"
}
if [[ -d "/run/user/$APP_UID" ]]; then
  run_user_systemctl daemon-reload
  run_user_systemctl unmask mors100-hmi.service 2>/dev/null || true
  run_user_systemctl enable mors100-hmi.service
  if [[ -e "$APP_ROOT/current/mors100_hmi" ]]; then
    run_user_systemctl restart mors100-hmi.service || warn "서비스 시작 실패 — 'mors100-status' 로 확인"
  fi
else
  warn "사용자 세션이 아직 없어 서비스 활성화를 건너뜁니다. 재부팅 후 자동 로그인되면 활성화됩니다."
  install -d -o "$APP_USER" -g "$APP_USER" "$USER_UNIT_DIR/default.target.wants"
  ln -sfn "$USER_UNIT_DIR/mors100-hmi.service" "$USER_UNIT_DIR/default.target.wants/mors100-hmi.service"
  chown -h "$APP_USER":"$APP_USER" "$USER_UNIT_DIR/default.target.wants/mors100-hmi.service"
fi

# ── 7. 자동 시작 보호 (root) ────────────────────────────────────────────────
log "자동 시작 보호 등록: mors100-guard.service (부팅마다 유닛 파일 점검 · 복구)"
install -m 0644 -o root -g root "$SRC_DIR/config/mors100-guard.service" /etc/systemd/system/mors100-guard.service
systemctl daemon-reload
systemctl enable mors100-guard.service >/dev/null 2>&1 || warn "mors100-guard 활성화 실패"
"$APP_ROOT/bin/mors100-guard" || true

# ── 8. 시각 도우미 (root) ───────────────────────────────────────────────────
log "시각 도우미 설치: /usr/local/sbin/mors100-timesync (앱 설정 → 시스템 → 시간 · RTC)"
install -m 0755 -o root -g root "$SRC_DIR/scripts/mors100-timesync.sh" /usr/local/sbin/mors100-timesync
printf '%s ALL=(root) NOPASSWD: /usr/local/sbin/mors100-timesync\n' "$APP_USER" > /etc/sudoers.d/mors100-timesync
chmod 0440 /etc/sudoers.d/mors100-timesync
visudo -cf /etc/sudoers.d/mors100-timesync >/dev/null || { rm -f /etc/sudoers.d/mors100-timesync; warn "sudoers 검증 실패 — 시간 설정 기능 비활성"; }

# ── 9. Wi-Fi 권한 (polkit) ──────────────────────────────────────────────────
WIFI_RULE=/etc/polkit-1/rules.d/45-mors100-wifi.rules
log "Wi-Fi 권한 설치: $WIFI_RULE (앱 설정 → Wi-Fi)"
if [[ -d /etc/polkit-1/rules.d ]]; then
  cat > "$WIFI_RULE" <<EOF_RULE
// MORS-100 HMI: 앱 사용자가 화면에서 Wi-Fi 를 찾고 바꾸고 지울 수 있게 (install.sh 가 만듦)
polkit.addRule(function(action, subject) {
  var allowed = [
    "org.freedesktop.NetworkManager.network-control",
    "org.freedesktop.NetworkManager.wifi.scan",
    "org.freedesktop.NetworkManager.enable-disable-wifi",
    "org.freedesktop.NetworkManager.settings.modify.system"
  ];
  if (subject.user === "$APP_USER" && allowed.indexOf(action.id) >= 0) return polkit.Result.YES;
});
EOF_RULE
  chown root:root "$WIFI_RULE"
  chmod 0644 "$WIFI_RULE"
else
  warn "polkit 규칙 폴더가 없습니다 — 앱에서 Wi-Fi 설정이 「권한 없음」이 될 수 있습니다"
fi

sync   # 전원 급차단 대비

echo
log "설치 완료."
echo "  앱 경로      : $APP_ROOT/current  ->  $(readlink -f "$APP_ROOT/current" 2>/dev/null || echo '(릴리스 없음)')"
echo "  현장 설정    : $CONF_DIR/site.json   (통신 포트 · 장치 · 제어 인자 · 관리자 PIN · iot · update — 앱 설정 화면에서 바꿈)"
echo "  데이터       : $DATA_DIR   (업데이트 기록 — 업데이트 · 롤백해도 유지)"
echo "  로그         : journalctl --user -u mors100-hmi -f   (사용자 $APP_USER 로)"
echo "  상태         : mors100-status"
echo "  업데이트     : mors100-fetch-release --activate   /  롤백: mors100-rollback"
echo "  관제 서버    : 앱이 iot.ionteclab.com 에 연결되면 대시보드에서 장비를 승인하세요"
echo
echo "  재부팅하면 자동 로그인 후 앱이 전체화면으로 시작됩니다:  sudo reboot"
