-- Material Icon Theme inspired folder/file/extension icon map for mini.icons
local directory, extension, file = {}, {}, {}

local function group(target, names, icon)
  for _, name in ipairs(names) do
    target[name] = icon
  end
end

-- Directories
group(directory, { "app", "apps", "src", "source", "sources", "code" }, { glyph = "󰴉", hl = "MiniIconsGreen" })
group(
  directory,
  { "component", "components", "ui", "widgets", "views", "pages", "screens", "layouts", "templates", "partials" },
  { glyph = "󱋣", hl = "MiniIconsGreen" }
)
group(directory, {
  "api",
  "apis",
  "rest",
  "graphql",
  "gql",
  "routes",
  "router",
  "controllers",
  "handlers",
  "endpoints",
  "middleware",
  "middlewares",
  "server",
  "backend",
}, { glyph = "󱧺", hl = "MiniIconsOrange" })
group(
  directory,
  { "client", "frontend", "web", "public", "static", "www", "wwwroot" },
  { glyph = "󰖟", hl = "MiniIconsBlue" }
)
group(directory, { "assets", "resources", "res", "media" }, { glyph = "󰉏", hl = "MiniIconsYellow" })
group(
  directory,
  { "image", "images", "img", "imgs", "pictures", "photos", "screenshots" },
  { glyph = "", hl = "MiniIconsBlue" }
)
group(directory, { "icon", "icons", "ico", "svg", "svgs" }, { glyph = "󰉏", hl = "MiniIconsBlue" })
group(directory, { "font", "fonts" }, { glyph = "󰛖", hl = "MiniIconsRed" })
group(
  directory,
  { "style", "styles", "css", "scss", "sass", "less", "theme", "themes" },
  { glyph = "󰌜", hl = "MiniIconsCyan" }
)
group(
  directory,
  { "hook", "hooks", "store", "stores", "state", "redux", "context", "contexts", "providers", "composables" },
  { glyph = "󱧼", hl = "MiniIconsPurple" }
)
group(
  directory,
  {
    "util",
    "utils",
    "helper",
    "helpers",
    "shared",
    "common",
    "core",
    "internal",
    "pkg",
    "packages",
    "modules",
    "vendor",
  },
  { glyph = "󰲂", hl = "MiniIconsYellow" }
)
group(
  directory,
  {
    "type",
    "types",
    "typings",
    "@types",
    "model",
    "models",
    "schema",
    "schemas",
    "entities",
    "interfaces",
    "dto",
    "dtos",
  },
  { glyph = "󰉗", hl = "MiniIconsAzure" }
)
group(
  directory,
  { "service", "services", "worker", "workers", "jobs", "queues", "tasks", "cron" },
  { glyph = "󰢬", hl = "MiniIconsOrange" }
)
group(
  directory,
  { "db", "database", "databases", "sql", "migrations", "seeds", "seeders", "prisma", "drizzle" },
  { glyph = "", hl = "MiniIconsAzure" }
)
group(
  directory,
  {
    "test",
    "tests",
    "__tests__",
    "spec",
    "specs",
    "e2e",
    "cypress",
    "playwright",
    "mocks",
    "__mocks__",
    "fixtures",
    "coverage",
  },
  { glyph = "󱞊", hl = "MiniIconsBlue" }
)
group(
  directory,
  { "config", "configs", "configuration", "settings", "conf", ".config", "env", "envs" },
  { glyph = "", hl = "MiniIconsCyan" }
)
group(
  directory,
  { "build", "dist", "out", "output", "target", "bin", "release", ".cache", ".turbo", ".parcel-cache", ".vite" },
  { glyph = "󰪺", hl = "MiniIconsGrey" }
)
group(directory, { ".next", ".nuxt", ".svelte-kit", ".astro" }, { glyph = "", hl = "MiniIconsGrey" })
group(directory, { ".github" }, { glyph = "", hl = "MiniIconsGrey" })
group(directory, { ".gitlab" }, { glyph = "", hl = "MiniIconsOrange" })
group(directory, { ".vscode", ".idea" }, { glyph = "󰨞", hl = "MiniIconsBlue" })
group(directory, { ".git" }, { glyph = "", hl = "MiniIconsOrange" })
group(directory, { "docker", ".docker" }, { glyph = "󰡨", hl = "MiniIconsBlue" })
group(directory, { "k8s", "kubernetes", "helm", "charts", "kube" }, { glyph = "󱃾", hl = "MiniIconsBlue" })
group(
  directory,
  { "terraform", "infra", "infrastructure", "deploy", "deployment", "ci", "workflows", ".circleci" },
  { glyph = "󱁿", hl = "MiniIconsPurple" }
)
group(directory, { "doc", "docs", "documentation", "wiki", "guides" }, { glyph = "󱂷", hl = "MiniIconsPurple" })
group(directory, { "script", "scripts", "tools", "tooling", "hack" }, { glyph = "󱁽", hl = "MiniIconsGreen" })
group(directory, { "log", "logs" }, { glyph = "󱂵", hl = "MiniIconsGrey" })
group(directory, { "auth", "security", "certs", "keys", "secrets" }, { glyph = "󰷌", hl = "MiniIconsRed" })
group(
  directory,
  { ".venv", "venv", "__pycache__", ".pytest_cache", ".ruff_cache" },
  { glyph = "󰌠", hl = "MiniIconsGrey" }
)
group(directory, { "cmd" }, { glyph = "󰞷", hl = "MiniIconsCyan" })

