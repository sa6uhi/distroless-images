# Makefile for distroless-images
#
# Variables:
#   REGISTRY       Container registry/namespace prefix (default: local/distroless)
#   TAG_PREFIX     Optional tag prefix, e.g. "dev-" or "v1-" (default: empty)
#   PLATFORMS      Target platforms for buildx, e.g. "linux/amd64,linux/arm64"
#                  (default: empty -> local native `docker build`)
#   PUSH           Set to 1 to push multi-arch images when PLATFORMS is set (default: 0)
#   JLINK_MODULES  Modules passed to jlink for Java images (default: ALL-MODULE-PATH)
#   JAVA_PROFILE   Java runtime profile: minimal, extra, or full (default: minimal)

SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

REGISTRY      ?= local/distroless
TAG_PREFIX    ?=
PLATFORMS     ?=
PUSH          ?= 0
JLINK_MODULES ?= ALL-MODULE-PATH
JAVA_PROFILE  ?= minimal

ifeq ($(JAVA_PROFILE),minimal)
  JAVA_PROFILE_SUFFIX :=
else
  JAVA_PROFILE_SUFFIX := -$(JAVA_PROFILE)
endif

VERSIONS_FILE := versions.json

# Resolve pinned image references (image or image@digest) from versions.json
DEBIAN_IMAGE := $(shell jq -r 'if (.base.debian.digest // "") != "" then "\(.base.debian.image)@\(.base.debian.digest)" else .base.debian.image end' $(VERSIONS_FILE) 2>/dev/null || echo "debian:trixie-slim")
ALPINE_IMAGE := $(shell jq -r 'if (.base.alpine.digest // "") != "" then "\(.base.alpine.image)@\(.base.alpine.digest)" else .base.alpine.image end' $(VERSIONS_FILE) 2>/dev/null || echo "alpine:3.25")

JAVA_17_JDK_DEBIAN := $(shell jq -r 'if (.runtimes.java["17"].debian.digest // "") != "" then "\(.runtimes.java["17"].debian.image)@\(.runtimes.java["17"].debian.digest)" else .runtimes.java["17"].debian.image end' $(VERSIONS_FILE) 2>/dev/null || echo "eclipse-temurin:17-jdk")
JAVA_21_JDK_DEBIAN := $(shell jq -r 'if (.runtimes.java["21"].debian.digest // "") != "" then "\(.runtimes.java["21"].debian.image)@\(.runtimes.java["21"].debian.digest)" else .runtimes.java["21"].debian.image end' $(VERSIONS_FILE) 2>/dev/null || echo "eclipse-temurin:21-jdk")
JAVA_25_JDK_DEBIAN := $(shell jq -r 'if (.runtimes.java["25"].debian.digest // "") != "" then "\(.runtimes.java["25"].debian.image)@\(.runtimes.java["25"].debian.digest)" else .runtimes.java["25"].debian.image end' $(VERSIONS_FILE) 2>/dev/null || echo "eclipse-temurin:25-jdk")

JAVA_17_JDK_ALPINE := $(shell jq -r 'if (.runtimes.java["17"].alpine.digest // "") != "" then "\(.runtimes.java["17"].alpine.image)@\(.runtimes.java["17"].alpine.digest)" else .runtimes.java["17"].alpine.image end' $(VERSIONS_FILE) 2>/dev/null || echo "eclipse-temurin:17-jdk-alpine")
JAVA_21_JDK_ALPINE := $(shell jq -r 'if (.runtimes.java["21"].alpine.digest // "") != "" then "\(.runtimes.java["21"].alpine.image)@\(.runtimes.java["21"].alpine.digest)" else .runtimes.java["21"].alpine.image end' $(VERSIONS_FILE) 2>/dev/null || echo "eclipse-temurin:21-jdk-alpine")
JAVA_25_JDK_ALPINE := $(shell jq -r 'if (.runtimes.java["25"].alpine.digest // "") != "" then "\(.runtimes.java["25"].alpine.image)@\(.runtimes.java["25"].alpine.digest)" else .runtimes.java["25"].alpine.image end' $(VERSIONS_FILE) 2>/dev/null || echo "eclipse-temurin:25-jdk-alpine")

