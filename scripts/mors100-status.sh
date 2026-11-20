#!/usr/bin/env bash
# 설치 · 실행 상태 요약
set -uo pipefail
APP_ROOT="${MORS_APP_ROOT:-/opt/mors100}"
CONF="${MORS_CONFIG:-/etc/mors100/site.json}"
echo "=== MORS-100 HMI 상태 ==="
echo "기기         : $(tr -d '\0' < /proc/device-tree/model 2>/dev/null || uname -m)"
echo "현재 버전    : $(readlink -f "$APP_ROOT/current" 2>/dev/null | xargs -r basename || echo '(없음)')"
echo "이전 버전    : $(cat "$APP_ROOT/previous" 2>/dev/null || echo '(없음)')"
echo "설치된 버전  : $(ls "$APP_ROOT/releases" 2>/dev/null | tr '\n' ' ')"
echo "릴리스 저장소: $(grep MORS_REPO "$APP_ROOT/repo.env" 2>/dev/null | cut -d= -f2)"
echo "설정 파일    : $( [[ -f "$CONF" ]] && echo "$CONF" || echo '(없음)')"
if [[ -f "$APP_ROOT/health/boot_ok" ]]; then
  echo "헬스 마커    : $(cat "$APP_ROOT/health/boot_ok") ($(stat -c %y "$APP_ROOT/health/boot_ok" | cut -d. -f1))"
else
  echo "헬스 마커    : 없음"
fi
[[ -f "$APP_ROOT/health/hang_restarts.log" ]] && echo "멈춤 재시작  : $(wc -l < "$APP_ROOT/health/hang_restarts.log")회 (마지막 $(tail -n 1 "$APP_ROOT/health/hang_restarts.log"))"
[[ -f "$APP_ROOT/health/rollback.log" ]] && echo "자동 롤백    : $(wc -l < "$APP_ROOT/health/rollback.log")회 (마지막 $(tail -n 1 "$APP_ROOT/health/rollback.log"))"
echo
echo "--- 서비스 ---"
UNIT="$HOME/.config/systemd/user/mors100-hmi.service"
if [[ -L "$UNIT" ]]; then unit_desc="mask 됨 ($(readlink "$UNIT"))"
elif [[ ! -e "$UNIT" ]]; then unit_desc="없음"
elif [[ ! -s "$UNIT" ]]; then unit_desc="0바이트 (비어 있음 → systemd 가 masked 로 취급)"
else unit_desc="정상"; fi
echo "유닛 파일    : $UNIT — $unit_desc"
if systemctl --user show mors100-hmi.service -p LoadState --value >/dev/null 2>&1; then
  echo "자동 시작    : $(systemctl --user is-enabled mors100-hmi.service 2>&1 | head -n 1) / 현재: $(systemctl --user is-active mors100-hmi.service 2>&1 | head -n 1)"
else
  echo "(사용자 systemd 에 연결 불가 — 앱 사용자로 로그인한 터미널에서 실행하세요)"
fi
case "$unit_desc" in 정상) ;; *) echo "→ 복구: sudo mors100-guard   (또는 cd ~/MORS-100-HMI-Public && git pull && sudo ./install.sh)";; esac
echo "보호 서비스  : $(systemctl is-enabled mors100-guard.service 2>&1 | head -n 1)"
echo
echo "--- 관제 서버 ---"
if [[ -r "$CONF" ]]; then
  # site.json — iot.enabled 가 없으면 Linux 기본 true, 서버 주소가 없으면 기본 주소
  echo "iot.enabled  : $(jq -r 'if .iot.enabled == null then "true(기본)" else .iot.enabled end' "$CONF" 2>/dev/null || echo '(JSON 읽기 실패)')"
  echo "서버 주소    : $(jq -r '.iot.server_url // "wss://iot.ionteclab.com/ws/device(기본)"' "$CONF" 2>/dev/null)"
  echo "현장 ID      : $(jq -r '.site_id // "-"' "$CONF" 2>/dev/null)"
  echo "통신 포트    : $(jq -r '[.buses | to_entries[] | "\(.key)=\(if (.value.port // "") == "" then "(미지정)" else .value.port end)"] | join(" · ")' "$CONF" 2>/dev/null)"
elif [[ -f "$CONF" ]]; then
  echo "(설정 파일을 읽을 수 없음 — 앱 사용자로 실행하세요: $CONF)"
fi
id_file="$HOME/iontec/state/identity.json"
echo "장비 ID      : $(jq -r .device_id "$id_file" 2>/dev/null || echo '(아직 없음 — 앱이 처음 연결할 때 만듦)')"
echo
echo "--- 네트워크 ---"
if command -v nmcli >/dev/null; then
  nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device 2>/dev/null | grep -E ':(wifi|ethernet):' | sed 's/^/  /'
  echo "  인터넷     : $(nmcli networking connectivity 2>/dev/null || echo '?')"
else
  ip -brief address 2>/dev/null | sed 's/^/  /'
fi
