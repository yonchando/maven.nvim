local MiniTest = require('mini.test')
local Tests = require('maven.sources.tests')
local eq = MiniTest.expect.equality

local T = MiniTest.new_set()

local root

local function write(path, content)
    vim.fn.mkdir(vim.fs.dirname(path), 'p')
    vim.fn.writefile(vim.split(content, '\n'), path)
end

T['tests source'] = MiniTest.new_set({
    hooks = {
        pre_case = function()
            root = vim.fn.tempname()
            write(root .. '/pom.xml', '<project><artifactId>parent</artifactId></project>')
            write(root .. '/mod-a/pom.xml', '<project><artifactId>mod-a</artifactId></project>')
            write(
                root .. '/mod-a/src/test/java/a/ATest.java',
                'class ATest {\n  @Test\n  void first() {}\n}'
            )
            write(
                root .. '/mod-a/src/main/java/a/A.java',
                'class A {\n  @Test\n  void notATest() {}\n}'
            )
            write(root .. '/mod-b/src/test/java/b/Helper.java', 'class Helper {}')
        end,
        post_case = function()
            vim.fn.delete(root, 'rf')
        end,
    },
})

T['tests source']['find nearest pom from a nested file'] = function()
    eq(Tests.find_pom(root .. '/mod-a/src/test/java/a/ATest.java'), root .. '/mod-a/pom.xml')
    eq(Tests.find_pom(root .. '/mod-b/src/test/java/b/Helper.java'), root .. '/pom.xml')
end

T['tests source']['list tests of a buffer'] = function()
    local file = root .. '/mod-a/src/test/java/a/ATest.java'
    vim.cmd('edit ' .. vim.fn.fnameescape(file))
    local entries = Tests.from_buffer(vim.api.nvim_get_current_buf())
    eq(#entries, 3)
    eq(entries[1].name, 'All tests')
    eq(entries[1].test_arg, nil)
    eq(entries[1].pom_xml_path, root .. '/mod-a/pom.xml')
    eq(entries[3].name, 'ATest#first')
    vim.cmd('bwipeout!')
end

T['tests source']['return nil for a buffer without tests'] = function()
    vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/mod-b/src/test/java/b/Helper.java'))
    eq(Tests.from_buffer(vim.api.nvim_get_current_buf()), nil)
    vim.cmd('bwipeout!')
end

T['tests source']['list @Nested classes and methods'] = function()
    local file = root .. '/mod-a/src/test/java/a/NestedTest.java'
    write(
        file,
        'class NestedTest {\n  @Test\n  void top() {}\n  @Nested\n  class Inner {\n'
            .. '    @Test\n    void x() {}\n  }\n}'
    )
    vim.cmd('edit ' .. vim.fn.fnameescape(file))
    local entries = Tests.from_buffer(vim.api.nvim_get_current_buf())
    vim.cmd('bwipeout!')
    local got = vim.tbl_map(function(e)
        return { e.name, e.test_arg }
    end, entries)
    eq(got, {
        { 'All tests' },
        { 'NestedTest', 'NestedTest,NestedTest$*' },
        { 'NestedTest#top', 'NestedTest#top' },
        { 'NestedTest.Inner', 'NestedTest$Inner' },
        { 'NestedTest.Inner#x', 'NestedTest$Inner#x' },
    })
    eq(entries[4].description, 'Run all tests in nested class')
end

local nearest_source = table.concat({
    'class NearTest {', -- 1
    '  @Test', -- 2
    '  void first() {', -- 3
    '    int a = 1;', -- 4
    '  }', -- 5
    '', -- 6
    '  @Test', -- 7
    '  void second() {}', -- 8
    '  @Nested', -- 9
    '  class Inner {', -- 10
    '    @Test void x() {}', -- 11
    '    @Test void y() {}', -- 12
    '  }', -- 13
    '}', -- 14
}, '\n')

local function open_nearest()
    local file = root .. '/mod-a/src/test/java/a/NearTest.java'
    write(file, nearest_source)
    vim.cmd('edit ' .. vim.fn.fnameescape(file))
    return vim.api.nvim_get_current_buf()
end

local function names(entries)
    return vim.tbl_map(function(e)
        return e.test_arg
    end, entries)
end

T['tests source']['nearest test method'] = function()
    local bufnr = open_nearest()
    eq(Tests.nearest(bufnr, 2).entry.test_arg, 'NearTest#first')
    eq(Tests.nearest(bufnr, 3).entry.test_arg, 'NearTest#first')
    eq(Tests.nearest(bufnr, 4).entry.test_arg, 'NearTest#first')
    eq(Tests.nearest(bufnr, 8).entry.test_arg, 'NearTest#second')
    eq(Tests.nearest(bufnr, 12).entry.test_arg, 'NearTest$Inner#y')
    eq(Tests.nearest(bufnr, 12).entry.pom_xml_path, root .. '/mod-a/pom.xml')
    vim.cmd('bwipeout!')
end

T['tests source']['nearest offers the tests of the class under the cursor'] = function()
    local bufnr = open_nearest()
    local all = { 'NearTest#first', 'NearTest#second', 'NearTest$Inner#x', 'NearTest$Inner#y' }
    eq(names(Tests.nearest(bufnr, 1).choices), all)
    eq(names(Tests.nearest(bufnr, 6).choices), all)
    eq(names(Tests.nearest(bufnr, 10).choices), { 'NearTest$Inner#x', 'NearTest$Inner#y' })
    eq(Tests.nearest(bufnr, 6).entry, nil)
    vim.cmd('bwipeout!')
end

T['tests source']['nearest returns nil without tests'] = function()
    vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/mod-b/src/test/java/b/Helper.java'))
    eq(Tests.nearest(vim.api.nvim_get_current_buf(), 1), nil)
    eq(Tests.for_file(vim.api.nvim_get_current_buf()), nil)
    vim.cmd('bwipeout!')
end

T['tests source']['run every test of a file'] = function()
    local bufnr = open_nearest()
    eq(Tests.for_file(bufnr).test_arg, 'NearTest,NearTest$*')
    vim.cmd('bwipeout!')
    vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/mod-a/src/test/java/a/ATest.java'))
    eq(Tests.for_file(vim.api.nvim_get_current_buf()).test_arg, 'ATest')
    vim.cmd('bwipeout!')
end

return T