# Local image tags
IMAGE_STATIC_DEBIAN  := $(REGISTRY)/static:$(TAG_PREFIX)latest
IMAGE_CC_DEBIAN      := $(REGISTRY)/cc:$(TAG_PREFIX)latest
IMAGE_JAVA_17_DEBIAN := $(REGISTRY)/java:$(TAG_PREFIX)17$(JAVA_PROFILE_SUFFIX)
IMAGE_JAVA_21_DEBIAN := $(REGISTRY)/java:$(TAG_PREFIX)21$(JAVA_PROFILE_SUFFIX)
IMAGE_JAVA_25_DEBIAN := $(REGISTRY)/java:$(TAG_PREFIX)25$(JAVA_PROFILE_SUFFIX)

IMAGE_STATIC_ALPINE  := $(REGISTRY)/static:$(TAG_PREFIX)alpine
IMAGE_CC_ALPINE      := $(REGISTRY)/cc:$(TAG_PREFIX)alpine
IMAGE_JAVA_17_ALPINE := $(REGISTRY)/java:$(TAG_PREFIX)17$(JAVA_PROFILE_SUFFIX)-alpine
IMAGE_JAVA_21_ALPINE := $(REGISTRY)/java:$(TAG_PREFIX)21$(JAVA_PROFILE_SUFFIX)-alpine
IMAGE_JAVA_25_ALPINE := $(REGISTRY)/java:$(TAG_PREFIX)25$(JAVA_PROFILE_SUFFIX)-alpine

DEBIAN_TEST_TARGETS := \
	"$(IMAGE_STATIC_DEBIAN)" \
	"$(IMAGE_CC_DEBIAN)" \
	"$(IMAGE_JAVA_17_DEBIAN)|17|$(JAVA_PROFILE)" \
	"$(IMAGE_JAVA_21_DEBIAN)|21|$(JAVA_PROFILE)" \
	"$(IMAGE_JAVA_25_DEBIAN)|25|$(JAVA_PROFILE)"

ALPINE_TEST_TARGETS := \
	"$(IMAGE_STATIC_ALPINE)" \
	"$(IMAGE_CC_ALPINE)" \
	"$(IMAGE_JAVA_17_ALPINE)|17|$(JAVA_PROFILE)" \
	"$(IMAGE_JAVA_21_ALPINE)|21|$(JAVA_PROFILE)" \
	"$(IMAGE_JAVA_25_ALPINE)|25|$(JAVA_PROFILE)"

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

define RUN_SMOKE_TESTS
	@set -euo pipefail; \
	tested=0; \
	for entry in $(1); do \
		IFS='|' read -r ref major profile <<< "$$entry"; \
		if docker image inspect "$$ref" >/dev/null 2>&1; then \
			tested=$$((tested + 1)); \
			if [ -n "$$major" ]; then \
				./tests/smoke-test.sh "$$ref" "$$major" "$${profile:-minimal}"; \
			else \
				./tests/smoke-test.sh "$$ref"; \
			fi; \
		else \
			echo "Skipping unbuilt image: $$ref"; \
		fi; \
	done; \
	if [ "$$tested" -eq 0 ]; then \
		echo "ERROR: No locally built images found for $(2)." >&2; \
		exit 1; \
	fi
endef

.PHONY: help \
	build-static-debian build-cc-debian build-java-17-debian build-java-21-debian build-java-25-debian build-debian \
	build-static build-cc build-java-17 build-java-21 build-java-25 \
	build-static-alpine build-cc-alpine build-java-17-alpine build-java-21-alpine build-java-25-alpine build-alpine \
	build-all test-debian test-alpine test update-versions clean

