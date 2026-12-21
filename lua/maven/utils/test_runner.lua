local MavenConfig = require('maven.config')
local CommandBuilder = require('maven.utils.cmd_builder')
local Console = require('maven.utils.console')
local Utils = require('maven.utils')

local M = {}

---Run a test entry with `mvn test`
---@param entry TestEntry
M.run = function(entry)
    M.last = entry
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

---Re-run the last test entry run with `M.run`
M.run_last = function()
    if not M.last then
        vim.notify('MavenTest: no test run yet', vim.log.levels.WARN)
        return
    end
    M.run(M.last)
end

return M
