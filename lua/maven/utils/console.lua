local Utils = require('maven.utils')
local MavenConfig = require('maven.config')
local Queue = require('maven.utils.queue')

local M = {}

local _buf
local _win
local _buf_name = 'maven://MavenConsole'
local _queue = Queue.new()

local line_patterns = {
    { pattern = '^%[INFO%]', hl = 'DiagnosticInfo', col_start = 1, col_end = 5 },
    { pattern = '^%[WARNING%]', hl = 'DiagnosticWarn', col_start = 1, col_end = 8 },
    { pattern = '^%[ERROR%]', hl = 'DiagnosticError', col_start = 1, col_end = 6 },
    { pattern = '^%[INFO%] BUILD FAILURE', hl = 'DiagnosticError', col_start = 7, col_end = 20 },
    { pattern = '^%[INFO%] BUILD SUCCESS', hl = 'DiagnosticOk', col_start = 7, col_end = 20 },
    { pattern = '^>> Executing', hl = 'DiagnosticOk', col_start = 0, col_end = 14 },
    -- Surefire test output: highlight the matched span (`match = true`)
    { pattern = 'T E S T S', hl = 'Title', match = true },
    { pattern = 'Running [%w_.$]+', hl = 'DiagnosticInfo', match = true },
    { pattern = 'Tests run: %d+', hl = 'Title', match = true },
    { pattern = 'Failures: [1-9]%d*', hl = 'DiagnosticError', match = true },
    { pattern = 'Errors: [1-9]%d*', hl = 'DiagnosticError', match = true },
    { pattern = 'Skipped: [1-9]%d*', hl = 'DiagnosticWarn', match = true },
    { pattern = '<<< FAILURE!', hl = 'DiagnosticError', match = true },
    { pattern = '<<< ERROR!', hl = 'DiagnosticError', match = true },
    { pattern = 'Failures: 0, Errors: 0', hl = 'DiagnosticOk', match = true },
}

---Compute the highlights of a console line
---@param line string
---@return { hl: string, col_start: integer, col_end: integer }[]
M.line_highlights = function(line)
    local result = {}
    for _, item in ipairs(line_patterns) do
        if item.match then
            local init = 1
            while true do
                local s, e = string.find(line, item.pattern, init)
                if not s then
                    break
                end
                table.insert(result, { hl = item.hl, col_start = s - 1, col_end = e })
                init = e + 1
            end
        elseif string.find(line, item.pattern) then
            table.insert(
                result,
                { hl = item.hl, col_start = item.col_start, col_end = item.col_end }
            )
        end
    end
    return result
end

local function highlight_buf_line(buf, line, line_number)
    for _, item in ipairs(M.line_highlights(line)) do
        vim.api.nvim_buf_set_extmark(buf, MavenConfig.namespace, line_number, item.col_start, {
            end_col = item.col_end,
            hl_group = item.hl,
        })
    end
end

local function set_buf_modifiable(value)
    vim.api.nvim_set_option_value('modifiable', value, { buf = _buf })
    vim.api.nvim_set_option_value('readonly', not value, { buf = _buf })
end

---Append a new line to the console
---@param line string
local append_line = function(line)
    if line == nil then
        return --nothing to do
    end
    local last_line = vim.api.nvim_buf_line_count(_buf)
    vim.fn.appendbufline(_buf, last_line - 1, line)
    highlight_buf_line(_buf, line, last_line - 1)
    -- the window may have been closed or switched to another buffer while the command is running
    if _win and vim.api.nvim_win_is_valid(_win) and vim.api.nvim_win_get_buf(_win) == _buf then
        vim.api.nvim_win_set_cursor(_win, { last_line, 0 })
    end
end

---Find a window to show the console in, never the projects view nor a floating window
---@return integer
local function find_console_win()
    if Utils.is_editor_win(_win) then
        return _win
    end
    local previous_win = vim.fn.win_getid(vim.fn.winnr('#'))
    if Utils.is_editor_win(previous_win) then
        return previous_win
    end
    for _, winid in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if Utils.is_editor_win(winid) then
            return winid
        end
    end
    -- only the projects view is open: create a window, its placeholder buffer is replaced below
    local placeholder = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_option_value('bufhidden', 'wipe', { buf = placeholder })
    return Utils.open_editor_split(placeholder, true)
