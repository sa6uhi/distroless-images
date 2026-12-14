# Makefile for distroless-images
#
# Variables:
#   REGISTRY       Container registry/namespace prefix (default: local/distroless)
#   TAG_PREFIX     Optional tag prefix, e.g. "dev-" or "v1-" (default: empty)
#   PLATFORMS      Target platforms for buildx, e.g. "linux/amd64,linux/arm64"
#                  (default: empty -> local native `docker build`)
#   PUSH           Set to 1 to push multi-arch images when PLATFORMS is set (default: 0)
#   JLINK_MODULES  Modules passed to jlink for Java images (default: ALL-MODULE-PATH)

SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

REGISTRY      ?= local/distroless
TAG_PREFIX    ?=
PLATFORMS     ?=
PUSH          ?= 0
JLINK_MODULES ?= ALL-MODULE-PATH

VERSIONS_FILE := versions.json

# Resolve pinned image references (image or image@digest) from versions.json
DEBIAN_IMAGE := $(shell jq -r 'if (.debian.digest // "") != "" then "\(.debian.image)@\(.debian.digest)" else .debian.image end' $(VERSIONS_FILE) 2>/dev/null || echo "debian:trixie-slim")
JAVA_17_JDK  := $(shell jq -r 'if (.java["17"].jdk_digest // "") != "" then "\(.java["17"].jdk_image)@\(.java["17"].jdk_digest)" else .java["17"].jdk_image end' $(VERSIONS_FILE) 2>/dev/null || echo "eclipse-temurin:17-jdk")
JAVA_21_JDK  := $(shell jq -r 'if (.java["21"].jdk_digest // "") != "" then "\(.java["21"].jdk_image)@\(.java["21"].jdk_digest)" else .java["21"].jdk_image end' $(VERSIONS_FILE) 2>/dev/null || echo "eclipse-temurin:21-jdk")
JAVA_25_JDK  := $(shell jq -r 'if (.java["25"].jdk_digest // "") != "" then "\(.java["25"].jdk_image)@\(.java["25"].jdk_digest)" else .java["25"].jdk_image end' $(VERSIONS_FILE) 2>/dev/null || echo "eclipse-temurin:25-jdk")

IMAGE_STATIC  := $(REGISTRY)/static:$(TAG_PREFIX)latest
IMAGE_CC      := $(REGISTRY)/cc:$(TAG_PREFIX)latest
IMAGE_JAVA_17 := $(REGISTRY)/java:$(TAG_PREFIX)17
IMAGE_JAVA_21 := $(REGISTRY)/java:$(TAG_PREFIX)21
IMAGE_JAVA_25 := $(REGISTRY)/java:$(TAG_PREFIX)25

# Select docker build vs docker buildx build based on PLATFORMS
ifeq ($(strip $(PLATFORMS)),)
  DOCKER_BUILD := docker build
else
  ifeq ($(PUSH),1)
    DOCKER_BUILD := docker buildx build --platform $(PLATFORMS) --push
  else ifeq ($(findstring ,,$(PLATFORMS)),)
    DOCKER_BUILD := docker buildx build --platform $(PLATFORMS) --load
  else
    DOCKER_BUILD := docker buildx build --platform $(PLATFORMS)
  endif
endif

.PHONY: help build-static build-cc build-java-17 build-java-21 build-java-25 build-all test update-versions clean

help: ## Show available targets and configuration
	@echo "distroless-images build targets:"
	@grep -E '^[a-zA-Z0-9_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-18s %s\n", $$1, $$2}'
	@echo ""
	@echo "Variables:"
	@echo "  REGISTRY=$(REGISTRY)"
	@echo "  TAG_PREFIX=$(TAG_PREFIX)"
	@echo "  PLATFORMS=$(PLATFORMS)"
	@echo "  PUSH=$(PUSH)"
	@echo "  JLINK_MODULES=$(JLINK_MODULES)"
	@echo ""
	@echo "Resolved base images ($(VERSIONS_FILE)):"
	@echo "  DEBIAN_IMAGE=$(DEBIAN_IMAGE)"
	@echo "  JAVA_17_JDK=$(JAVA_17_JDK)"
	@echo "  JAVA_21_JDK=$(JAVA_21_JDK)"
	@echo "  JAVA_25_JDK=$(JAVA_25_JDK)"

build-static: ## Build distroless static base image
	$(DOCKER_BUILD) \
		-f images/base/static/Dockerfile \
		--build-arg DEBIAN_IMAGE="$(DEBIAN_IMAGE)" \
		-t "$(IMAGE_STATIC)" \
		.

build-cc: ## Build distroless cc (C/C++ glibc) base image
	$(DOCKER_BUILD) \
		-f images/base/cc/Dockerfile \
		--build-arg DEBIAN_IMAGE="$(DEBIAN_IMAGE)" \
		-t "$(IMAGE_CC)" \
		.