-- Extensions
group(extension, { "db", "sqlite", "sqlite3" }, { glyph = "", hl = "MiniIconsAzure" })
group(extension, { "ico" }, { glyph = "", hl = "MiniIconsYellow" })
group(
  extension,
  { "spec.js", "spec.ts", "spec.jsx", "spec.tsx", "test.js", "test.ts", "test.jsx", "test.tsx" },
  { glyph = "󰂓", hl = "MiniIconsBlue" }
)
group(extension, { "d.ts" }, { glyph = "", hl = "MiniIconsAzure" })
group(extension, { "env" }, { glyph = "", hl = "MiniIconsYellow" })
group(extension, { "http", "rest" }, { glyph = "󰖟", hl = "MiniIconsRed" })
group(extension, { "graphql", "gql" }, { glyph = "", hl = "MiniIconsPurple" })
group(extension, { "prisma" }, { glyph = "", hl = "MiniIconsAzure" })
group(extension, { "proto" }, { glyph = "󰿘", hl = "MiniIconsCyan" })
group(extension, { "lock" }, { glyph = "󰌾", hl = "MiniIconsGrey" })

-- Files
group(file, { ".eslintrc.js", ".eslintrc.cjs", ".eslintrc.json" }, { glyph = "󰱺", hl = "MiniIconsYellow" })
group(
  file,
  { "eslint.config.js", "eslint.config.mjs", "eslint.config.cjs", "eslint.config.ts" },
  { glyph = "󰱺", hl = "MiniIconsPurple" }
)
group(
  file,
  { ".prettierrc", ".prettierrc.json", ".prettierrc.js", "prettier.config.js", "prettier.config.mjs" },
  { glyph = "", hl = "MiniIconsPurple" }
)
group(file, { "biome.json", "biome.jsonc" }, { glyph = "󰌪", hl = "MiniIconsBlue" })
group(file, { ".oxlintrc.json", ".oxfmtrc.json" }, { glyph = "󰌪", hl = "MiniIconsCyan" })
group(file, { ".go-version" }, { glyph = "", hl = "MiniIconsBlue" })
group(file, { ".node-version", ".nvmrc", "package.json" }, { glyph = "", hl = "MiniIconsGreen" })
group(file, { "package-lock.json" }, { glyph = "", hl = "MiniIconsGrey" })
group(file, { "pnpm-lock.yaml", "pnpm-workspace.yaml" }, { glyph = "", hl = "MiniIconsOrange" })
group(file, { ".yarnrc.yml", "yarn.lock" }, { glyph = "", hl = "MiniIconsBlue" })
group(file, { "bun.lock", "bun.lockb", "bunfig.toml" }, { glyph = "", hl = "MiniIconsGrey" })
group(file, { "cypress.config.js", "cypress.config.ts" }, { glyph = "", hl = "MiniIconsGreen" })
group(file, { "jest.config.js", "jest.config.ts", "jest.config.mjs" }, { glyph = "", hl = "MiniIconsPurple" })
group(file, { "vitest.config.js", "vitest.config.ts", "vitest.config.mjs" }, { glyph = "", hl = "MiniIconsGreen" })
group(file, { "vite.config.js", "vite.config.ts", "vite.config.mjs" }, { glyph = "󱐋", hl = "MiniIconsYellow" })
group(file, { "next.config.js", "next.config.mjs" }, { glyph = "", hl = "MiniIconsYellow" })
group(file, { "next.config.ts" }, { glyph = "", hl = "MiniIconsBlue" })
group(file, { "svelte.config.js", "svelte.config.ts" }, { glyph = "", hl = "MiniIconsOrange" })
group(file, { "postcss.config.js", "postcss.config.mjs", "postcss.config.cjs" }, { glyph = "", hl = "MiniIconsRed" })
group(
  file,
  { "tailwind.config.js", "tailwind.config.ts", "tailwind.config.mjs", "tailwind.config.cjs" },
  { glyph = "󱏿", hl = "MiniIconsCyan" }
)
group(
  file,
  { "tsconfig.json", "tsconfig.build.json", "tsconfig.app.json", "tsconfig.node.json" },
  { glyph = "", hl = "MiniIconsAzure" }
)
group(
  file,
  { "compose.yml", "compose.yaml", "docker-compose.yml", "docker-compose.yaml", ".dockerignore" },
  { glyph = "󰡨", hl = "MiniIconsBlue" }
)
group(
  file,
  { ".env", ".env.local", ".env.example", ".env.development", ".env.production", ".env.test" },
  { glyph = "", hl = "MiniIconsYellow" }
)
group(file, { "ruff.toml", ".ruff.toml" }, { glyph = "󰌠", hl = "MiniIconsPurple" })
group(file, { "composer.json", "composer.lock" }, { glyph = "", hl = "MiniIconsPurple" })
group(file, { "AGENTS.md", "CLAUDE.md" }, { glyph = "󰚩", hl = "MiniIconsPurple" })

return {
  directory = directory,
  extension = extension,
  file = file,
  filetype = {
    gotmpl = { glyph = "󰟓", hl = "MiniIconsGrey" },
  },
}
