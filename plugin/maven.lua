vim.api.nvim_create_user_command('Maven', function()
    require('maven').toggle_projects_view()
end, { desc = 'Toggles Maven UI', bar = true, nargs = 0 })

vim.api.nvim_create_user_command('MavenExec', function()
    require('maven').show_execution_view()
end, { desc = 'Show Maven Execute UI', bar = true, nargs = 0 })

vim.api.nvim_create_user_command('MavenInit', function()
    require('maven').show_initializer_view()
end, { desc = 'Show Maven Initializer UI', bar = true, nargs = 0 })

vim.api.nvim_create_user_command('MavenFavorites', function()
    require('maven').show_favorite_commands()
end, { desc = 'Show Maven Favorite Commands', bar = true, nargs = 0 })

vim.api.nvim_create_user_command('MavenTest', function(opts)
    local maven = require('maven')
    if opts.args == '' then
        maven.show_test_view()
    elseif opts.args == '-n' then
        maven.test_nearest()
    elseif opts.args == '-f' then
        maven.test_file()
    elseif opts.args == '-L' then
        maven.test_last()
    elseif opts.args == '-o' then
        maven.test_output()
    else
        vim.notify('MavenTest: unknown argument ' .. opts.args, vim.log.levels.ERROR)
    end
end, {
    desc = 'Show Maven Test UI, run the nearest test (-n), the tests of the current file (-f), the last test run (-L) or toggle the output (-o)',
    bar = true,
    nargs = '?',
    complete = function()
        return { '-n', '-f', '-L', '-o' }
    end,
})