build-java-17: ## Build distroless Java 17 runtime image
	$(DOCKER_BUILD) \
		-f images/java/Dockerfile \
		--build-arg DEBIAN_IMAGE="$(DEBIAN_IMAGE)" \
		--build-arg JDK_IMAGE="$(JAVA_17_JDK)" \
		--build-arg JAVA_VERSION=17 \
		--build-arg JLINK_MODULES="$(JLINK_MODULES)" \
		-t "$(IMAGE_JAVA_17)" \
		.

build-java-21: ## Build distroless Java 21 runtime image
	$(DOCKER_BUILD) \
		-f images/java/Dockerfile \
		--build-arg DEBIAN_IMAGE="$(DEBIAN_IMAGE)" \
		--build-arg JDK_IMAGE="$(JAVA_21_JDK)" \
		--build-arg JAVA_VERSION=21 \
		--build-arg JLINK_MODULES="$(JLINK_MODULES)" \
		-t "$(IMAGE_JAVA_21)" \
		.

build-java-25: ## Build distroless Java 25 LTS runtime image
	$(DOCKER_BUILD) \
		-f images/java/Dockerfile \
		--build-arg DEBIAN_IMAGE="$(DEBIAN_IMAGE)" \
		--build-arg JDK_IMAGE="$(JAVA_25_JDK)" \
		--build-arg JAVA_VERSION=25 \
		--build-arg JLINK_MODULES="$(JLINK_MODULES)" \
		-t "$(IMAGE_JAVA_25)" \
		.

build-all: build-static build-cc build-java-17 build-java-21 build-java-25 ## Build all distroless images

test: ## Run smoke and security invariant tests against built images
	@if [ -x tests/smoke-test.sh ]; then \
		REGISTRY="$(REGISTRY)" TAG_PREFIX="$(TAG_PREFIX)" ./tests/smoke-test.sh; \
	elif [ -x scripts/smoke-test.sh ]; then \
		REGISTRY="$(REGISTRY)" TAG_PREFIX="$(TAG_PREFIX)" ./scripts/smoke-test.sh; \
	else \
		set -euo pipefail; \
		echo "==> Verifying non-root user (65532:65532) on all images"; \
		for img in "$(IMAGE_STATIC)" "$(IMAGE_CC)" "$(IMAGE_JAVA_17)" "$(IMAGE_JAVA_21)" "$(IMAGE_JAVA_25)"; do \
			user="$$(docker inspect --format '{{.Config.User}}' "$$img")"; \
			if [ "$$user" != "65532:65532" ]; then \
				echo "FAIL: $$img expected User=65532:65532, got '$$user'" >&2; \
				exit 1; \
			fi; \
			echo "  OK: $$img (User=$$user)"; \
		done; \
		echo "==> Verifying Java runtime execution"; \
		docker run --rm "$(IMAGE_JAVA_17)" -version; \
		docker run --rm "$(IMAGE_JAVA_21)" -version; \
		docker run --rm "$(IMAGE_JAVA_25)" -version; \
	fi

update-versions: ## Refresh upstream image digests in versions.json
	@if [ -x scripts/update-versions.sh ]; then \
		./scripts/update-versions.sh; \
	else \
		set -euo pipefail; \
		resolve_digest() { \
			local ref="$$1"; \
			docker buildx imagetools inspect "$$ref" --format '{{json .Manifest.Digest}}' | tr -d '"'; \
		}; \
		deb_img="$$(jq -r '.debian.image' $(VERSIONS_FILE))"; \
		j17_img="$$(jq -r '.java["17"].jdk_image' $(VERSIONS_FILE))"; \
		j21_img="$$(jq -r '.java["21"].jdk_image' $(VERSIONS_FILE))"; \
		j25_img="$$(jq -r '.java["25"].jdk_image' $(VERSIONS_FILE))"; \
		deb_dig="$$(resolve_digest "$$deb_img")"; \
		j17_dig="$$(resolve_digest "$$j17_img")"; \
		j21_dig="$$(resolve_digest "$$j21_img")"; \
		j25_dig="$$(resolve_digest "$$j25_img")"; \
		tmp="$$(mktemp)"; \
		jq \
			--arg deb "$$deb_dig" \
			--arg j17 "$$j17_dig" \
			--arg j21 "$$j21_dig" \
			--arg j25 "$$j25_dig" \
			'.debian.digest = $$deb | .java["17"].jdk_digest = $$j17 | .java["21"].jdk_digest = $$j21 | .java["25"].jdk_digest = $$j25' \
			$(VERSIONS_FILE) > "$$tmp"; \
		mv "$$tmp" $(VERSIONS_FILE); \
		echo "Updated $(VERSIONS_FILE):"; \
		cat $(VERSIONS_FILE); \
	fi

clean: ## Remove locally built images
	docker rmi -f "$(IMAGE_STATIC)" "$(IMAGE_CC)" "$(IMAGE_JAVA_17)" "$(IMAGE_JAVA_21)" "$(IMAGE_JAVA_25)" 2>/dev/null || true
