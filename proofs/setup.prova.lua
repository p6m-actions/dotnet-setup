-- Proofs for scripts/dotnet-setup.sh and the steps in action.yml that run it.
--
-- Each proof runs one phase of the script in a scratch repository. PATH holds only a directory of
-- the tools the script needs, linked from the host, plus a fake `dotnet` when the proof wants
-- one, so a `dotnet` installed on the host can't leak in. The fake records every command it's
-- given, one argument per field, and answers `nuget locals` and `--version` as the proof asks.
--
-- SETUP_SCRIPT points the suite at another copy of the script.

local SCRIPT = os.getenv("SETUP_SCRIPT") or (prova.root .. "/scripts/dotnet-setup.sh")
local D = "docs/design/setup.md#"

-- FAKE_NUGET_DIR: the global-packages path to report. FAKE_VERSION: what --version prints.
-- FAKE_RESTORE_FAIL: a restore target that fails.
local FAKE = [=[#!/usr/bin/env bash
( IFS=$'\037'; printf '%s\n' "$*" ) >> "$FAKE_LOG"
case "$1" in
  nuget) echo "global-packages: ${FAKE_NUGET_DIR:-/fake/packages/}" ;;
  --version) echo "${FAKE_VERSION:-9.0.100}" ;;
  restore) [ -n "${FAKE_RESTORE_FAIL:-}" ] && [ "$2" = "$FAKE_RESTORE_FAIL" ] && { echo "restore failed" >&2; exit 1; } ;;
esac
exit 0
]=]

local TOOLS = { "bash", "env", "find", "sort", "sed", "head", "cat", "mkdir", "printf" }

