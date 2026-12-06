# Team Namespace Onboarding

## Run locally

Prerequisites are Bash, Docker, k3d, and kubectl. From the repository root:

```bash
k3d cluster create team-namespace-onboarding --image rancher/k3s:v1.34.3-k3s1 --kubeconfig-update-default=false --kubeconfig-switch-context=false
export KUBECONFIG="$(k3d kubeconfig write team-namespace-onboarding)"
./onboard-team --context k3d-team-namespace-onboarding payments
./tests/smoke.sh k3d-team-namespace-onboarding
```

Onboarding prompts for namespace CPU and memory request and limit budgets, maximum pods and Services, and default CPU and memory requests and limits per container. Enter CPU in millicores (1000 is 1 CPU) and memory in MiB (1024 is 1 GiB). Rerun with the same answers for an unchanged result. In a terminal, an invalid value re-prompts only for that field and keeps earlier answers for the current run. For automation, pipe ten newline-separated answers in prompt order. Invalid piped input exits immediately. The smoke test shows an example.

The smoke test creates and cleans up two temporary namespaces. Delete the local cluster with `k3d cluster delete team-namespace-onboarding` when you no longer need its workloads.

## Implementation and decisions

The script validates the namespace name, checks ownership if it already exists, and runs a server-side dry run before asking for resource values. It creates or updates the namespace only after validating those values. It renders plain YAML from `manifests/`, applies the namespace and guardrails, and grants team access last. Stable resource names make repeat runs idempotent. Fix a failed apply and rerun the same command to recover from partial setup.

The caller needs provisioning privileges. The team name maps to the identity-provider group `team:<name>`; the smoke test uses impersonation. The namespaced Role allows deployment and debugging, while the operator controls RBAC, quotas, and NetworkPolicies. Existing grants are additive. Keep privileged service accounts out of tenant namespaces. Pods must meet the restricted Pod Security Standard.

The quota caps CPU and memory requests and limits. Pod and Service count caps are operator inputs. NodePort and LoadBalancer quotas stay at zero as a network exposure policy. A LimitRange supplies per-container defaults. The default network policies permit same-namespace pod traffic and DNS to CoreDNS. Other namespace traffic, internet egress, and ingress-controller traffic are blocked by default. Authorized team members can use port-forward for debugging.

## Verification

Run the smoke test with the command under **Run locally**. It creates two temporary namespaces, supplies its own resource values, and cleans up afterward. It checks that invalid input is rejected, repeat onboarding makes no changes, and a team member can deploy and debug only in the team namespace. It also checks that Kubernetes fills in missing container resource settings and rejects a pod that exceeds the team quota.

The smoke test passed on k3d 5.9.0 with K3s v1.34.3+k3s1. It checked network isolation with real HTTP requests. For example, suppose a policy blocks traffic from `orders` to `payments`.

- **Server-side dry run.** Ask Kubernetes whether it would accept the policy. Kubernetes validates the rule without saving it.
- **Live HTTP test.** Apply the policy and send a request from a pod in `orders` to a server in `payments`. Then try the same server from a pod inside `payments`. If the `orders` request is blocked and the `payments` request succeeds, the policy is working for that connection.

For step-by-step commands and expected results, see [MANUAL_TESTING.txt](MANUAL_TESTING.txt).

## AI use

Codex used the Kubernetes skill to help design and write the onboarding script, manifests, smoke test, and documentation. Testing used the installed k3d runtime. The initial test expected blocked connections to time out. The live test showed that k3d could refuse them immediately, so the test now accepts either outcome and checks that the allowed requests still succeed.

## Trade-offs

With more time, verify a real team login through the identity provider first, then tune quotas and DNS or ingress exceptions for real workloads.
