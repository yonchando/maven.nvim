---@class JavaTestClass
---@field class_name string binary name passed to Surefire, e.g. 'FooTest$Inner'
---@field display_name string readable name, e.g. 'FooTest.Inner'
---@field methods string[]
---@field nested JavaTestClass[] @Nested classes, in source order
---@field range { start: number, finish: number } lines of the class, from its declaration to its closing brace
---@field method_ranges table<string, { start: number, finish: number }> lines of each test method, from its first annotation to its closing brace

local JavaTestParser = {}

local test_annotations = {
    Test = true,
    ParameterizedTest = true,
    RepeatedTest = true,
    TestFactory = true,
    TestTemplate = true,
}

---Return the annotation name if the line starts with an annotation
---@param line string
---@return string|nil
local function match_annotation(line)
    return string.match(line, '^%s*@([%w_]+)')
end

---Remove leading annotations (with optional arguments) from a line
---@param line string
---@return string
local function strip_annotations(line)
    local rest = line
    while true do
        local stripped = string.gsub(rest, '^%s*@[%w_.]+%b()', '', 1)
        if stripped == rest then
            stripped = string.gsub(rest, '^%s*@[%w_.]+', '', 1)
        end
        if stripped == rest then
            return rest
        end
        rest = stripped
    end
end

---Remove comments and the content of string/char literals from a line.
---Literals are kept as empty quotes so annotation arguments stay balanced.
---@param line string
---@param state { mode: 'code'|'block_comment'|'text_block' }
---@return string
local function sanitize(line, state)
    local out = {}
    local i, len = 1, #line
    while i <= len do
        if state.mode == 'block_comment' then
            local close = string.find(line, '*/', i, true)
            if not close then
                break
            end
            state.mode = 'code'
            i = close + 2
        elseif state.mode == 'text_block' then
            local close = string.find(line, '"""', i, true)
            if not close then
                break
            end
            state.mode = 'code'
            table.insert(out, '"')
            i = close + 3
        else
            local c = line:sub(i, i)
            local two = line:sub(i, i + 1)
            if two == '//' then
                break
            elseif two == '/*' then
                state.mode = 'block_comment'
                table.insert(out, ' ')
                i = i + 2
            elseif line:sub(i, i + 2) == '"""' then
                state.mode = 'text_block'
                table.insert(out, '"')
                i = i + 3
            elseif c == '"' or c == "'" then
                local j = i + 1
                while j <= len do
                    local d = line:sub(j, j)
                    if d == '\\' then
                        j = j + 2
                    elseif d == c then
                        break
                    else
                        j = j + 1
                    end
                end
                table.insert(out, c .. c)
                i = j + 1
            else
                table.insert(out, c)
                i = i + 1
            end
        end
    end
    return table.concat(out)
end

---Find class declarations in a sanitized line
---@param code string
---@return { pos: number, name: string }[]
local function find_class_declarations(code)
    local found = {}
    local padded = ' ' .. code
    local init = 1
    while true do
        local s, e, name = string.find(padded, '[^%w_$.]class%s+([%w_$]+)', init)
        if not s then
            return found
        end
        -- position relative to the unpadded code, right after the class name
        table.insert(found, { pos = e - 1, name = name })
        init = e + 1
    end
end

---@param name string
---@param display_name string
---@return JavaTestClass
local function new_class(name, display_name)
    return {
        class_name = name,
        display_name = display_name,
        methods = {},
        nested = {},
        range = { start = 1, finish = 1 },
        method_ranges = {},
    }
end

---@param class JavaTestClass
---@return boolean
local function contains_tests(class)
    if #class.methods > 0 then
        return true
    end
    for _, child in ipairs(class.nested) do
        if contains_tests(child) then
            return true
        end
    end
    return false
end

---@param class JavaTestClass
local function prune_empty(class)
    local kept = {}
    for _, child in ipairs(class.nested) do
        if contains_tests(child) then
            prune_empty(child)
            table.insert(kept, child)
        end
    end
    class.nested = kept
end

---Parse the test methods of a Java source file
---@param lines string[]
---@param file_name string
---@return JavaTestClass|nil
JavaTestParser.parse = function(lines, file_name)
    if not file_name or not string.match(file_name, '%.java$') then
        return nil
    end
    local top_name = vim.fn.fnamemodify(file_name, ':t:r')
    local root = new_class(top_name, top_name)
    -- each frame: { class = JavaTestClass|nil, depth = number }; class is nil when the
    -- tests of that body can't be run (inner class without @Nested)
    local stack = {}
    local depth = 0
    local pending_class = nil
    local pending_nested = false
    local pending_test = false
    local pending_test_start = nil
    -- test method whose body is being read: { class, name, start, depth, opened }
    local pending_method = nil
    local seen = {}
    local state = { mode = 'code' }

    local function current_frame()
        return stack[#stack]
    end

    local function close_method(lnum)
        pending_method.class.method_ranges[pending_method.name] =
            { start = pending_method.start, finish = lnum }
        pending_method = nil
    end

    for lnum, raw_line in ipairs(lines) do
        local line = sanitize(raw_line, state)
        local annotation = match_annotation(line)
        if annotation and test_annotations[annotation] then
            if not pending_test then
                pending_test_start = lnum
            end
            pending_test = true
        elseif annotation == 'Nested' then
            pending_nested = true
        end
        if pending_test then
            local code = strip_annotations(line)
            local method_pos, _, method = string.find(code, '([%w_$]+)%s*%(')
            if method then
                pending_test = false
                local frame = current_frame()
                local class = frame and frame.class
                if class then
                    seen[class] = seen[class] or {}
                    if not seen[class][method] then
                        seen[class][method] = true
                        table.insert(class.methods, method)
                        pending_method = {
                            class = class,
                            name = method,
                            start = pending_test_start or lnum,
                            depth = depth,
                            opened = false,
                            -- braces before the name (annotation arguments) are not the body
                            line = lnum,
                            col = #line - #code + method_pos,
                        }
                    end
                end
            end
        end

        local declarations = find_class_declarations(line)
        local next_decl = 1
        for pos = 1, #line do
            local in_method = pending_method
                and (pending_method.line ~= lnum or pos > pending_method.col)
            local decl = declarations[next_decl]
            if decl and pos == decl.pos then
                next_decl = next_decl + 1
                pending_class = { name = decl.name, nested = pending_nested, line = lnum }
                pending_nested = false
            end
            local c = line:sub(pos, pos)
            if c == ';' and in_method and not pending_method.opened then
                -- method without body
                close_method(lnum)
            elseif c == '{' then
                depth = depth + 1
                if in_method and not pending_method.opened then
                    pending_method.opened = true
                end
                if pending_class then
                    local parent = current_frame()
                    local class = nil
                    if not parent then
                        class = root
                    elseif parent.class and pending_class.nested then
                        class = new_class(
                            parent.class.class_name .. '$' .. pending_class.name,
                            parent.class.display_name .. '.' .. pending_class.name
                        )
                        table.insert(parent.class.nested, class)
                    end
                    if class then
                        class.range = { start = pending_class.line, finish = lnum }
                    end
                    table.insert(stack, { class = class, depth = depth })
                    pending_class = nil
                end
            elseif c == '}' then
                local frame = current_frame()
                if frame and frame.depth == depth then
                    if frame.class then
                        frame.class.range.finish = lnum
                    end
                    table.remove(stack)
                end
                depth = depth - 1
                if in_method and pending_method.opened and depth == pending_method.depth then
                    close_method(lnum)
                end
            end
        end
    end
    if not contains_tests(root) then
        return nil
    end
    prune_empty(root)
    return root
end

return JavaTestParser