local function lines(s)
  local out = {}
  for l in (s or ""):gmatch("[^\n]+") do out[#out + 1] = l end
  return out
end

local function split(s, sep)
  local out = {}
  for field in (s .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = field end
  return out
end

local function opts(covers) return { requires = { "bash" }, covers = covers } end

-- A scratch repository. opts.dotnet = false leaves dotnet off PATH.
local function world(t, o)
  o = o or {}
  local root = t:tempdir("world")
  local w = { root = root, repo = root .. "/repo", bin = root .. "/bin", log = root .. "/dotnet.log" }
  fs.mkdir(w.repo)
  fs.mkdir(w.bin)
  for _, tool in ipairs(TOOLS) do
    local path = shell.run({ "bash", "-c", "command -v " .. tool }, { check = true }).stdout:gsub("%s+$", "")
    shell.run({ "ln", "-s", path, w.bin .. "/" .. tool }, { check = true })
  end
  if o.dotnet ~= false then
    fs.write(w.bin .. "/dotnet", FAKE)
    shell.run({ "chmod", "+x", w.bin .. "/dotnet" }, { check = true })
  end
  fs.write(w.log, "")

  function w.file(path, content)
    local dir = (w.repo .. "/" .. path):match("^(.*)/[^/]+$")
    shell.run({ "mkdir", "-p", dir }, { check = true })
    fs.write(w.repo .. "/" .. path, content or "<Project />\n")
  end

  function w.run(phase, env)
    local output = root .. "/github_output"
    fs.write(output, "")
    local e = { PATH = w.bin, HOME = root .. "/home", GITHUB_OUTPUT = output, FAKE_LOG = w.log }
    for k, v in pairs(env or {}) do e[k] = v end
    local r = shell.run({ w.bin .. "/bash", SCRIPT, phase }, { cwd = w.repo, env = e, merge_stderr = true, timeout = "30s" })
    local out = {}
    for _, l in ipairs(lines(fs.read(output))) do
      local k, v = l:match("^([%w_%-]+)=(.*)$")
      if k then out[k] = v end
    end
    return { code = r.code, log = r.stdout, out = out }
  end

  function w.calls()
    local out = {}
    for _, l in ipairs(lines(fs.read(w.log))) do out[#out + 1] = table.concat(split(l, "\31"), " ") end
    return out
  end

  return w
end

-- ── the steps ────────────────────────────────────────────────────────────────────────────────

prova.test("action.yml runs the phases in order, under their conditions", opts({ D .. "steps-wired" }), function(t)
  local action = fs.read(prova.root .. "/action.yml")
  local function at(s) return action:find(s, 1, true) end
  local order = {
    at("uses: actions/setup-dotnet@"),
    at('dotnet-setup.sh" cache-dir'),
    at("uses: actions/cache@"),
    at('dotnet-setup.sh" restore'),
    at('dotnet-setup.sh" version'),
  }
  for i = 1, #order do t:expect(order[i], "step " .. i .. " present"):never():is_nil() end
  for i = 2, #order do t:expect(order[i - 1] < order[i], "step " .. i .. " in order"):is_true() end

  local function block(pos)
    local start = 1
    for i in action:gmatch("()    %- name:") do
      if i < pos then start = i end
    end
    return action:sub(start, pos)
  end
  t:expect(block(order[3])):contains("if: inputs.cache == 'true'")
  t:expect(block(order[4])):contains("if: inputs.install-dependencies == 'true'")
  t:expect(block(order[2])):contains("id: nuget-cache-dir")
  t:expect(action:sub(order[3])):contains("path: ${{ steps.nuget-cache-dir.outputs.dir }}")
  t:expect(action):contains("value: ${{ steps.nuget-cache-dir.outputs.nuget-cache-dir }}")
  t:expect(action):contains("value: ${{ steps.version-output.outputs.dotnet-version }}")
  for run in action:gmatch("run: ([^\n]+)") do
    t:expect(run):never():contains("${{")
  end
end)

-- ── the NuGet cache directory ────────────────────────────────────────────────────────────────

prova.test("the cache directory is what nuget locals reports, spaces and all", opts({ D .. "cache-dir-from-nuget" }), function(t)
  local w = world(t)
  local r = w.run("cache-dir", { FAKE_NUGET_DIR = "/home/runner/My Packages/nuget/" })
  t:expect(r.code, r.log):equals(0)
  t:expect(r.out["nuget-cache-dir"]):equals("/home/runner/My Packages/nuget/")
  t:expect(r.out.dir):equals("/home/runner/My Packages/nuget/")
  t:expect(w.calls()[1]):equals("nuget locals global-packages --list")
end)

prova.test("without dotnet, the cache directory is ~/.nuget/packages", opts({ D .. "cache-dir-fallback" }), function(t)
  local w = world(t, { dotnet = false })
  local r = w.run("cache-dir")
  t:expect(r.code, r.log):equals(0)
  t:expect(r.out["nuget-cache-dir"]):equals(w.root .. "/home/.nuget/packages")
end)

-- ── restore ──────────────────────────────────────────────────────────────────────────────────

prova.test("each solution at the root is restored by name", opts({ D .. "restore-root-solutions" }), function(t)
  local w = world(t)
  w.file("Api.sln", "")
  w.file("Workers.slnx", "")
  w.file("src/Api/Api.csproj")
  w.file("nested/Other.sln", "")
  local r = w.run("restore")
  t:expect(r.code, r.log):equals(0)
  t:expect(table.concat(w.calls(), "\n")):equals("restore ./Api.sln\nrestore ./Workers.slnx")
end)

prova.test("a .sln and .slnx with the same name restore once, as the .sln", opts({ D .. "restore-sln-slnx-pair" }), function(t)
  local w = world(t)
  w.file("App.sln", "")
  w.file("App.slnx", "")
  w.file("Tools.slnx", "")
  local r = w.run("restore")
  t:expect(r.code, r.log):equals(0)
  t:expect(table.concat(w.calls(), "\n")):equals("restore ./App.sln\nrestore ./Tools.slnx")
  t:expect(r.log):contains("Skipping ./App.slnx")
end)

prova.test("without a root solution, each project is restored, outside bin and obj", opts({ D .. "restore-projects" }), function(t)
  local w = world(t)
  w.file("src/Orders/Orders.csproj")
  w.file("src/Orders.Fs/Orders.Fs.fsproj")
  w.file("tests/Orders.Tests/Orders.Tests.csproj")
  w.file("src/Orders/obj/Generated.csproj")
  w.file("src/Orders/bin/Release/Copied.csproj")
  local r = w.run("restore")
  t:expect(r.code, r.log):equals(0)
  t:expect(table.concat(w.calls(), "\n")):equals(
    "restore ./src/Orders.Fs/Orders.Fs.fsproj\nrestore ./src/Orders/Orders.csproj\nrestore ./tests/Orders.Tests/Orders.Tests.csproj")
end)

prova.test("a repository with no solution or project restores nothing", opts({ D .. "restore-nothing" }), function(t)
  local w = world(t)
  w.file("README.md", "docs only\n")
  local r = w.run("restore")
  t:expect(r.code, r.log):equals(0)
  t:expect(#w.calls()):equals(0)
  t:expect(r.log):contains("skipping restore")
end)

prova.test("a failed restore fails the step", opts({ D .. "restore-failure-fails" }), function(t)
  local w = world(t)
  w.file("A.sln", "")
  w.file("B.sln", "")
  local r = w.run("restore", { FAKE_RESTORE_FAIL = "./A.sln" })
  t:expect(r.code):never():equals(0)
  t:expect(r.log):contains("restore failed")
end)

-- ── the version ──────────────────────────────────────────────────────────────────────────────

prova.test("the version is what dotnet --version prints", opts({ D .. "version-output" }), function(t)
  local w = world(t)
  local r = w.run("version", { FAKE_VERSION = "8.0.404" })
  t:expect(r.code, r.log):equals(0)
  t:expect(r.out["dotnet-version"]):equals("8.0.404")
end)
