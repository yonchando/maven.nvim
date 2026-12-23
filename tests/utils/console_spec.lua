local MiniTest = require('mini.test')
local Console = require('maven.utils.console')
local eq = MiniTest.expect.equality

local T = MiniTest.new_set()

T['highlights a passing test summary'] = function()
    eq(Console.line_highlights('[INFO] Tests run: 3, Failures: 0, Errors: 0, Skipped: 0'), {
        { hl = 'DiagnosticInfo', col_start = 1, col_end = 5 },
        { hl = '@markup.strong', col_start = 7, col_end = 19 },
        { hl = 'DiagnosticOk', col_start = 21, col_end = 43 },
    })
end

T['highlights a failing test summary'] = function()
    local line = '[ERROR] Tests run: 2, Failures: 1, Errors: 0, Skipped: 1, '
        .. 'Time elapsed: 0.1 s <<< FAILURE! -- in com.foo.BarTest'
    eq(Console.line_highlights(line), {
        { hl = 'DiagnosticError', col_start = 1, col_end = 6 },
        { hl = '@markup.strong', col_start = 8, col_end = 20 },
        { hl = 'DiagnosticError', col_start = 22, col_end = 33 },
        { hl = 'DiagnosticWarn', col_start = 46, col_end = 56 },
        { hl = 'DiagnosticError', col_start = 78, col_end = 90 },
    })
end

T['highlights the running test class'] = function()
    eq(Console.line_highlights('[INFO] Running com.foo.BarTest'), {
        { hl = 'DiagnosticInfo', col_start = 1, col_end = 5 },
        { hl = 'DiagnosticInfo', col_start = 7, col_end = 30 },
    })
end

T['keeps build result highlights'] = function()
    eq(Console.line_highlights('[INFO] BUILD SUCCESS'), {
        { hl = 'DiagnosticInfo', col_start = 1, col_end = 5 },
        { hl = 'DiagnosticOk', col_start = 7, col_end = 20 },
    })
end

---Print lines, wait for the test to change the layout, then print more lines
local function run_slow_command()
    local state
    Console.execute_command(
        'sh',
        { '-c', 'echo one; echo two; sleep 0.5; echo three; echo four' },
        true,
        function(value)
            state = value
        end
    )
    local console_win = vim.api.nvim_get_current_win()
    local console_buf = vim.api.nvim_get_current_buf()
    local function has_line(line)
        return vim.tbl_contains(vim.api.nvim_buf_get_lines(console_buf, 0, -1, false), line)
    end
    local function wait_for(line)
        eq(
            vim.wait(5000, function()
                return has_line(line)
            end, 10),
            true
        )
    end
    wait_for('two')
    eq(has_line('three'), false)
    return {
        win = console_win,
        buf = console_buf,
        wait_end = function()
            wait_for('four')
            eq(
                vim.wait(5000, function()
                    return state == 'SUCCEED' and not vim.bo[console_buf].modifiable
                end, 10),
                true
            )
        end,
    }
end

local function create_scratch_buf()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h' })
    return buf
end

T['follow output'] = MiniTest.new_set({
    hooks = {
        post_case = function()
            vim.cmd('silent! only')
            vim.cmd('enew')
            -- the console buffer is shared: drop it so a case never sees the previous output
            local console_buf = vim.fn.bufnr('maven://MavenConsole')
            if console_buf ~= -1 then
                vim.api.nvim_buf_delete(console_buf, { force = true })
            end
        end,
    },
})

T['follow output']['keeps the cursor of another buffer shown in the console window'] = function()
    local console = run_slow_command()
    local buf = create_scratch_buf()
    vim.api.nvim_win_set_buf(console.win, buf)
    vim.api.nvim_win_set_cursor(console.win, { 2, 0 })
    console.wait_end()
    eq(vim.api.nvim_win_get_buf(console.win), buf)
    eq(vim.api.nvim_win_get_cursor(console.win), { 2, 0 })
    vim.api.nvim_buf_delete(buf, { force = true })
end

T['follow output']['scrolls the console without moving the focused window'] = function()
    local console = run_slow_command()
    local buf = create_scratch_buf()
    vim.cmd('split')
    local win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(win, buf)
    vim.api.nvim_win_set_cursor(win, { 2, 0 })
    local before = vim.api.nvim_win_get_cursor(console.win)[1]
    console.wait_end()
    eq(vim.api.nvim_get_current_win(), win)
    eq(vim.api.nvim_win_get_cursor(win), { 2, 0 })
    eq(vim.api.nvim_win_get_cursor(console.win)[1] > before, true)
    vim.api.nvim_buf_delete(buf, { force = true })
end

return T
