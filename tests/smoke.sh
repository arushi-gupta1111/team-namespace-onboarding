#!/usr/bin/env bash
set -euo pipefail

context=${1:?Usage: tests/smoke.sh CONTEXT}
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
kubectl=(kubectl --context "$context")
team="smoke-$$-$RANDOM"
outside="$team-outside"
identity=(--as=smoke-user --as-group="team:$team" --as-group=system:authenticated)

fail() { echo "$*" >&2; exit 1; }

expect_rejection() {
  local expected=$1 output
  shift
  if output=$("$@" 2>&1); then
    fail "Expected rejection: $*"
  fi
  [[ $output == *"$expected"* ]] || fail "Unexpected error: $output"
}

onboard() {
  printf '%s\n' 2200 4400 2304 4608 24 12 110 550 144 288 |
    "$root/onboard-team" --context "$context" "$1"
}

expect_rejection 'Team must be' "$root/onboard-team" --context nonexistent Bad_Team
printf '%s\n' 0 | expect_rejection 'must be a positive whole number' \
  "$root/onboard-team" --context "$context" "$team"
# End input at the invalid answer so a later validation would report EOF instead.
printf '%s\n' 4400 2200 |
  expect_rejection 'Namespace CPU limits (millicores) (2200) cannot be below namespace CPU requests (4400)' \
  "$root/onboard-team" --context "$context" "$team"
printf '%s\n' 2200 4400 2304 4608 24 12 2300 |
  expect_rejection 'Default container CPU request (millicores) (2300) cannot exceed namespace CPU requests (2200)' \
  "$root/onboard-team" --context "$context" "$team"
printf '%s\n' 2200 4400 2304 4608 24 12 600 550 |
  expect_rejection 'Default container CPU limit (millicores) (550) cannot be below default container CPU request (600)' \
  "$root/onboard-team" --context "$context" "$team"
created_namespace=$("${kubectl[@]}" get namespace "$team" --ignore-not-found -o name)
[[ -z $created_namespace ]] ||
  fail 'Invalid resource input created a namespace'
onboard "$team"
trap '"${kubectl[@]}" delete namespace "$team" --ignore-not-found --wait=false >/dev/null' EXIT
repeat_output=$(onboard "$team")
[[ $(awk 'END {print NR}' <<< "$repeat_output") == 8 &&
   $(awk '/ unchanged$/ {n++} END {print n+0}' <<< "$repeat_output") == 8 ]] ||
  fail "Expected all eight resources to be unchanged: $repeat_output"

quota=$("${kubectl[@]}" -n "$team" get quota team-quota -o 'jsonpath={.spec.hard}')
printf 'Namespace quota for %s: %s\n' "$team" "$quota"
for entry in '"requests.cpu":"2200m"' '"limits.cpu":"4400m"' '"requests.memory":"2304Mi"' \
  '"limits.memory":"4608Mi"' '"pods":"24"' '"services":"12"'; do
  [[ $quota == *"$entry"* ]] || fail "Missing entered quota: $entry"
done

"${kubectl[@]}" create namespace "$outside"
trap '"${kubectl[@]}" delete namespace "$team" "$outside" --ignore-not-found --wait=false >/dev/null' EXIT
expect_rejection 'is not managed' "$root/onboard-team" --context "$context" "$outside" </dev/null
expect_rejection 'Forbidden' "${kubectl[@]}" "${identity[@]}" -n "$outside" get pods
expect_rejection 'Forbidden' "${kubectl[@]}" "${identity[@]}" get nodes
expect_rejection 'Forbidden' "${kubectl[@]}" "${identity[@]}" -n "$team" get rolebindings
expect_rejection 'Forbidden' "${kubectl[@]}" "${identity[@]}" -n "$team" get networkpolicies

server() {
  cat <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $1
spec:
  selector:
    matchLabels: {app: $1}
  template:
    metadata:
      labels: {app: $1}
    spec:
      automountServiceAccountToken: false
      securityContext:
        runAsNonRoot: true
        runAsUser: 65534
        seccompProfile: {type: RuntimeDefault}
      containers:
        - name: http
          image: busybox:1.37.0
          command: [sh, -ec, "echo ready; httpd -f -p 8080 -h /etc"]
          readinessProbe:
            tcpSocket: {port: 8080}
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: [ALL]
YAML
}

server tenant | "${kubectl[@]}" "${identity[@]}" -n "$team" create -f -
server client | "${kubectl[@]}" "${identity[@]}" -n "$team" create -f -
server control | "${kubectl[@]}" -n "$outside" create -f -
"${kubectl[@]}" -n "$team" rollout status deployment/tenant --timeout=120s
"${kubectl[@]}" -n "$team" rollout status deployment/client --timeout=120s
"${kubectl[@]}" -n "$outside" rollout status deployment/control --timeout=120s
"${kubectl[@]}" "${identity[@]}" -n "$team" logs deploy/tenant | grep -qx ready

pod_value() {
  "${kubectl[@]}" -n "$1" get pods -l "app=$2" -o "jsonpath={.items[0].$3}"
}

resources=$(pod_value "$team" tenant 'spec.containers[0].resources')
printf 'Container requests and limits applied to the test pod: %s\n' "$resources"
for value in 110m 144Mi 550m 288Mi; do
  [[ $resources == *"\"$value\""* ]] || fail "Missing resource default: $value"
done

tenant_ip=$(pod_value "$team" tenant status.podIP)
control_ip=$(pod_value "$outside" control status.podIP)
probe() {
  "${kubectl[@]}" -n "$1" exec "deploy/$2" -- wget -T 3 -O /dev/null "http://$3:8080/hostname"
}
expect_blocked() {
  local output
  if output=$(probe "$@" 2>&1); then
    fail "Cross-namespace connection unexpectedly succeeded: $*"
  fi
  case $output in
    *"timed out"*|*"Connection refused"*) ;;
    *) fail "Unexpected probe error: $output" ;;
  esac
}

probe "$team" client "$tenant_ip"
probe "$outside" control "$control_ip"
expect_blocked "$outside" control "$tenant_ip"
expect_blocked "$team" client "$control_ip"
"${kubectl[@]}" "${identity[@]}" -n "$team" exec deploy/tenant -- nslookup kubernetes.default.svc.cluster.local >/dev/null

quota_pod() {
  cat <<'YAML'
apiVersion: v1
kind: Pod
metadata:
  name: over-quota
spec:
  securityContext:
    runAsNonRoot: true
    runAsUser: 65534
    seccompProfile: {type: RuntimeDefault}
  containers:
    - name: test
      image: busybox:1.37.0
      securityContext:
        allowPrivilegeEscalation: false
        capabilities:
          drop: [ALL]
      resources:
        requests: {cpu: "5", memory: 128Mi}
        limits: {cpu: "5", memory: 256Mi}
YAML
}

quota_pod | expect_rejection 'exceeded quota' "${kubectl[@]}" "${identity[@]}" -n "$team" create --dry-run=server -f -
quota_pod | sed 's/allowPrivilegeEscalation: false/privileged: true/' |
  expect_rejection 'violates PodSecurity' "${kubectl[@]}" "${identity[@]}" -n "$team" create --dry-run=server -f -
echo 'Onboarding smoke test passed.'
