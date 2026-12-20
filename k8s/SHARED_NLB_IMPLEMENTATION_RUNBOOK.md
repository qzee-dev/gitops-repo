# Shared-NLB implementation runbook

Use this runbook only after the network and security teams approve the shared
entry-point design.

## 1. Record the design

Write these answers in the change ticket:

- Which listener or listener port selects this environment?
- Is the target a pod IP or node IP?
- Who registers and removes targets?
- Which HTTP or HTTPS health check will be used?
- Which team owns TLS certificates and private DNS?
- Which CIDRs, VPN routes, and security groups are allowed?

Do not continue until every answer has an owner.

## 2. Keep the safe default

Keep AWS-managed load balancers for the first deployment:

```hcl
ingress_service_type = "LoadBalancer"
```

Apply the environment normally. Confirm the ingress gateway is healthy before
changing the Service type.

## 3. Prepare target routing

The network team must create the shared entry point, listener, target group,
health check, and target-registration automation before Terraform is changed.

For pod targets, use `ClusterIP`.

For node targets, use `NodePort`. Node security groups and health checks must
be approved before this option is used.

## 4. Change one environment

Start with development. Set only the approved ingress setting:

```hcl
ingress_service_type = "ClusterIP"
```

For `ingress_controller = "alb"`, keep `LoadBalancer`. ALB ingress requires AWS
Load Balancer Controller and cannot use this shared-NLB Service conversion.

Do not change staging or production until development passes all checks.

## 5. Plan and review

For the dev environment:

```bash
cd k8s/dev/terraform
terraform fmt -check
terraform init -backend-config=backend.hcl
terraform plan -var-file=terraform.tfvars -out=shared-nlb.tfplan
```

Review the plan. It must remove or change only the selected ingress Service.
The shared NLB must not appear in this Terraform root.

## 6. Apply and verify

```bash
terraform apply shared-nlb.tfplan
kubectl get svc -A
kubectl get ingress -A
kubectl get gateway,httproute -A
```

Confirm:

- The ingress Service has the approved type.
- The ingress pod is ready.
- The network targets are registered.
- Target health checks pass.
- Private DNS resolves from an approved network.
- TLS validates.
- Application traffic reaches the correct environment.

## 7. Handle Argo CD

Do not disable `enable_argocd` to remove AWS Load Balancer Controller. This
deletes Argo CD.

Argo CD uses the selected internal F5 NGINX LoadBalancer ingress and DNS-01
TLS; it does not create a dedicated AWS ALB. Keep AWS Load Balancer Controller
enabled while the F5 ingress uses an AWS-managed LoadBalancer Service.

## 8. Roll back

If traffic or target health fails:

1. Change the environment back to `LoadBalancer`.
2. Run `terraform plan` and review the rollback.
3. Apply the rollback.
4. Keep the shared target group intact.
5. Investigate before trying again.

## 9. Repeat safely

After development succeeds, repeat steps 4 through 8 for staging and production
one environment at a time.
