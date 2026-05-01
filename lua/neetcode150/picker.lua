local M = {}

local STATUS    = { ac = "✓", notac = "✗", todo = "○" }
local STATUS_HL = { ac = "DiagnosticOk", notac = "DiagnosticError", todo = "Comment" }
local DIFF_HL   = { Easy = "DiagnosticOk", Medium = "DiagnosticWarn", Hard = "DiagnosticError" }

local function open_problem(problem)
    vim.notify("Loading: " .. (problem.title or problem.title_slug), vim.log.levels.INFO)
    vim.defer_fn(function()
        local ok, Question = pcall(require, "leetcode-ui.question")
        if not ok then
            vim.notify("neetcode150: leetcode.nvim not found or not started", vim.log.levels.ERROR)
            return
        end
        Question(problem):mount()
    end, 50)
end

-- build a flat list interleaved with topic header entries
local function build_tree(items)
    local topic_stats = {}
    for _, item in ipairs(items) do
        local t = item.topic
        if not topic_stats[t] then
            topic_stats[t] = { solved = 0, total = 0 }
        end
        topic_stats[t].total = topic_stats[t].total + 1
        if item.problem.status == "ac" then
            topic_stats[t].solved = topic_stats[t].solved + 1
        end
    end

    local tree = {}
    local current_topic = nil
    for _, item in ipairs(items) do
        if item.topic ~= current_topic then
            current_topic = item.topic
            local s = topic_stats[current_topic]
            table.insert(tree, {
                is_header = true,
                topic     = current_topic,
                solved    = s.solved,
                total     = s.total,
            })
        end
        table.insert(tree, item)
    end
    return tree
end

-- ── Snacks picker ──────────────────────────────────────────────────────────────

local function with_snacks(tree, title)
    local snacks = require("snacks.picker")

    local snack_items = vim.tbl_map(function(entry)
        if entry.is_header then
            return {
                text     = entry.topic,
                entry    = entry,
                is_header = true,
            }
        end
        local p = entry.problem
        return {
            text  = string.format("%s %s %s %s",
                STATUS[p.status] or "○",
                p.difficulty or "",
                tostring(p.frontend_id or ""),
                p.title or p.title_slug),
            entry = entry,
        }
    end, tree)

    snacks.pick({
        title   = title,
        items   = snack_items,
        preview = false,
        layout  = { preview = false },
        format  = function(item, _)
            local e = item.entry
            if e.is_header then
                local label = string.format(" ▸ %s  %d/%d", e.topic, e.solved, e.total)
                return { { label, "Title" } }
            end
            local p = e.problem
            return {
                { "  " },
                { STATUS[p.status] or "○",               STATUS_HL[p.status] or "Comment" },
                { " " },
                { string.format("%-6s", p.difficulty or "?"), DIFF_HL[p.difficulty] or "Normal" },
                { string.format(" %4s. ", tostring(p.frontend_id or "?")), "Comment" },
                { p.title or p.title_slug },
            }
        end,
        confirm = function(picker, item)
            if not item or item.is_header then return end
            picker:close()
            open_problem(item.entry.problem)
        end,
    })
end

-- ── Telescope picker ───────────────────────────────────────────────────────────

local function with_telescope(tree, title)
    local pickers     = require("telescope.pickers")
    local finders     = require("telescope.finders")
    local conf        = require("telescope.config").values
    local actions     = require("telescope.actions")
    local action_state = require("telescope.actions.state")
    local entry_display = require("telescope.pickers.entry_display")

    local displayer = entry_display.create({
        separator = " ",
        items = {
            { width = 2 },
            { width = 7 },
            { width = 6 },
            { remaining = true },
        },
    })

    local function make_display(entry)
        local e = entry.value
        if e.is_header then
            local label = string.format(" ▸ %s  %d/%d", e.topic, e.solved, e.total)
            return displayer({ { label, "Title" }, "", "", "" })
        end
        local p = e.problem
        return displayer({
            { "  " .. (STATUS[p.status] or "○"), STATUS_HL[p.status] or "Comment" },
            { p.difficulty or "?",               DIFF_HL[p.difficulty] or "Normal" },
            { tostring(p.frontend_id or "?") .. ".", "Comment" },
            p.title or p.title_slug,
        })
    end

    pickers.new({}, {
        prompt_title = title,
        previewer    = false,
        finder = finders.new_table({
            results = tree,
            entry_maker = function(e)
                local ordinal = e.is_header
                    and ("__header__ " .. e.topic)
                    or string.format("%s %s %s",
                        tostring(e.problem.frontend_id or ""),
                        e.problem.title or e.problem.title_slug,
                        e.topic)
                return {
                    value   = e,
                    display = make_display,
                    ordinal = ordinal,
                }
            end,
        }),
        sorter = conf.generic_sorter({}),
        attach_mappings = function(prompt_bufnr)
            actions.select_default:replace(function()
                local sel = action_state.get_selected_entry()
                if sel and not sel.value.is_header then
                    actions.close(prompt_bufnr)
                    open_problem(sel.value.problem)
                end
            end)
            return true
        end,
    }):find()
end

-- ── fzf-lua picker ─────────────────────────────────────────────────────────────

local function with_fzf(tree, title)
    local fzf = require("fzf-lua")
    local entries = {}
    local map = {}

    for _, e in ipairs(tree) do
        local line
        if e.is_header then
            line = string.format("▸ %s  (%d/%d)", e.topic, e.solved, e.total)
        else
            local p = e.problem
            line = string.format("  [%s] %-6s %4s. %s",
                STATUS[p.status] or "○",
                p.difficulty or "?",
                tostring(p.frontend_id or "?"),
                p.title or p.title_slug)
        end
        table.insert(entries, line)
        map[line] = e
    end

    fzf.fzf_exec(entries, {
        prompt   = title .. "> ",
        preview  = false,
        actions  = {
            ["default"] = function(selected)
                if not selected or not selected[1] then return end
                local e = map[selected[1]]
                if e and not e.is_header then
                    open_problem(e.problem)
                end
            end,
        },
    })
end

-- ── Auto-detect and dispatch ───────────────────────────────────────────────────

function M.open(items, solved, total)
    local title = string.format("NeetCode 150  %d/%d solved", solved, total)
    local tree  = build_tree(items)

    if pcall(require, "snacks.picker") then
        return with_snacks(tree, title)
    end

    if pcall(require, "telescope") then
        return with_telescope(tree, title)
    end

    if pcall(require, "fzf-lua") then
        return with_fzf(tree, title)
    end

    -- fallback: flat list via vim.ui.select (no tree support)
    local labels = {}
    for _, e in ipairs(items) do
        local p = e.problem
        table.insert(labels, string.format("[%s] %-6s %4s. %-45s [%s]",
            STATUS[p.status] or "○",
            p.difficulty or "?",
            tostring(p.frontend_id or "?"),
            p.title or p.title_slug,
            e.topic))
    end
    vim.ui.select(labels, { prompt = title }, function(_, idx)
        if idx then open_problem(items[idx].problem) end
    end)
end

return M