end

local function setup_buffer()
    _win = find_console_win()
    vim.api.nvim_set_current_win(_win)
    if _buf and vim.api.nvim_buf_is_valid(_buf) then
        if not vim.api.nvim_buf_is_loaded(_buf) then
            vim.api.nvim_buf_delete(_buf, { force = true, unload = false })
        else
            vim.api.nvim_set_current_buf(_buf)
            return --nothing to do
        end
    end
    _buf = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_buf_set_name(_buf, _buf_name)
    vim.api.nvim_set_option_value('buftype', 'nofile', { buf = _buf })
    vim.api.nvim_set_option_value('swapfile', false, { buf = _buf })
    vim.api.nvim_set_option_value('filetype', 'maven_console', { buf = _buf })
    vim.api.nvim_set_option_value('undolevels', -1, { buf = _buf })
    vim.api.nvim_set_current_buf(_buf)
    vim.api.nvim_create_autocmd({ 'BufUnload' }, {
        pattern = _buf_name,
        callback = function()
            _queue:cancel_all()
        end,
    })
end

local function line_reader(on_line)
    local buffer = ''
    return function(_, data)
        if not data then
            if buffer ~= '' then
                on_line(buffer)
            end
            return
        end
        buffer = buffer .. data
        while true do
            local nl = buffer:find('\n', 1, true)
            if not nl then
                break
            end
            local line = buffer:sub(1, nl - 1)
            buffer = buffer:sub(nl + 1)
            on_line(line)
        end
    end
end

---Show or hide the console; hiding the last window of the tab switches it to the alternate buffer
---@return boolean found false when no console has been opened yet
function M.toggle()
    if not (_buf and vim.api.nvim_buf_is_valid(_buf) and vim.api.nvim_buf_is_loaded(_buf)) then
        return false
    end
    local shown = vim.fn.win_findbuf(_buf)
    local tab_wins = vim.api.nvim_tabpage_list_wins(0)
    for _, winid in ipairs(shown) do
        if vim.tbl_contains(tab_wins, winid) then
            if #tab_wins == 1 then
                vim.api.nvim_win_call(winid, function()
                    vim.cmd('silent! buffer #')
                end)
            else
                pcall(vim.api.nvim_win_hide, winid)
            end
            return true
        end
    end
    vim.cmd('botright 15split')
    _win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(_win, _buf)
    pcall(vim.api.nvim_win_set_cursor, _win, { vim.api.nvim_buf_line_count(_buf), 0 })
    return true
end

---Execute maven command
---@param command string
---@param args string[]
---@param show_output boolean
---@param callback? fun(state: string, ...)
---@param cwd? string
function M.execute_command(command, args, show_output, callback, cwd)
    if show_output then
        setup_buffer()
    end
    local output = {}
    if _queue.active > 0 then
        if callback then
            callback(Utils.PENDING_STATE)
        end
    end

    _queue
        :enqueue(vim.list_extend({ command }, args), {
            cwd = cwd,
            text = true,
            on_start = function()
                if show_output then
                    vim.schedule(function()
                        set_buf_modifiable(true)
                        if MavenConfig.options.console.clean_before_execution then
                            vim.api.nvim_buf_set_lines(_buf, 0, -1, false, {})
                        end
                        local message = '>> Executing: '
                            .. command
                            .. ' '
                            .. table.concat(args, ' ')
                        append_line(message)
                        append_line('')
                    end)
                end
                if callback then
                    callback(Utils.STARTED_STATE)
                end
            end,
            stdout = line_reader(function(line)
                table.insert(output, line)
                if show_output then
                    vim.schedule(function()
                        append_line(line)
                    end)
                end
            end),
            stderr = line_reader(function(line)
                if show_output then
                    vim.schedule(function()
                        append_line(line)
                    end)
                end
            end),
        })
        :next(function(result)
            result.output = output
            if show_output then
                vim.schedule(function()
                    if not MavenConfig.options.console.clean_before_execution then
                        append_line('')
                    end
                    set_buf_modifiable(false)
                end)
            end
            if callback then
                callback(Utils.SUCCEED_STATE, result)
            end
        end)
        :catch(function()
            if callback then
                callback(Utils.FAILED_STATE)
            end
        end)
end

return M
