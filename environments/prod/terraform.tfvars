operator_user_id = 94703619 # sergioaten

# The admins team. Cloudflare Access, Argo CD, Grafana and Vault check it.
admins = {
  sergioaten = "maintainer"
  Termibg22  = "member"
}

# Topics: 0xc0 on every repo, app on every application, plus one per tool
# the repo actually contains.
repositories = {
  ".github" = {
    description            = "Organization Terraform, reusable workflows and org-wide templates"
    topics                 = ["0xc0", "opentofu", "github-actions"]
    production_environment = true
    required_checks        = ["issue / check", "plan / tofu", "semgrep / scan"]
  }
  "workspace" = {
    description = "Umbrella workspace: cross-repo rules, design and bootstrap"
    topics      = ["0xc0", "claude-code", "mise"]
  }
  "agent-config" = {
    description     = "Claude Code marketplace and the 0xc0 plugin"
    topics          = ["0xc0", "claude-code"]
    required_checks = ["issue / check", "semgrep / scan"]
  }
  "infrastructure" = {
    description            = "Packer, OpenTofu and Ansible for the Proxmox node"
    topics                 = ["0xc0", "proxmox", "opentofu", "packer", "ansible"]
    production_environment = true
    required_checks        = ["issue / check", "plan / tofu", "semgrep / scan"]
  }
  "gitops" = {
    description = "ArgoCD manifests for the cluster"
    topics      = ["argocd", "0xc0"]
    # validate.yml runs both of its jobs on every PR, with no paths filter.
    required_checks = ["issue / check", "validate / validate", "pin / check", "semgrep / scan"]
    # Staging's promotion PRs merge themselves, once these pass; prod's never do.
    allow_auto_merge = true
    merge_queue      = true
  }
  "vault" = {
    description            = "OpenTofu configuration of the cluster's Vault"
    topics                 = ["0xc0", "opentofu", "vault"]
    auto_init              = true
    production_environment = true
    required_checks        = ["issue / check", "plan / tofu", "semgrep / scan"]
  }
  "offby1.cc" = {
    description     = "Landing page for offby1.cc"
    topics          = ["0xc0", "app", "nextjs"]
    auto_init       = true
    required_checks = ["issue / check", "check / check", "image / image", "semgrep / scan"]
  }
  "artistlabco.com" = {
    description = "Website for artistlabco.com"
    topics      = ["0xc0", "app"]
    visibility  = "private"
    auto_init   = true
  }
  "packages" = {
    description = "Shared npm packages, @0xc0-labs/<name>, that every app pins"
    topics      = ["0xc0", "npm", "typescript"]
    visibility  = "private"
    auto_init   = true
  }
  "matchmark" = {
    description = "Matchmark: a platform to build and run applications made of AI agents"
    topics      = ["0xc0", "app"]
    visibility  = "private"
    auto_init   = true
  }
  "matchmark-config" = {
    description = "Matchmark's definitions for the org's own workspace: applications, agents and workflows"
    topics      = ["0xc0"]
    visibility  = "private"
    auto_init   = true
  }
  "matchmark-playground" = {
    description = "A playground for Matchmark's factory: the repo its agents open pull requests in"
    topics      = ["0xc0"]
    visibility  = "private"
    auto_init   = true
  }
  "cauce" = {
    description = "Cauce: a proof of concept"
    topics      = ["0xc0", "app"]
    visibility  = "private"
    auto_init   = true
  }
  "matchmark-agentic-platform" = {
    description = "Matchmark Agentic Platform: shared AI agents for a team"
    topics      = ["0xc0", "app"]
    visibility  = "private"
    auto_init   = true
  }
}

# The repos whose CI needs the network, and the applications' jobs that run
# here: their rc and release, which log in to Vault. Every other job, an
# application's or packages', runs on GitHub's runners (README); packages,
# and the workflows those jobs call, stay listed as the fallback should
# GitHub's free minutes run out (workspace#138). The private repos' jobs that
# build nothing (the issue check, the spec check, semgrep, the coverage comment) run here too,
# to save those minutes; the Next.js builds stay on GitHub's runners for now.
runner_group = {
  name         = "0xc0"
  repositories = [".github", "infrastructure", "vault", "artistlabco.com", "packages", "offby1.cc", "matchmark", "matchmark-config", "matchmark-playground", "cauce", "matchmark-agentic-platform"]
  workflows = [
    "0xc0-labs/.github/.github/workflows/ansible.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/packer.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/tofu-plan.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/tofu-apply.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/node-check.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/python-check.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/rust-check.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/pieces-check.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/container-image.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/release-candidate.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/release.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/package-release.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/pr-issue.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/spec-first.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/semgrep.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/coverage-comment.yml@refs/heads/main",
    "0xc0-labs/.github/.github/workflows/advisory-check.yml@refs/heads/main",
  ]
}

# The runner of vm-ci-02 that has rootless Podman (infrastructure#377). One repo
# alone: the images a job leaves there are what the next one runs.
podman_runner_group = {
  name         = "0xc0-podman"
  repositories = ["matchmark-agentic-platform"]
  workflows    = ["0xc0-labs/.github/.github/workflows/podman-check.yml@refs/heads/main"]
}