help: ## Show available targets and configuration
	@echo "distroless-images build targets:"
	@grep -E '^[a-zA-Z0-9_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-24s %s\n", $$1, $$2}'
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
	@echo "  ALPINE_IMAGE=$(ALPINE_IMAGE)"
	@echo "  JAVA_17_JDK_DEBIAN=$(JAVA_17_JDK_DEBIAN)"
	@echo "  JAVA_21_JDK_DEBIAN=$(JAVA_21_JDK_DEBIAN)"
	@echo "  JAVA_25_JDK_DEBIAN=$(JAVA_25_JDK_DEBIAN)"
	@echo "  JAVA_17_JDK_ALPINE=$(JAVA_17_JDK_ALPINE)"
	@echo "  JAVA_21_JDK_ALPINE=$(JAVA_21_JDK_ALPINE)"
	@echo "  JAVA_25_JDK_ALPINE=$(JAVA_25_JDK_ALPINE)"

# -----------------------------------------------------------------------------
# Debian track
# -----------------------------------------------------------------------------
build-static-debian: ## Build distroless static base image (Debian)
	$(DOCKER_BUILD) \
		-f images/base/static/debian/Dockerfile \
		--build-arg DEBIAN_IMAGE="$(DEBIAN_IMAGE)" \
		-t "$(IMAGE_STATIC_DEBIAN)" \
		.

build-cc-debian: ## Build distroless cc (C/C++ glibc) base image (Debian)
	$(DOCKER_BUILD) \
		-f images/base/cc/debian/Dockerfile \
		--build-arg DEBIAN_IMAGE="$(DEBIAN_IMAGE)" \
		-t "$(IMAGE_CC_DEBIAN)" \
		.

build-java-17-debian: ## Build distroless Java 17 runtime image (Debian)
	$(DOCKER_BUILD) \
		-f images/java/debian/Dockerfile \
		--build-arg DEBIAN_IMAGE="$(DEBIAN_IMAGE)" \
		--build-arg JDK_IMAGE="$(JAVA_17_JDK_DEBIAN)" \
		--build-arg JAVA_VERSION=17 \
		--build-arg JAVA_PROFILE="$(JAVA_PROFILE)" \
		--build-arg JLINK_MODULES="$(JLINK_MODULES)" \
		-t "$(IMAGE_JAVA_17_DEBIAN)" \
		.

build-java-21-debian: ## Build distroless Java 21 runtime image (Debian)
	$(DOCKER_BUILD) \
		-f images/java/debian/Dockerfile \
		--build-arg DEBIAN_IMAGE="$(DEBIAN_IMAGE)" \
		--build-arg JDK_IMAGE="$(JAVA_21_JDK_DEBIAN)" \
		--build-arg JAVA_VERSION=21 \
		--build-arg JAVA_PROFILE="$(JAVA_PROFILE)" \
		--build-arg JLINK_MODULES="$(JLINK_MODULES)" \
		-t "$(IMAGE_JAVA_21_DEBIAN)" \
		.

build-java-25-debian: ## Build distroless Java 25 LTS runtime image (Debian)
	$(DOCKER_BUILD) \
		-f images/java/debian/Dockerfile \
		--build-arg DEBIAN_IMAGE="$(DEBIAN_IMAGE)" \
		--build-arg JDK_IMAGE="$(JAVA_25_JDK_DEBIAN)" \
		--build-arg JAVA_VERSION=25 \
		--build-arg JAVA_PROFILE="$(JAVA_PROFILE)" \
		--build-arg JLINK_MODULES="$(JLINK_MODULES)" \
		-t "$(IMAGE_JAVA_25_DEBIAN)" \
		.

build-debian: build-static-debian build-cc-debian build-java-17-debian build-java-21-debian build-java-25-debian ## Build all Debian distroless images

# Convenience aliases (Debian defaults)
build-static: build-static-debian ## Alias for build-static-debian
build-cc: build-cc-debian ## Alias for build-cc-debian
build-java-17: build-java-17-debian ## Alias for build-java-17-debian
build-java-21: build-java-21-debian ## Alias for build-java-21-debian
build-java-25: build-java-25-debian ## Alias for build-java-25-debian

# -----------------------------------------------------------------------------
# Alpine track
# -----------------------------------------------------------------------------
build-static-alpine: ## Build distroless static base image (Alpine)
	$(DOCKER_BUILD) \
		-f images/base/static/alpine/Dockerfile \
		--build-arg ALPINE_IMAGE="$(ALPINE_IMAGE)" \
		-t "$(IMAGE_STATIC_ALPINE)" \
		.

