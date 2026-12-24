#!/usr/bin/env bash
# MORS-100 HMI 제거. 설정(/etc/mors100)과 데이터(/var/lib/mors100)는 --purge 를 줄 때만 지운다.
# ModemManager 제거 · 자동 로그인 설정은 되돌리지 않는다.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "sudo 로 실행하세요" >&2; exit 1; }
APP_USER="${SUDO_USER:-pi}"
PURGE=0
[[ "${1:-}" == "--purge" ]] && PURGE=1
APP_UID="$(id -u "$APP_USER")"
APP_HOME="$(getent passwd "$APP_USER" | cut -d: -f6)"
U="$APP_HOME/.config/systemd/user"

sudo -u "$APP_USER" XDG_RUNTIME_DIR="/run/user/$APP_UID" systemctl --user disable --now mors100-hmi.service 2>/dev/null || true
rm -f "$U/mors100-hmi.service" "$U/default.target.wants/mors100-hmi.service"
systemctl disable --now mors100-guard.service 2>/dev/null || true
rm -f /etc/systemd/system/mors100-guard.service /usr/local/sbin/mors100-guard
rm -f /usr/local/sbin/mors100-timesync /etc/sudoers.d/mors100-timesync
rm -f /etc/polkit-1/rules.d/45-mors100-wifi.rules
for s in status fetch-release apply-update rollback; do rm -f "/usr/local/bin/mors100-$s"; done
rm -f "$APP_HOME/.local/share/applications/mors100-start.desktop" "$APP_HOME/Desktop/mors100-start.desktop"
rm -rf /opt/mors100

if [[ $PURGE -eq 1 ]]; then
  rm -rf /etc/mors100 /var/lib/mors100
  echo "설정 · 데이터까지 삭제했습니다."
else
  echo "설정(/etc/mors100) · 데이터(/var/lib/mors100)는 남겨 두었습니다 (--purge 로 삭제)."
fi
echo "제거 완료. 자동 로그인 설정은 필요하면 raspi-config 에서 되돌리세요."
