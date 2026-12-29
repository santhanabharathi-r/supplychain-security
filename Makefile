SHELL := /bin/bash
.DEFAULT_GOAL := help

.PHONY: help test lab-up fixtures policies verify deploy test-policy lab-test render-prod evidence lab-down clean

help: ## Show targets
	@grep -E '^[a-zA-Z_-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  \033[1m%-13s\033[0m %s\n", $$1, $$2}'

test: ## Go tests (race detector) + vet
	cd app && go vet ./... && go test -race -count=1 ./...

lab-up: ## Create TLS registry + kind cluster + Kyverno
	./scripts/lab-up.sh

fixtures: ## Build/scan/sign/attest the 5 image variants used by the tests
	./scripts/fixtures.sh

policies: ## Render and apply the lab admission policies
	./scripts/render-policies.sh lab
	kubectl apply -f policy/rendered/lab-verify-images.yaml -f policy/lab/restrict-registries.yaml
	@echo "waiting for policies to become ready..."; sleep 20

verify: ## Verify the 'good' image from the host (same script CI uses)
	@source scripts/lib.sh && MODE=key PUB="$$PUB" IMAGE="$$REG_PUSH" DIGEST="$$(cat .lab/good.digest)" ./scripts/verify.sh

test-policy: ## Admission tests: good image admitted, 8 bad cases denied
	./scripts/test-policy.sh

deploy: ## Verify, then deploy the good image by digest and smoke test it
	./scripts/deploy.sh

lab-test: lab-up fixtures policies test-policy deploy ## Everything, from nothing, in order

render-prod: ## Render production policies: make render-prod GITHUB_REPO=owner/repo
	GITHUB_REPO="$(GITHUB_REPO)" ./scripts/render-policies.sh prod

evidence: ## Capture verification output for a release into docs/evidence/ (see script header for env vars)
	./scripts/collect-evidence.sh

lab-down: ## Delete the kind cluster and the lab registry
	./scripts/lab-down.sh

clean: ## Remove generated keys, certs, SBOMs and rendered policies
	rm -rf .lab policy/rendered
