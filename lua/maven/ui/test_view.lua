local NuiSplit = require('nui.split')
local Tree = require('nui.tree')
local Line = require('nui.line')
local highlights = require('maven.config.highlights')
local MavenConfig = require('maven.config')
local CommandBuilder = require('maven.utils.cmd_builder')
local Console = require('maven.utils.console')
local Utils = require('maven.utils')

---Line of the buffer where the tests tree starts, below the header
local tree_start_line = 3

---@class TestView
---@field private _entries TestEntry[]
---@field private _win NuiSplit
---@field private _tree NuiTree
local TestView = {}
TestView.__index = TestView

---@return TestView
function TestView.new()
    return setmetatable({ _entries = {} }, TestView)
end

---Run a test entry
---@param entry TestEntry
local function run_test(entry)
    local args = { 'test' }
    if entry.test_arg then
        table.insert(args, '-Dtest=' .. entry.test_arg)
    end
    local command = CommandBuilder.build_mvn_cmd(entry.pom_xml_path, args)
    local show_output = MavenConfig.options.console.show_command_execution
    Console.execute_command(command.cmd, command.args, show_output, function(state)
        vim.schedule(function()
            if Utils.FAILED_STATE == state then
                vim.notify('Failed test execution: ' .. entry.name, vim.log.levels.ERROR)
            end
        end)
    end)
end

---@private Run the entry under the cursor, keeping the sidebar open and focused
function TestView:_run_current()
    local node = self._tree:get_node()
    if not node or not node.entry then
        return
    end
    run_test(node.entry)
    -- the console takes the focus when it is shown, come back to the sidebar
    if self:is_visible() then
        vim.api.nvim_set_current_win(self._win.winid)
    end
end

---@private Render the header and the tests tree
function TestView:_render()
    local bufnr = self._win.bufnr
    local function set_modifiable(value)
        vim.api.nvim_set_option_value('modifiable', value, { buf = bufnr })
        vim.api.nvim_set_option_value('readonly', not value, { buf = bufnr })
    end
    set_modifiable(true)
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {})
    local header = Line()
    header:append(' ' .. MavenConfig.options.icons.tool .. ' ', highlights.SPECIAL)
    header:append('Maven Tests', highlights.TITLE)
    header:render(bufnr, MavenConfig.namespace, 1)
    vim.api.nvim_buf_set_lines(bufnr, 1, -1, false, { '' })
    local nodes = {}
    for _, entry in ipairs(self._entries) do
        table.insert(nodes, Tree.Node({ text = entry.name, entry = entry }))
    end
    self._tree:set_nodes(nodes)
    self._tree:render(tree_start_line)
    set_modifiable(false)
end

---@private Create the tests tree
function TestView:_create_tree()
    self._tree = Tree({
        ns_id = MavenConfig.namespace,
        bufnr = self._win.bufnr,
        prepare_node = function(node)
            local line = Line()
            line:append(' ')
            line:append(MavenConfig.options.icons.tool, highlights.SPECIAL)
            line:append(' ' .. node.text, highlights.INFO)
            if node.entry.description then
                line:append(' (' .. node.entry.description .. ')', highlights.COMMENT)
            end
            return line
        end,
    })
end

---@private Setup the sidebar maps
function TestView:_setup_maps()
    local map_opts = { noremap = true, nowait = true }
    self._win:map('n', '<enter>', function()
        self:_run_current()
    end, map_opts)
    self._win:map('n', { '<esc>', 'q' }, function()
        self:hide()
    end, map_opts)
    Utils.map_arrow_keys(self._win)
end

---Mount the sidebar
function TestView:mount()
    local view_options = MavenConfig.options.test_view
    self._win = NuiSplit({
        ns_id = MavenConfig.namespace,
        relative = 'editor',
        position = view_options.position,
        size = view_options.size,
        buf_options = {
            buftype = 'nofile',
            swapfile = false,
            filetype = 'maven',
            undolevels = -1,
        },
        win_options = {
            colorcolumn = '',
            signcolumn = 'no',
            number = false,
            relativenumber = false,
            spell = false,
            list = false,
            cursorline = true,
            winhighlight = highlights.DEFAULT_WIN_HIGHLIGHT,
        },
    })
    self._win:mount()
    self:_create_tree()
    self:_setup_maps()
    self:_render()
end

---Replace the listed tests
---@param entries TestEntry[]
function TestView:set_entries(entries)
    self._entries = entries
    self:_render()
    if self:is_visible() and #entries > 0 then
        vim.api.nvim_win_set_cursor(self._win.winid, { tree_start_line, 0 })
    end
end

---Whether the view buffer still exists (it may have been deleted with `:bd`)
---@return boolean
function TestView:is_valid()
    local bufnr = self._win and self._win.bufnr
    return bufnr ~= nil and vim.api.nvim_buf_is_valid(bufnr) and vim.api.nvim_buf_is_loaded(bufnr)
end

---Whether the view is currently displayed in a window
---@return boolean
function TestView:is_visible()
    local winid = self._win and self._win.winid
    return winid ~= nil and vim.api.nvim_win_is_valid(winid)
end

---Whether the current window is the sidebar
---@return boolean
function TestView:is_focused()
    return self:is_visible() and vim.api.nvim_get_current_win() == self._win.winid
end

---@private Whether the view window is the last normal window of its tabpage
function TestView:_is_last_window()
    local tabpage = vim.api.nvim_win_get_tabpage(self._win.winid)
    for _, winid in ipairs(vim.api.nvim_tabpage_list_wins(tabpage)) do
        if winid ~= self._win.winid and vim.api.nvim_win_get_config(winid).relative == '' then
            return false
        end
    end
    return true
end

function TestView:hide()
    if self:is_visible() and self:_is_last_window() then
        -- Closing the last window fails (E444), open an empty one to take its place
        Utils.open_editor_split(vim.api.nvim_create_buf(true, false), true)
    end
    self._win:hide()
end

function TestView:show()
    if not self:is_visible() then
        self._win:show()
    end
end

function TestView:focus()
    self:show()
    vim.api.nvim_set_current_win(self._win.winid)
end

function TestView:unmount()
    pcall(self._win.unmount, self._win)
end

return TestView
