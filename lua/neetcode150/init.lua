local M = {}

local function bootstrap_lc()
    local lazy_ok, lazy = pcall(require, "lazy")
    if lazy_ok then
        lazy.load({ plugins = { "leetcode.nvim" } })
    end

    local cfg_ok, config = pcall(require, "leetcode.config")
    if not cfg_ok then
        vim.notify("neetcode150: leetcode.nvim is not installed", vim.log.levels.ERROR)
        return false
    end

    if vim.tbl_isempty(config.storage) then
        pcall(config.setup)
        pcall(function() require("leetcode.theme").setup() end)
        pcall(function() require("leetcode.command").setup() end)
    end

    -- after submit/run, leetcode tries to call methods on _Lc_state.menu
    -- (draw, remount, set_page, etc.) to refresh the dashboard.
    -- use a metatable so any method call becomes a no-op instead of crashing.
    if _Lc_state and not _Lc_state.menu then
        _Lc_state.menu = setmetatable({}, {
            __index = function(_, _)
                return function() end
            end,
        })
    end

    return true
end

local function build_items()
    local config = require("leetcode.config")
    local ok, problemlist = pcall(require, "leetcode.cache.problemlist")
    if not ok then return nil, 0 end

    local problems = problemlist.get()
    if not problems or #problems == 0 then return nil, 0 end

    local index = {}
    for _, p in ipairs(problems) do
        index[p.title_slug] = p
    end

    local data = require("neetcode150.problems")
    local items = {}
    local solved = 0

    for _, topic in ipairs(data.order) do
        for _, slug in ipairs(data.list[topic]) do
            local problem = index[slug] or {
                title_slug = slug,
                title = slug:gsub("-", " "):gsub("^%l", string.upper),
                status = "todo",
                difficulty = "Unknown",
                frontend_id = "?",
                ac_rate = 0,
                paid_only = false,
            }
            if problem.status == "ac" then solved = solved + 1 end
            table.insert(items, { problem = problem, topic = topic })
        end
    end

    return items, solved
end

function M.open()
    if not bootstrap_lc() then return end

    local config = require("leetcode.config")

    -- already authenticated — open picker immediately
    if config.auth.is_signed_in then
        local items, solved = build_items()
        if items then
            require("neetcode150.picker").open(items, solved, 150)
        end
        return
    end

    local cookie = require("leetcode.cache.cookie").get()
    if not cookie then
        vim.notify("neetcode150: not logged in — run :Leet to sign in first", vim.log.levels.WARN)
        return
    end

    -- async auth with loading notification
    vim.notify("NeetCode 150: authenticating...", vim.log.levels.INFO)

    require("leetcode.api.auth").user(function(auth, err)
        vim.schedule(function()
            if err or not auth then
                vim.notify(
                    "neetcode150: auth failed — " .. (err and err.msg or "unknown"),
                    vim.log.levels.ERROR
                )
                return
            end

            local items, solved = build_items()
            if items then
                require("neetcode150.picker").open(items, solved, 150)
            end
        end)
    end)
end

function M.setup(_)
end

return M
