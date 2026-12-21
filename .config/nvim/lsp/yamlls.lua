---@type vim.lsp.Config
return {
  cmd = { "yaml-language-server", "--stdio" },
  filetypes = { "yaml", "yaml.docker-compose", "yaml.gitlab", "yaml.helm-values" },
  root_markers = { ".git" },
  before_init = function(_, config)
    local settings = config.settings --[[@as table]]
    settings.yaml.schemas = vim.tbl_extend("force", require("schemastore").yaml.schemas(), {
      kubernetes = {
        "*.k8s.{yml,yaml}",
        "**/k8s/**/*.{yml,yaml}",
        "**/kubernetes/**/*.{yml,yaml}",
        "**/manifests/**/*.{yml,yaml}",
        "**/{pod,deployment,service,ingress,configmap,secret,statefulset,daemonset,job,cronjob,pvc,namespace}.{yml,yaml}",
      },
    })
  end,
  settings = {
    redhat = { telemetry = { enabled = false } },
    yaml = {
      keyOrdering = false,
      format = { enable = true },
      validate = true,
      schemaStore = { enable = false, url = "" },
    },
  },
}