build-cc-alpine: ## Build distroless cc (C/C++ musl) base image (Alpine)
	$(DOCKER_BUILD) \
		-f images/base/cc/alpine/Dockerfile \
		--build-arg ALPINE_IMAGE="$(ALPINE_IMAGE)" \
		-t "$(IMAGE_CC_ALPINE)" \
		.

build-java-17-alpine: ## Build distroless Java 17 runtime image (Alpine)
	$(DOCKER_BUILD) \
		-f images/java/alpine/Dockerfile \
		--build-arg ALPINE_IMAGE="$(ALPINE_IMAGE)" \
		--build-arg JDK_IMAGE="$(JAVA_17_JDK_ALPINE)" \
		--build-arg JAVA_VERSION=17 \
		--build-arg JAVA_PROFILE="$(JAVA_PROFILE)" \
		--build-arg JLINK_MODULES="$(JLINK_MODULES)" \
		-t "$(IMAGE_JAVA_17_ALPINE)" \
		.

build-java-21-alpine: ## Build distroless Java 21 runtime image (Alpine)
	$(DOCKER_BUILD) \
		-f images/java/alpine/Dockerfile \
		--build-arg ALPINE_IMAGE="$(ALPINE_IMAGE)" \
		--build-arg JDK_IMAGE="$(JAVA_21_JDK_ALPINE)" \
		--build-arg JAVA_VERSION=21 \
		--build-arg JAVA_PROFILE="$(JAVA_PROFILE)" \
		--build-arg JLINK_MODULES="$(JLINK_MODULES)" \
		-t "$(IMAGE_JAVA_21_ALPINE)" \
		.

build-java-25-alpine: ## Build distroless Java 25 LTS runtime image (Alpine)
	$(DOCKER_BUILD) \
		-f images/java/alpine/Dockerfile \
		--build-arg ALPINE_IMAGE="$(ALPINE_IMAGE)" \
		--build-arg JDK_IMAGE="$(JAVA_25_JDK_ALPINE)" \
		--build-arg JAVA_VERSION=25 \
		--build-arg JAVA_PROFILE="$(JAVA_PROFILE)" \
		--build-arg JLINK_MODULES="$(JLINK_MODULES)" \
		-t "$(IMAGE_JAVA_25_ALPINE)" \
		.

build-alpine: build-static-alpine build-cc-alpine build-java-17-alpine build-java-21-alpine build-java-25-alpine ## Build all Alpine distroless images

build-all: build-debian build-alpine ## Build all Debian and Alpine distroless images

# -----------------------------------------------------------------------------
# Tests, version updates, cleanup
# -----------------------------------------------------------------------------
test-debian: ## Run smoke tests against locally built Debian images
	$(call RUN_SMOKE_TESTS,$(DEBIAN_TEST_TARGETS),debian)

test-alpine: ## Run smoke tests against locally built Alpine images
	$(call RUN_SMOKE_TESTS,$(ALPINE_TEST_TARGETS),alpine)

test: ## Run smoke tests against all locally built images
	$(call RUN_SMOKE_TESTS,$(DEBIAN_TEST_TARGETS) $(ALPINE_TEST_TARGETS),all tracks)

update-versions: ## Refresh upstream image digests in versions.json
	./scripts/update-versions.sh

clean: ## Remove all locally built Debian and Alpine images
	docker rmi -f \
		"$(IMAGE_STATIC_DEBIAN)" \
		"$(IMAGE_CC_DEBIAN)" \
		"$(IMAGE_JAVA_17_DEBIAN)" \
		"$(IMAGE_JAVA_21_DEBIAN)" \
		"$(IMAGE_JAVA_25_DEBIAN)" \
		"$(IMAGE_STATIC_ALPINE)" \
		"$(IMAGE_CC_ALPINE)" \
		"$(IMAGE_JAVA_17_ALPINE)" \
		"$(IMAGE_JAVA_21_ALPINE)" \
		"$(IMAGE_JAVA_25_ALPINE)" 2>/dev/null || true
