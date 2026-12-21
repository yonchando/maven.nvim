local highlights = require('maven.config.highlights')
local MavenConfig = require('maven.config')
local Sources = require('maven.sources')
local ProjectView = require('maven.ui.projects_view')
local ExecutionView = require('maven.ui.execution_view')
local InitializerView = require('maven.ui.initializer_view')
local ArgumentView = require('maven.ui.arguments_view')
local FavoritesView = require('maven.ui.favorites_view')
local TestView = require('maven.ui.test_view')
local Tests = require('maven.sources.tests')
local TestRunner = require('maven.utils.test_runner')
local Console = require('maven.utils.console')

local M = {}

local projects_view ---@type ProjectView
local execution_view ---@type ExecutionView
local initializer_view ---@type InitializerView
local argument_view ---@type ArgumentView
local test_view ---@type TestView

---Setup the plugin
M.setup = function(opts)
    MavenConfig.setup(opts)
    Sources.setup()
    highlights.setup()
end

local function load_projects_view()
    local workspace_path = vim.fn.getcwd()
    projects_view = ProjectView.new()
    projects_view:mount()
    projects_view:set_loading(true)
    Sources.scan_projects(workspace_path, function(projects)
        vim.schedule(function()
            projects_view:refresh_projects(projects)
            projects_view:set_loading(false)
        end)
    end)
end

M.toggle_projects_view = function()
    if not projects_view or not projects_view:is_valid() then
        -- the view was never created, or its buffer was deleted (e.g. with `:bd`)
        if projects_view then
            projects_view:unmount()
        end
        load_projects_view()
    else
        projects_view:toggle()
    end
end

M.reset_projects_view = function()
    if projects_view then
        projects_view:unmount()
    end
    load_projects_view()
end

M.refresh_projects_view = function(projects)
    if projects_view then
        projects_view:refresh_projects(projects)
    end
end

M.show_execution_view = function()
    if not execution_view then
        execution_view = ExecutionView:new()
    end
    execution_view:mount()
end

M.show_initializer_view = function()
    if not initializer_view then
        initializer_view = InitializerView.new()
    end
    initializer_view:mount()
end

M.show_argument_view = function()
    if not argument_view then
        argument_view = ArgumentView.new()
    end
    argument_view:mount()
end

---Show favorite commands
---@param projects? Project[]
M.show_favorite_commands = function(projects)
    local workspace_path = vim.fn.getcwd()
    if projects == nil then
        Sources.scan_projects(workspace_path, function(_projects)
            vim.schedule(function()
                local favorite_view = FavoritesView.new(_projects)
                favorite_view:mount()
            end)
        end)
    else
        local favorite_view = FavoritesView.new(projects)
        favorite_view:mount()
    end
end

---Toggle the tests sidebar, listing the tests of the current buffer
M.show_test_view = function()
    if test_view and test_view:is_valid() and test_view:is_focused() then
        test_view:hide()
        return
    end
    local entries = Tests.from_buffer(vim.api.nvim_get_current_buf())
    if not entries then
        vim.notify('No tests found in current buffer', vim.log.levels.WARN)
        return
    end
    if not test_view or not test_view:is_valid() then
        -- the view was never created, or its buffer was deleted (e.g. with `:bd`)
        if test_view then
            test_view:unmount()
        end
        test_view = TestView.new()
        test_view:mount()
    end
    test_view:focus()
    test_view:set_entries(entries)
end

---Run the test method under the cursor, or pick one of the tests of the class under the cursor
M.test_nearest = function()
    local lnum = vim.api.nvim_win_get_cursor(0)[1]
    local nearest = Tests.nearest(vim.api.nvim_get_current_buf(), lnum)
    if not nearest then
        vim.notify('No tests found in current buffer', vim.log.levels.WARN)
        return
    end
    if nearest.entry then
        TestRunner.run(nearest.entry)
        return
    end
    vim.ui.select(nearest.choices, {
        prompt = 'Select test',
        format_item = function(entry)
            return entry.name
        end,
    }, function(entry)
        if entry then
            TestRunner.run(entry)
        end
    end)
end

---Run every test of the current buffer
M.test_file = function()
    local entry = Tests.for_file(vim.api.nvim_get_current_buf())
    if not entry then
        vim.notify('No tests found in current buffer', vim.log.levels.WARN)
        return
    end
    TestRunner.run(entry)
end

---Re-run the last test run
M.test_last = function()
    TestRunner.run_last()
end

---Toggle the Maven console, where test and command output is shown
---@return boolean found
M.test_output = function()
    if Console.toggle() then
        return true
    end
    vim.notify('maven.nvim: no maven output to show', vim.log.levels.WARN)
    return false
end

return M
