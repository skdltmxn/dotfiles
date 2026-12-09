local REX_DIRECTIONS = { h = "left", j = "down", k = "up", l = "right" }

local function report_rex_failure(result)
    if result.code == 0 then
        return
    end
    local output = vim.trim(result.stderr ~= "" and result.stderr or result.stdout)
    vim.schedule(function()
        vim.notify(("rex focus failed (exit %d): %s"):format(result.code, output), vim.log.levels.ERROR)
    end)
end

local function is_unset(value)
    return value == nil or value == ""
end

-- Inside tmux or another nvim's :terminal, the pane next to this nvim is not a Rex pane.
local function is_directly_in_rex_pane()
    return not is_unset(vim.env.REX_BLOCK)
        and is_unset(vim.env.TMUX)
        and is_unset(vim.env.NVIM)
        and vim.fn.executable("rex") == 1
end

return {
    {
        "christoomey/vim-tmux-navigator",
        lazy = false,
        config = function()
            if not is_directly_in_rex_pane() then
                return
            end

            for key, direction in pairs(REX_DIRECTIONS) do
                vim.keymap.set("n", "<C-" .. key .. ">", function()
                    local is_at_edge = vim.fn.winnr(key) == vim.fn.winnr()
                    if is_at_edge then
                        vim.system({ "rex", "focus", direction }, { text = true }, report_rex_failure)
                        return
                    end

                    -- wincmd fails with E11 in the command-line window; show it without a traceback.
                    local ok, err = pcall(vim.cmd.wincmd, key)
                    if not ok then
                        vim.notify(err, vim.log.levels.ERROR)
                    end
                end, { silent = true, desc = "Focus window or Rex pane" })
            end
        end,
    }
}
