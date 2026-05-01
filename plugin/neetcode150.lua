vim.api.nvim_create_user_command("Neetcode", function()
    require("neetcode150").open()
end, { desc = "Open NeetCode 150 problem list" })
