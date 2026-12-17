local JavaTestParser = require('maven.parsers.java_test_parser')

---@class TestEntry
---@field name string
---@field description string
---@field pom_xml_path string
---@field test_arg string|nil value passed to -Dtest, nil to run every test of the module

local M = {}

---Find the nearest pom.xml going upward from a path
---@param path string file or directory
---@return string|nil
M.find_pom = function(path)
    if not path or path == '' then
        return nil
    end
    local root = vim.fs.root(path, 'pom.xml')
    if not root then
        return nil
    end
    return vim.fs.joinpath(root, 'pom.xml')
end

---Value of -Dtest running every test of a class
---@param test_class JavaTestClass
---@return string
local function class_arg(test_class)
    local class_name = test_class.class_name
    -- Surefire filters discovered tests by class name, so nested classes must be matched explicitly
    if #(test_class.nested or {}) > 0 then
        return class_name .. ',' .. class_name .. '$*'
    end
    return class_name
end

---@param pom_xml_path string
---@param test_class JavaTestClass
---@param description string
---@return TestEntry
local function class_entry(pom_xml_path, test_class, description)
    return {
        name = test_class.display_name or test_class.class_name,
        description = description,
        pom_xml_path = pom_xml_path,
        test_arg = class_arg(test_class),
    }
end

---@param pom_xml_path string
---@param test_class JavaTestClass
---@param method string
---@return TestEntry
local function method_entry(pom_xml_path, test_class, method)
    return {
        name = (test_class.display_name or test_class.class_name) .. '#' .. method,
        description = 'Run test',
        pom_xml_path = pom_xml_path,
        test_arg = test_class.class_name .. '#' .. method,
    }
end

---Append the entries of a test class and its nested classes
---@param entries TestEntry[]
---@param pom_xml_path string
---@param test_class JavaTestClass
---@param description string
local function append_entries(entries, pom_xml_path, test_class, description)
    table.insert(entries, class_entry(pom_xml_path, test_class, description))
    for _, method in ipairs(test_class.methods) do
        table.insert(entries, method_entry(pom_xml_path, test_class, method))
    end
    for _, child in ipairs(test_class.nested or {}) do
        append_entries(entries, pom_xml_path, child, 'Run all tests in nested class')
    end
end

---Append the method entries of a test class and its nested classes
---@param entries TestEntry[]
---@param pom_xml_path string
---@param test_class JavaTestClass
local function append_method_entries(entries, pom_xml_path, test_class)
    for _, method in ipairs(test_class.methods) do
        table.insert(entries, method_entry(pom_xml_path, test_class, method))
    end
    for _, child in ipairs(test_class.nested or {}) do
        append_method_entries(entries, pom_xml_path, child)
    end
end

---@param range { start: number, finish: number }|nil
---@param lnum number
---@return boolean
local function contains(range, lnum)
    return range ~= nil and range.start <= lnum and lnum <= range.finish
end

---Find the innermost class containing a line
---@param test_class JavaTestClass
---@param lnum number
---@return JavaTestClass|nil
local function innermost_class(test_class, lnum)
    if not contains(test_class.range, lnum) then
        return nil
    end
    for _, child in ipairs(test_class.nested or {}) do
        local found = innermost_class(child, lnum)
        if found then
            return found
        end
    end
    return test_class
end

---Build the entries of a test class
---@param file_path string
---@param test_class JavaTestClass
---@param description string
---@return TestEntry[]
local function entries_for(file_path, test_class, description)
    local pom_xml_path = M.find_pom(file_path)
    if not pom_xml_path then
        return {}
    end
    local entries = {
        {
            name = 'All tests',
            description = 'Run all tests in module',
            pom_xml_path = pom_xml_path,
        },
    }
    append_entries(entries, pom_xml_path, test_class, description)
    return entries
end

---Parse the test class of a buffer
---@param bufnr number
---@return JavaTestClass|nil test_class
---@return string|nil pom_xml_path
local function parse_buffer(bufnr)
    if not vim.api.nvim_buf_is_valid(bufnr) then
        return nil
    end
    local file_path = vim.api.nvim_buf_get_name(bufnr)
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local test_class = JavaTestParser.parse(lines, file_path)
    local pom_xml_path = test_class and M.find_pom(file_path)
    if not pom_xml_path then
        return nil
    end
    return test_class, pom_xml_path
end

---Entry running every test of a buffer
---@param bufnr number
---@return TestEntry|nil nil when the buffer has no tests
M.for_file = function(bufnr)
    local test_class, pom_xml_path = parse_buffer(bufnr)
    if not test_class then
        return nil
    end
    return class_entry(pom_xml_path --[[@as string]], test_class, 'Run all tests in class')
end

---Find the test nearest to a line of a buffer
---@param bufnr number
---@param lnum number 1-based line
---@return { entry: TestEntry }|{ choices: TestEntry[] }|nil the test method containing the line,
---or the tests of the class containing it to choose from; nil when the buffer has no tests
M.nearest = function(bufnr, lnum)
    local test_class, pom_xml_path = parse_buffer(bufnr)
    if not test_class or not pom_xml_path then
        return nil
    end
    local class = innermost_class(test_class, lnum) or test_class
    for _, method in ipairs(class.methods) do
        if contains(class.method_ranges[method], lnum) then
            return { entry = method_entry(pom_xml_path, class, method) }
        end
    end
    local choices = {}
    append_method_entries(choices, pom_xml_path, class)
    if #choices == 0 then
        -- a class without tests of its own (only pruned children), offer the whole file
        append_method_entries(choices, pom_xml_path, test_class)
    end
    return { choices = choices }
end

---Load the tests of a buffer
---@param bufnr number
---@return TestEntry[]|nil nil when the buffer has no tests
M.from_buffer = function(bufnr)
    if not vim.api.nvim_buf_is_valid(bufnr) then
        return nil
    end
    local file_path = vim.api.nvim_buf_get_name(bufnr)
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local test_class = JavaTestParser.parse(lines, file_path)
    if not test_class then
        return nil
    end
    local entries = entries_for(file_path, test_class, 'Run all tests in class')
    return #entries > 0 and entries or nil
end

return M
