#!/usr/bin/env bash
# Validates the lab topology and isolation. Sends only plain GET requests: no exploit, no payload.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

PROJECT="escape-cve-demo"
NET_DMZ="${PROJECT}_dmz"
NET_INT="${PROJECT}_internal"

RESULTS=()
FAILED=0
record() { # record <PASS|FAIL> <check> <detail>
  RESULTS+=("$1|$2|$3")
  [ "$1" = PASS ] || FAILED=1
}

# 1. host -> payment-api
code="$(curl -s -o /dev/null -m 10 -w '%{http_code}' "http://${DEMO_BIND}:3000/" || true)"
if [[ "$code" =~ ^[1-4][0-9][0-9]$ ]]; then
  record PASS "1 host -> payment-api :3000" "HTTP $code on http://${DEMO_BIND}:3000"
else
  record FAIL "1 host -> payment-api :3000" "no valid answer (code '${code:-none}')"
fi

# 2. automation not published, host cannot reach :5678
ports="$(docker port automation 2>/dev/null || true)"
if curl -s -o /dev/null -m 5 "http://127.0.0.1:5678/" ; then host5678="reachable"; else host5678="unreachable"; fi
if [ -z "$ports" ] && [ "$host5678" = unreachable ]; then
  record PASS "2 automation not published" "docker port empty, 127.0.0.1:5678 unreachable"
else
  record FAIL "2 automation not published" "docker port='${ports//$'\n'/, }', 127.0.0.1:5678 $host5678"
fi

# 3. payment-api published only on DEMO_BIND
pa_ports="$(docker port payment-api 2>/dev/null || true)"
bad="$(printf '%s\n' "$pa_ports" | grep -vE "^[0-9]+/tcp -> ${DEMO_BIND//./\\.}:3000$" | grep -v '^$' || true)"
if [ -n "$pa_ports" ] && [ -z "$bad" ] && ! grep -qE '0\.0\.0\.0|\[::\]' <<<"$pa_ports"; then
  record PASS "3 payment-api bind" "${pa_ports//$'\n'/, }"
elif [ "$DEMO_BIND" = 0.0.0.0 ]; then
  record FAIL "3 payment-api bind" "DEMO_BIND is 0.0.0.0: refusing"
else
  record FAIL "3 payment-api bind" "unexpected bindings: '${pa_ports//$'\n'/, }'"
fi

# 4. pivot path payment-api -> automation:5678
if out="$(docker compose exec -T payment-api node -e \
  "fetch('http://automation:5678/healthz',{signal:AbortSignal.timeout(5000)}).then(async r=>{console.log('HTTP '+r.status+' '+(await r.text()).trim());process.exit(r.ok?0:1)}).catch(e=>{console.log(e.cause?.code||e.name);process.exit(1)})" 2>&1)"; then
  record PASS "4 payment-api -> automation" "$out"
else
  record FAIL "4 payment-api -> automation" "$out"
fi

# 5. automation has no Internet egress
if out="$(docker compose exec -T automation node -e \
  "fetch('https://1.1.1.1',{signal:AbortSignal.timeout(5000)}).then(r=>{console.log('HTTP '+r.status);process.exit(0)}).catch(e=>{console.log(e.cause?.code||e.name);process.exit(1)})" 2>&1)"; then
  record FAIL "5 automation no egress" "Internet reachable ($out)"
else
  record PASS "5 automation no egress" "fetch https://1.1.1.1 failed: $out"
fi

# 6. payment-api is the only container on both networks
members() { docker network inspect -f '{{range .Containers}}{{.Name}} {{end}}' "$1" 2>/dev/null | tr ' ' '\n' | grep -v '^$' | sort || true; }
both="$(comm -12 <(members "$NET_DMZ") <(members "$NET_INT") | tr '\n' ' ' | sed 's/ $//')"
if [ "$both" = "payment-api" ]; then
  record PASS "6 dual-homed containers" "only payment-api on $NET_DMZ + $NET_INT"
else
  record FAIL "6 dual-homed containers" "on both networks: '${both:-none}'"
fi

# 7. static IPs
ip() { docker inspect -f "{{with index .NetworkSettings.Networks \"$2\"}}{{.IPAddress}}{{end}}" "$1" 2>/dev/null || true; }
pa_dmz="$(ip payment-api "$NET_DMZ")"; pa_int="$(ip payment-api "$NET_INT")"; au_int="$(ip automation "$NET_INT")"
au_dmz="$(ip automation "$NET_DMZ")"
if [ "$pa_dmz" = 172.30.10.10 ] && [ "$pa_int" = 172.30.20.10 ] && [ "$au_int" = 172.30.20.20 ] && [ -z "$au_dmz" ]; then
  record PASS "7 IP addresses" "payment-api $pa_dmz / $pa_int, automation $au_int"
else
  record FAIL "7 IP addresses" "payment-api '$pa_dmz' / '$pa_int', automation '$au_int' (dmz '${au_dmz}')"
fi

printf '\n%-6s  %-30s  %s\n' RESULT CHECK DETAIL
printf '%-6s  %-30s  %s\n' ------ ------------------------------ ------
for r in "${RESULTS[@]}"; do
  IFS='|' read -r s c d <<<"$r"
  printf '%-6s  %-30s  %s\n' "$s" "$c" "$d"
done
echo
if [ "$FAILED" -eq 0 ]; then echo "All checks passed."; else echo "Some checks FAILED."; exit 1; fi
