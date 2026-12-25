module "admins_team" {
  source = "../../modules/team"

  name        = "admins"
  description = "Operate the estate: full access, by GitHub sign-in"
  members     = var.admins
}

module "repositories" {
  source   = "../../modules/repository"
  for_each = var.repositories

  name                = each.key
  description         = each.value.description
  topics              = each.value.topics
  visibility          = each.value.visibility
  auto_init           = each.value.auto_init
  allow_auto_merge    = each.value.allow_auto_merge
  merge_queue         = each.value.merge_queue
  ruleset_enforcement = var.bootstrap || each.value.bootstrap ? "disabled" : "active"

  required_status_checks = each.value.required_checks

  production_environment_reviewers      = each.value.production_environment ? [var.operator_user_id] : []
  production_environment_reviewer_teams = each.value.production_environment ? [module.admins_team.id] : []
}

module "runner_group" {
  source = "../../modules/runner-group"

  name           = var.runner_group.name
  repository_ids = [for repo in var.runner_group.repositories : module.repositories[repo].repo_id]
  workflows      = var.runner_group.workflows
}

module "podman_runner_group" {
  source = "../../modules/runner-group"

  name           = var.podman_runner_group.name
  repository_ids = [for repo in var.podman_runner_group.repositories : module.repositories[repo].repo_id]
  workflows      = var.podman_runner_group.workflows
}

moved {
  from = module.repositories["claude-config"]
  to   = module.repositories["agent-config"]
}
